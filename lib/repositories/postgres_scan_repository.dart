import 'dart:async';

import 'package:bcrypt/bcrypt.dart';
import 'package:flutter/foundation.dart';
import 'package:postgres/postgres.dart';

import '../config/postgres_config.dart';
import '../models/scan_result.dart';
import '../models/user_credentials.dart';
import '../models/ventanilla_option.dart';
import 'scan_repository.dart';

class PostgresScanRepository implements ScanRepository {
  PostgresScanRepository(this.config);

  final PostgresConfig config;
  PostgreSQLConnection? _connection;
  static const int _estadoId = 25;
  static const int _defaultVentanillaId = 1;
  static const Duration _connectTimeout = Duration(seconds: 8);
  static const Duration _queryTimeout = Duration(seconds: 6);
  static const int _maxTransientRetries = 2;
  static const Duration _baseRetryDelay = Duration(milliseconds: 350);

  Future<PostgreSQLConnection> _getConnection() async {
    if (_connection != null && _connection!.isClosed == false) {
      return _connection!;
    }

    return _openConnectionWithRetry();
  }

  Future<PostgreSQLConnection> _openConnectionWithRetry() async {
    Object? lastError;
    for (var attempt = 0; attempt <= _maxTransientRetries; attempt++) {
      try {
        final connection = PostgreSQLConnection(
          config.host,
          config.port,
          config.database,
          username: config.username,
          password: config.password,
          useSSL: config.useSsl,
        );
        await connection.open().timeout(_connectTimeout);
        _connection = connection;
        return connection;
      } catch (error) {
        lastError = error;
        await _disposeConnection();
        final canRetry =
            attempt < _maxTransientRetries && _isTransientError(error);
        if (!canRetry) rethrow;
        await Future<void>.delayed(_retryDelay(attempt));
      }
    }

    throw lastError ?? StateError('No se pudo abrir la conexion PostgreSQL');
  }

  Future<void> _disposeConnection() async {
    final current = _connection;
    _connection = null;
    if (current == null) return;
    try {
      if (!current.isClosed) {
        await current.close();
      }
    } catch (_) {
      // Ignore close failures on recovery path.
    }
  }

  Duration _retryDelay(int attempt) {
    final multiplier = 1 << attempt;
    return Duration(milliseconds: _baseRetryDelay.inMilliseconds * multiplier);
  }

  bool _isTransientError(Object error) {
    final lower = error.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('connection refused') ||
        lower.contains('network is unreachable') ||
        lower.contains('connection reset') ||
        lower.contains('server closed the connection unexpectedly') ||
        lower.contains('broken pipe') ||
        lower.contains('timeout');
  }

  @visibleForTesting
  bool isTransientErrorForTest(Object error) => _isTransientError(error);

  @visibleForTesting
  Duration retryDelayForTest(int attempt) => _retryDelay(attempt);

  Future<void> _safeInsertWithRecovery({
    required PostgreSQLConnection conn,
    required String sql,
    required Map<String, dynamic> substitutionValues,
    required String packageTable,
    required String? barcodeColumn,
    required String? estadoColumn,
    required String normalizedCode,
  }) async {
    try {
      await _queryWithTimeout(
        conn,
        sql,
        substitutionValues: substitutionValues,
        allowRetry: false,
      );
    } catch (error) {
      if (_isTransientError(error) &&
          barcodeColumn != null &&
          estadoColumn != null &&
          normalizedCode.isNotEmpty) {
        final recoveryConn = await _getConnection();
        final exists = await _barcodeExistsWithEstado(
          conn: recoveryConn,
          table: packageTable,
          barcodeColumn: barcodeColumn,
          estadoColumn: estadoColumn,
          barcode: normalizedCode,
          estadoId: _estadoId,
        );
        if (exists) return;
      }
      rethrow;
    }
  }

  @override
  Future<bool> authenticateUser(UserCredentials credentials) async {
    final conn = await _getConnection();
    final email = credentials.email.trim().toLowerCase();
    final password = credentials.password.trim();
    if (email.isEmpty || password.isEmpty) {
      return false;
    }

    final usersColumns = await _getTableColumnsFor(conn, 'users');
    final hasDeletedAt = usersColumns.contains('deleted_at');

    final rows = await _queryWithTimeout(
      conn,
      '''
      SELECT password
      FROM users
      WHERE lower(email) = @email
      ${hasDeletedAt ? 'AND deleted_at IS NULL' : ''}
      LIMIT 1
      ''',
      substitutionValues: {'email': email},
    );
    if (rows.isEmpty) {
      return false;
    }
    final storedHash = (rows.first[0] as String?)?.trim() ?? '';
    if (storedHash.isEmpty) {
      return false;
    }
    if (storedHash.startsWith(r'$2a$') ||
        storedHash.startsWith(r'$2b$') ||
        storedHash.startsWith(r'$2y$')) {
      return compute(_bcryptCheckPassword, {
        'password': password,
        'hash': storedHash,
      });
    }
    return false;
  }

  @override
  Future<void> ensureConnection() async {
    final conn = await _getConnection();
    await _queryWithTimeout(conn, 'SELECT 1');
  }

  @override
  Future<void> saveScan(ScanResult result) async {
    final conn = await _getConnection();
    final codePrefix = _barcodePrefix(result.barcodeText);
    await _savePackageTypeRecord(
      conn: conn,
      codePrefix: codePrefix,
      ocrRecordId: null,
      result: result,
    );
  }

  String _barcodePrefix(String barcodeText) {
    final trimmed = barcodeText.trim();
    if (trimmed.isEmpty) return '';
    return trimmed[0].toUpperCase();
  }

  Future<Set<String>> _getTableColumnsFor(
    PostgreSQLConnection conn,
    String tableName,
  ) async {
    final rows = await _queryWithTimeout(
      conn,
      '''
      SELECT column_name
      FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = @table_name
      ''',
      substitutionValues: {'table_name': tableName},
    );
    return rows
        .map((row) => (row[0] as String?) ?? '')
        .where((name) => name.isNotEmpty)
        .toSet();
  }

  Future<Map<String, String>> _getTableColumnTypesFor(
    PostgreSQLConnection conn,
    String tableName,
  ) async {
    final rows = await _queryWithTimeout(
      conn,
      '''
      SELECT column_name, data_type
      FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = @table_name
      ''',
      substitutionValues: {'table_name': tableName},
    );
    final types = <String, String>{};
    for (final row in rows) {
      final column = (row[0] as String?) ?? '';
      final dataType = (row[1] as String?) ?? '';
      if (column.isEmpty) continue;
      types[column] = dataType;
    }
    return types;
  }

  bool _isIntegerColumnType(String dataType) {
    return dataType == 'integer' ||
        dataType == 'smallint' ||
        dataType == 'bigint';
  }

  int? _normalizePhoneForIntegerColumn(String? digits) {
    if (digits == null || digits.isEmpty) return null;
    var normalized = digits;
    if (normalized.length > 8) {
      // Avoid overflow on PostgreSQL integer columns (32-bit).
      normalized = normalized.substring(normalized.length - 8);
    }
    return int.tryParse(normalized);
  }

  @visibleForTesting
  int? normalizePhoneForIntegerColumnForTest(String? digits) =>
      _normalizePhoneForIntegerColumn(digits);

  Future<Set<String>> _getPublicTableNames(PostgreSQLConnection conn) async {
    final rows = await _queryWithTimeout(conn, '''
      SELECT table_name
      FROM information_schema.tables
      WHERE table_schema = 'public'
        AND table_type = 'BASE TABLE'
      ''');
    return rows
        .map((row) => (row[0] as String?) ?? '')
        .where((name) => name.isNotEmpty)
        .toSet();
  }

  Future<void> _savePackageTypeRecord({
    required PostgreSQLConnection conn,
    required String codePrefix,
    required int? ocrRecordId,
    required ScanResult result,
  }) async {
    final tableNames = await _getPublicTableNames(conn);
    String? packageTable;
    if (codePrefix == 'R') {
      packageTable = _pickExistingTable(tableNames, const [
        'paquetes_certi',
        'paquete_certi',
        'certi',
      ]);
    } else if (codePrefix == 'U' || codePrefix == 'L') {
      packageTable = _pickExistingTable(tableNames, const [
        'paquetes_ordi',
        'paquete_ordi',
        'ordi',
      ]);
    }

    if (packageTable == null) return;
    final columns = await _getTableColumnsFor(conn, packageTable);
    final columnTypes = await _getTableColumnTypesFor(conn, packageTable);
    final barcodeColumn = _pickFirstExistingColumn(columns, const [
      'barcode',
      'codigo',
      'code',
    ]);
    final estadoColumn = _pickFirstExistingColumn(columns, const [
      'estado_id',
      'fk_estado',
      'estado',
    ]);
    final nowUtc = DateTime.now().toUtc();
    final normalizedCode = result.barcodeText.trim().isEmpty
        ? 'SIN-CODIGO'
        : result.barcodeText.trim();
    final normalizedDestinatario = result.nombre.trim().isEmpty
        ? 'SIN NOMBRE'
        : result.nombre.trim();
    final normalizedTelefonoDigits = result.telefono.replaceAll(
      RegExp(r'\D'),
      '',
    );
    final normalizedTelefono = normalizedTelefonoDigits.isEmpty
        ? null
        : normalizedTelefonoDigits;
    final normalizedTelefonoValue = normalizedTelefono ?? '0';
    final normalizedAduana = result.aduana ? 'SI' : 'NO';
    final normalizedZona = result.zona.trim().isEmpty ? 'S/N' : result.zona;
    final normalizedPeso = result.peso > 0 ? result.peso : 0.001;
    final normalizedVentanillaId = result.ventanillaId > 0
        ? result.ventanillaId
        : _defaultVentanillaId;
    final normalizedVentanillaNombre = result.ventanillaNombre.trim();
    final normalizedTipoDocumento = result.tipoDocumento.trim().isEmpty
        ? 'Documento'
        : result.tipoDocumento.trim();
    final normalizedObservaciones = result.observaciones.trim().toUpperCase();

    if (barcodeColumn != null && estadoColumn != null) {
      final exists = await _barcodeExistsWithEstado(
        conn: conn,
        table: packageTable,
        barcodeColumn: barcodeColumn,
        estadoColumn: estadoColumn,
        barcode: normalizedCode,
        estadoId: _estadoId,
      );
      if (exists) {
        throw StateError('PAQUETE_YA_CLASIFICADO');
      }
    }

    final sourceValues = <String, dynamic>{
      'name': result.nombre,
      'nombre': result.nombre,
      'destinatario': normalizedDestinatario,
      'destinario': normalizedDestinatario,
      'phone': normalizedTelefonoValue,
      'telefono': normalizedTelefonoValue,
      'ciudad': result.ciudad,
      'city': result.ciudad,
      'cuidad': result.ciudad,
      'zona': normalizedZona,
      'zone': normalizedZona,
      'peso': normalizedPeso,
      'weight': normalizedPeso,
      'aduana': normalizedAduana,
      'customs': normalizedAduana,
      'code': normalizedCode,
      'codigo': normalizedCode,
      'barcode': normalizedCode,
      'estado': _estadoId,
      'estado_id': _estadoId,
      'fk_estado': _estadoId,
      'ventanilla_id': normalizedVentanillaId,
      'fk_ventanilla': normalizedVentanillaId,
      'ventanilla': normalizedVentanillaNombre.isEmpty
          ? normalizedVentanillaId.toString()
          : normalizedVentanillaNombre,
      'tipo': normalizedTipoDocumento,
      'observacione': normalizedObservaciones,
      'observaciones': normalizedObservaciones,
      'observacion': normalizedObservaciones,
      'created_at': nowUtc,
      'fecha_registro': nowUtc,
    };
    if (ocrRecordId != null) {
      sourceValues['ocr_record_id'] = ocrRecordId;
      sourceValues['record_id'] = ocrRecordId;
    }
    if (normalizedTelefono != null) {
      sourceValues['telefono_numerico'] = int.tryParse(normalizedTelefono);
    }

    final values = <String, dynamic>{};
    for (final column in columns) {
      if (sourceValues.containsKey(column)) {
        var value = sourceValues[column];
        if (column == 'telefono' &&
            _isIntegerColumnType(columnTypes[column] ?? '')) {
          value = _normalizePhoneForIntegerColumn(normalizedTelefono);
        }
        values[column] = value;
      }
    }

    if (values.isEmpty) {
      await _queryWithTimeout(
        conn,
        'INSERT INTO $packageTable DEFAULT VALUES',
        allowRetry: false,
      );
      return;
    }

    final columnsSql = values.keys.join(', ');
    final placeholdersSql = values.keys.map((key) => '@$key').join(', ');
    await _safeInsertWithRecovery(
      conn: conn,
      sql:
          '''
      INSERT INTO $packageTable
      ($columnsSql)
      VALUES
      ($placeholdersSql)
      ''',
      substitutionValues: values,
      packageTable: packageTable,
      barcodeColumn: barcodeColumn,
      estadoColumn: estadoColumn,
      normalizedCode: normalizedCode,
    );
  }

  String? _pickExistingTable(Set<String> existingTables, List<String> options) {
    for (final name in options) {
      if (existingTables.contains(name)) return name;
    }
    return null;
  }

  @override
  Future<List<VentanillaOption>> getVentanillas() async {
    final conn = await _getConnection();
    final tableNames = await _getPublicTableNames(conn);
    final ventanillasTable = _pickExistingTable(tableNames, const [
      'ventanillas',
      'ventanilla',
    ]);
    if (ventanillasTable == null) {
      return const [VentanillaOption(id: 1, label: 'Ventanilla 1')];
    }

    final columns = await _getTableColumnsFor(conn, ventanillasTable);
    final idColumn = columns.contains('id')
        ? 'id'
        : (columns.contains('ventanilla_id') ? 'ventanilla_id' : null);
    if (idColumn == null) {
      return const [VentanillaOption(id: 1, label: 'Ventanilla 1')];
    }

    final labelColumn = columns.contains('nombre_ventanilla')
        ? 'nombre_ventanilla'
        : columns.contains('nombre')
        ? 'nombre'
        : columns.contains('nombre_vent')
        ? 'nombre_vent'
        : columns.contains('name')
        ? 'name'
        : columns.contains('descripcion')
        ? 'descripcion'
        : columns.contains('codigo')
        ? 'codigo'
        : null;
    final labelExpression = labelColumn ?? '$idColumn::text';

    final rows = await _queryWithTimeout(conn, '''
      SELECT $idColumn AS id,
             $labelExpression AS label
      FROM $ventanillasTable
      ORDER BY $idColumn ASC
      ''');
    if (rows.isEmpty) {
      return const [VentanillaOption(id: 1, label: 'Ventanilla 1')];
    }

    return rows
        .map(
          (row) => VentanillaOption(
            id: (row[0] as num?)?.toInt() ?? 0,
            label: ((row[1] as String?) ?? '').trim().isEmpty
                ? 'VENTANILLA ${(row[0] as num?)?.toInt() ?? 0}'
                : (row[1] as String).trim().toUpperCase(),
          ),
        )
        .where((item) => item.id > 0)
        .toList();
  }

  String? _pickFirstExistingColumn(Set<String> columns, List<String> options) {
    for (final name in options) {
      if (columns.contains(name)) return name;
    }
    return null;
  }

  Future<bool> _barcodeExistsWithEstado({
    required PostgreSQLConnection conn,
    required String table,
    required String barcodeColumn,
    required String estadoColumn,
    required String barcode,
    required int estadoId,
  }) async {
    if (barcode.isEmpty) return false;
    final rows = await _queryWithTimeout(
      conn,
      '''
      SELECT 1
      FROM $table
      WHERE $barcodeColumn = @barcode
        AND $estadoColumn = @estadoId
      LIMIT 1
      ''',
      substitutionValues: {'barcode': barcode, 'estadoId': estadoId},
    );
    return rows.isNotEmpty;
  }

  Future<List<List<dynamic>>> _queryWithTimeout(
    PostgreSQLConnection conn,
    String sql, {
    Map<String, dynamic>? substitutionValues,
    bool allowRetry = true,
  }) async {
    var activeConn = conn;
    Object? lastError;
    final maxAttempts = allowRetry ? _maxTransientRetries + 1 : 1;

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        return await activeConn
            .query(sql, substitutionValues: substitutionValues)
            .timeout(_queryTimeout);
      } catch (error) {
        lastError = error;
        final canRetry =
            allowRetry && attempt < maxAttempts - 1 && _isTransientError(error);
        if (!canRetry) rethrow;
        await _disposeConnection();
        activeConn = await _getConnection();
        await Future<void>.delayed(_retryDelay(attempt));
      }
    }

    throw lastError ?? StateError('Consulta PostgreSQL fallo sin detalle');
  }
}

bool _bcryptCheckPassword(Map<String, String> input) {
  final password = input['password'] ?? '';
  final hash = input['hash'] ?? '';
  if (password.isEmpty || hash.isEmpty) return false;
  return BCrypt.checkpw(password, hash);
}
