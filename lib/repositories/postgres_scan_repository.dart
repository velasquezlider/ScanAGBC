import 'package:postgres/postgres.dart';
import 'package:bcrypt/bcrypt.dart';

import '../config/postgres_config.dart';
import '../models/scan_result.dart';
import '../models/user_credentials.dart';
import '../models/ventanilla_option.dart';
import 'scan_repository.dart';

class PostgresScanRepository implements ScanRepository {
  PostgresScanRepository(this.config);

  final PostgresConfig config;
  PostgreSQLConnection? _connection;
  bool _schemaReady = false;
  static const int _estadoId = 25;
  static const int _defaultVentanillaId = 1;

  Future<PostgreSQLConnection> _getConnection() async {
    if (_connection != null && _connection!.isClosed == false) {
      return _connection!;
    }

    final connection = PostgreSQLConnection(
      config.host,
      config.port,
      config.database,
      username: config.username,
      password: config.password,
      useSSL: config.useSsl,
    );
    await connection.open();
    _connection = connection;
    return connection;
  }

  Future<void> _ensureSchema() async {
    if (_schemaReady) return;
    final conn = await _getConnection();

    await conn.query('''
      CREATE TABLE IF NOT EXISTS ocr_records (
        id SERIAL PRIMARY KEY,
        user_id BIGINT NOT NULL,
        name VARCHAR(255),
        address TEXT,
        phone VARCHAR(50),
        ciudad VARCHAR(120),
        zona TEXT,
        aduana BOOLEAN DEFAULT FALSE,
        code VARCHAR(100),
        estado INTEGER,
        ventanilla_id INTEGER,
        weight VARCHAR(100),
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
      )
    ''');

    await conn.query('''
      ALTER TABLE ocr_records
      DROP COLUMN IF EXISTS original_text
    ''');

    await conn.query('''
      ALTER TABLE ocr_records
      ADD COLUMN IF NOT EXISTS estado INTEGER
    ''');

    await conn.query('''
      ALTER TABLE ocr_records
      ADD COLUMN IF NOT EXISTS ventanilla_id INTEGER
    ''');

    await conn.query('''
      ALTER TABLE ocr_records
      ADD COLUMN IF NOT EXISTS ciudad VARCHAR(120)
    ''');

    await conn.query('''
      ALTER TABLE ocr_records
      ADD COLUMN IF NOT EXISTS zona TEXT
    ''');

    await conn.query('''
      ALTER TABLE ocr_records
      ADD COLUMN IF NOT EXISTS aduana BOOLEAN DEFAULT FALSE
    ''');

    _schemaReady = true;
  }

  @override
  Future<bool> authenticateUser(UserCredentials credentials) async {
    await _ensureSchema();
    final conn = await _getConnection();
    final email = credentials.email.trim().toLowerCase();
    final password = credentials.password.trim();
    if (email.isEmpty || password.isEmpty) {
      return false;
    }

    final usersColumns = await _getTableColumnsFor(conn, 'users');
    final hasDeletedAt = usersColumns.contains('deleted_at');

    final rows = await conn.query(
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
      return BCrypt.checkpw(password, storedHash);
    }
    return storedHash == password;
  }

  @override
  Future<void> saveScan(ScanResult result) async {
    await _ensureSchema();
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
    final rows = await conn.query(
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
    final rows = await conn.query(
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

  Future<Set<String>> _getPublicTableNames(PostgreSQLConnection conn) async {
    final rows = await conn.query('''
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
      await conn.query('INSERT INTO $packageTable DEFAULT VALUES');
      return;
    }

    final columnsSql = values.keys.join(', ');
    final placeholdersSql = values.keys.map((key) => '@$key').join(', ');
    await conn.query('''
      INSERT INTO $packageTable
      ($columnsSql)
      VALUES
      ($placeholdersSql)
      ''', substitutionValues: values);
  }

  String? _pickExistingTable(Set<String> existingTables, List<String> options) {
    for (final name in options) {
      if (existingTables.contains(name)) return name;
    }
    return null;
  }

  @override
  Future<List<VentanillaOption>> getVentanillas() async {
    await _ensureSchema();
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

    final rows = await conn.query('''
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

  @override
  Future<List<ScanResult>> getAll() async {
    await _ensureSchema();
    final conn = await _getConnection();

    final rows = await conn.query('''
      SELECT code, name, phone, ciudad, zona, aduana, ventanilla_id, created_at
      FROM ocr_records
      ORDER BY created_at DESC
    ''');

    return rows.map((row) {
      final createdAt = row[7];
      return ScanResult(
        barcodeText: (row[0] as String?) ?? '',
        nombre: (row[1] as String?) ?? '',
        telefono: (row[2] as String?) ?? '',
        peso: 0,
        ciudad: (row[3] as String?) ?? '',
        zona: (row[4] as String?) ?? '',
        aduana: (row[5] as bool?) ?? false,
        ventanillaId: (row[6] as num?)?.toInt() ?? _defaultVentanillaId,
        ventanillaNombre: '',
        tipoDocumento: '',
        observaciones: '',
        createdAt: createdAt is DateTime ? createdAt.toLocal() : DateTime.now(),
      );
    }).toList();
  }
}
