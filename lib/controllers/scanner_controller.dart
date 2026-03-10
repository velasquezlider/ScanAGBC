import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/scanned_ficha_data.dart';
import '../repositories/scan_repository.dart';

class ScannerController extends ChangeNotifier {
  ScannerController({required this.scanRepository});

  final ScanRepository scanRepository;
  TextRecognizer? _textRecognizer;
  BarcodeScanner? _barcodeScanner;
  final ValueNotifier<int> _cameraTick = ValueNotifier<int>(0);
  final ValueNotifier<int> _scanTick = ValueNotifier<int>(0);

  CameraController? _cameraController;
  Future<void>? _cameraInitFuture;
  bool _initializingCamera = false;
  bool _isProcessing = false;
  bool _torchEnabled = false;
  String _barcodeResult = 'Sin detectar';
  String _ocrResult = 'Sin detectar';
  String _status = 'Inicia la camara para comenzar a escanear.';
  ScannedFichaData? _lastData;

  static const double scanAreaWidthFactor = 0.94;
  static const double scanAreaHeightFactor = 0.36;

  CameraController? get cameraController => _cameraController;
  ValueListenable<int> get cameraListenable => _cameraTick;
  ValueListenable<int> get scanListenable => _scanTick;
  bool get initializingCamera => _initializingCamera;
  bool get isProcessing => _isProcessing;
  bool get torchEnabled => _torchEnabled;
  String get barcodeResult => _barcodeResult;
  String get ocrResult => _ocrResult;
  String get status => _status;
  ScannedFichaData? get lastData => _lastData;
  bool get hasScanData => _lastData != null;
  bool get hasDetectedContent =>
      _barcodeResult != 'Sin detectar' || _ocrResult != 'Sin detectar';
  bool get cameraReady =>
      _cameraController != null && _cameraController!.value.isInitialized;

  void _notifyCameraUi() {
    _cameraTick.value = _cameraTick.value + 1;
    notifyListeners();
  }

  void _notifyScanUi() {
    _scanTick.value = _scanTick.value + 1;
    notifyListeners();
  }

  Future<void> initCamera() async {
    if (cameraReady) return;
    if (_cameraInitFuture != null) {
      await _cameraInitFuture;
      return;
    }

    _initializingCamera = true;
    _notifyCameraUi();
    _cameraInitFuture = _doInitCamera();
    try {
      await _cameraInitFuture;
    } finally {
      _cameraInitFuture = null;
      _initializingCamera = false;
      _notifyCameraUi();
    }
  }

  Future<void> _doInitCamera() async {
    try {
      final cameras = await availableCameras();
      final backCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        backCamera,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );

      await controller.initialize();
      await controller.setFlashMode(FlashMode.off);
      _torchEnabled = false;
      _cameraController = controller;
    } catch (_) {
      _status = 'No se pudo iniciar la camara. Intenta nuevamente.';
      _notifyScanUi();
    }
  }

  Future<void> scanFicha() async {
    if (_isProcessing) return;
    if (!cameraReady) {
      await initCamera();
    }
    if (!cameraReady) return;
    final controller = _cameraController!;

    _isProcessing = true;
    _status = 'Escaneando ficha tecnica...';
    _notifyScanUi();

    try {
      final photo = await controller.takePicture();
      await _scanFromImagePath(photo.path);
    } catch (_) {
      _status = 'Error al escanear. Intenta nuevamente.';
    } finally {
      _isProcessing = false;
      _notifyScanUi();
    }
  }

  Future<void> toggleTorch() async {
    if (!cameraReady) {
      await initCamera();
    }
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    final nextMode = _torchEnabled ? FlashMode.off : FlashMode.torch;
    try {
      await controller.setFlashMode(nextMode);
      _torchEnabled = nextMode == FlashMode.torch;
      _notifyCameraUi();
    } catch (_) {
      _status = 'No se pudo cambiar la linterna.';
      _notifyScanUi();
    }
  }

  Future<void> scanFichaFromImagePath(
    String imagePath, {
    Rect? normalizedBarcodeRoi,
    Rect? normalizedOcrRoi,
  }) async {
    if (_isProcessing) return;

    _isProcessing = true;
    _status = 'Escaneando imagen de galeria...';
    _notifyScanUi();

    try {
      await _scanFromImagePath(
        imagePath,
        normalizedBarcodeRoi: normalizedBarcodeRoi,
        normalizedOcrRoi: normalizedOcrRoi,
      );
    } catch (_) {
      _status = 'Error al escanear. Intenta nuevamente.';
    } finally {
      _isProcessing = false;
      _notifyScanUi();
    }
  }

  void clearScanData() {
    _barcodeResult = 'Sin detectar';
    _ocrResult = 'Sin detectar';
    _lastData = null;
    _status = 'Resultados limpiados. Lista la ficha para un nuevo escaneo.';
    _notifyScanUi();
  }

  Future<void> _scanFromImagePath(
    String imagePath, {
    Rect? normalizedBarcodeRoi,
    Rect? normalizedOcrRoi,
  }) async {
    final barcodeScanner = _barcodeScanner ??= BarcodeScanner();
    final textRecognizer = _textRecognizer ??= TextRecognizer();
    final inputImage = InputImage.fromFilePath(imagePath);
    final imageSize = await _readImageSize(imagePath);
    final defaultRoi = _buildScanRoi(imageSize);
    final barcodeRoi = normalizedBarcodeRoi == null
        ? defaultRoi
        : _buildRoiFromNormalizedRect(
            size: imageSize,
            normalizedRoi: normalizedBarcodeRoi,
          );
    final ocrRoi = normalizedOcrRoi == null
        ? defaultRoi
        : _buildRoiFromNormalizedRect(
            size: imageSize,
            normalizedRoi: normalizedOcrRoi,
          );
    final responses = await Future.wait([
      barcodeScanner.processImage(inputImage),
      textRecognizer.processImage(inputImage),
    ]);

    final allBarcodes = responses[0] as List<Barcode>;
    final recognizedText = responses[1] as RecognizedText;
    final barcodes = allBarcodes
        .where((barcode) => _rectCenterInRoi(barcode.boundingBox, barcodeRoi))
        .toList();
    final ocrRoiBarcodes = allBarcodes
        .where((barcode) => _rectCenterInRoi(barcode.boundingBox, ocrRoi))
        .toList();

    final barcodeText = _collectBarcodes(barcodes);
    final ocrText = _extractTextFromRoiWithoutBarcodes(
      recognizedText,
      ocrRoiBarcodes,
      ocrRoi,
    );

    final normalizedBarcodeText = barcodeText.trim();
    final normalizedOcrText = ocrText.trim();
    final nothingDetected =
        normalizedBarcodeText.isEmpty && normalizedOcrText.isEmpty;

    _applyScanOutput(
      barcodeText: normalizedBarcodeText,
      ocrText: normalizedOcrText,
      statusMessage: nothingDetected
          ? 'No se detecto informacion. Ajusta distancia, luz y encuadre.'
          : 'Resultados detectados.',
    );
  }

  void _applyScanOutput({
    required String barcodeText,
    required String ocrText,
    required String statusMessage,
  }) {
    _barcodeResult = barcodeText.isEmpty ? 'Sin detectar' : barcodeText;
    _ocrResult = ocrText.isEmpty ? 'Sin detectar' : ocrText;
    _status = statusMessage;
    _lastData = _buildStructuredData(
      barcodeText: barcodeText,
      ocrText: ocrText,
    );
    _notifyScanUi();
  }

  String _collectBarcodes(List<Barcode> barcodes) {
    if (barcodes.isEmpty) return '';

    final sorted = [...barcodes]
      ..sort((a, b) => _barcodeArea(b).compareTo(_barcodeArea(a)));

    final values = <String>{};
    for (final barcode in sorted) {
      final value = (barcode.displayValue ?? barcode.rawValue ?? '').trim();
      if (value.isNotEmpty) values.add(value);
    }
    return values.join('\n');
  }

  double _barcodeArea(Barcode barcode) {
    final rect = barcode.boundingBox;
    return rect.width * rect.height;
  }

  String _extractTextFromRoiWithoutBarcodes(
    RecognizedText recognizedText,
    List<Barcode> barcodes,
    Rect roi,
  ) {
    final lines = recognizedText.blocks.expand((block) => block.lines).toList();
    if (lines.isEmpty) return recognizedText.text.trim();

    final filteredLines = lines
        .where(
          (line) =>
              line.text.trim().isNotEmpty &&
              _rectCenterInRoi(line.boundingBox, roi) &&
              !_isOverBarcode(line.boundingBox, barcodes),
        )
        .map((line) => line.text.trim())
        .where((text) => text.isNotEmpty)
        .toList();

    if (filteredLines.isNotEmpty) return filteredLines.join('\n');

    final nonBarcodeLines = lines
        .where(
          (line) =>
              line.text.trim().isNotEmpty &&
              !_isOverBarcode(line.boundingBox, barcodes),
        )
        .map((line) => line.text.trim())
        .where((text) => text.isNotEmpty)
        .toList();

    if (nonBarcodeLines.isNotEmpty) return nonBarcodeLines.join('\n');
    return recognizedText.text.trim();
  }

  Future<Size> _readImageSize(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return Size(frame.image.width.toDouble(), frame.image.height.toDouble());
  }

  Rect _buildScanRoi(Size size) {
    final width = size.width * scanAreaWidthFactor;
    final height = size.height * scanAreaHeightFactor;
    final left = (size.width - width) / 2;
    final top = (size.height - height) / 2;
    return Rect.fromLTWH(left, top, width, height);
  }

  Rect _buildRoiFromNormalizedRect({
    required Size size,
    required Rect normalizedRoi,
  }) {
    final left = (normalizedRoi.left).clamp(0.0, 1.0);
    final top = (normalizedRoi.top).clamp(0.0, 1.0);
    final right = (normalizedRoi.right).clamp(0.0, 1.0);
    final bottom = (normalizedRoi.bottom).clamp(0.0, 1.0);

    if (right <= left || bottom <= top) {
      return Rect.fromLTWH(0, 0, size.width, size.height);
    }

    return Rect.fromLTRB(
      size.width * left,
      size.height * top,
      size.width * right,
      size.height * bottom,
    );
  }

  bool _rectCenterInRoi(Rect rect, Rect roi) {
    final center = rect.center;
    return roi.contains(center);
  }

  bool _isOverBarcode(Rect lineRect, List<Barcode> barcodes) {
    for (final barcode in barcodes) {
      final barcodeRect = barcode.boundingBox;
      if (lineRect.overlaps(barcodeRect.inflate(6))) return true;
    }
    return false;
  }

  ScannedFichaData _buildStructuredData({
    required String barcodeText,
    required String ocrText,
  }) {
    if (ocrText.trim().isEmpty) {
      return ScannedFichaData(
        barcode: _firstLine(barcodeText),
        nombre: '',
        direccion: '',
        telefono: '',
        ocrRaw: '',
        ocrTokens: const [],
      );
    }

    final lines = ocrText
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final nombre =
        _sanitizeNameCandidate(
          _extractByLabel(
            lines,
            labels: const ['nombre', 'destinatario', 'cliente'],
          ),
        ) ??
        _extractLikelyName(lines) ??
        '';
    final nombreFinal = _sanitizeNameCandidate(nombre) ?? '';

    final direccion =
        _extractByLabel(
          lines,
          labels: const ['direccion', 'dirección', 'domicilio'],
        ) ??
        _extractLikelyAddress(lines) ??
        '';

    final telefono = _extractPhone(lines.join(' ')) ?? '';

    return ScannedFichaData(
      barcode: _firstLine(barcodeText),
      nombre: nombreFinal,
      direccion: direccion,
      telefono: telefono,
      ocrRaw: ocrText,
      ocrTokens: _parseOcrTokens(ocrText),
    );
  }

  List<String> _parseOcrTokens(String raw) {
    return raw
        .split(RegExp(r'\s+'))
        .map(
          (token) => token.trim().replaceAll(RegExp(r'^[^\w+]+|[^\w]+$'), ''),
        )
        .where((token) => token.isNotEmpty)
        .take(300)
        .toList(growable: false);
  }

  String _firstLine(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split('\n').first.trim();
  }

  String? _extractByLabel(List<String> lines, {required List<String> labels}) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();
      for (final label in labels) {
        if (!lower.contains(label)) continue;
        if (_isLikelyLabelOnlyLine(line, label) && i + 1 < lines.length) {
          final nextLine = lines[i + 1].trim();
          if (nextLine.isNotEmpty) return nextLine;
        }
        if (line.contains(':')) {
          final parts = line.split(':');
          if (parts.length > 1) {
            final value = parts.sublist(1).join(':').trim();
            if (value.isNotEmpty) return value;
          }
        }
        final replaced = line
            .replaceAll(RegExp('(?i)$label'), '')
            .replaceAll('-', ' ')
            .trim();
        if (replaced.isNotEmpty) return replaced;
      }
    }
    return null;
  }

  bool _isLikelyLabelOnlyLine(String line, String label) {
    final normalizedLine = _normalizeText(
      line.replaceAll(RegExp(r'[:\-\s]+'), ''),
    );
    final normalizedLabel = _normalizeText(label);
    return normalizedLine == normalizedLabel;
  }

  String? _extractLikelyName(List<String> lines) {
    var bestScore = -999;
    String? bestLine;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final score = _scoreNameCandidate(
        line: line,
        lineIndex: i,
        totalLines: lines.length,
      );
      if (score > bestScore) {
        bestScore = score;
        bestLine = line;
      }
    }

    if (bestLine == null || bestScore < 3) return null;
    if (_isBoliviaDepartmentLine(bestLine)) return null;
    return bestLine;
  }

  int _scoreNameCandidate({
    required String line,
    required int lineIndex,
    required int totalLines,
  }) {
    final lower = line.toLowerCase();
    final normalized = _normalizeText(lower);

    if (lower.length < 6 || lower.length > 60) return -20;
    if (RegExp(r'\d').hasMatch(line)) return -20;
    if (_normalizedContainsAny(lower, _nameContextStopwords)) return -12;
    if (_isBoliviaDepartmentLine(line) ||
        _containsBoliviaDepartmentMention(line)) {
      return -40;
    }

    final words = _tokenizeWords(line);
    if (words.isEmpty) return -20;
    if (words.length == 1 || words.length > 5) return -8;

    var score = 0;
    if (words.length >= 2 && words.length <= 4) {
      score += 5;
    } else {
      score += 1;
    }

    for (final word in words) {
      if (word.length < 2) {
        score -= 2;
        continue;
      }
      final startsUpper = RegExp(r'^[A-ZÁÉÍÓÚÜÑ]').hasMatch(word);
      final allUpper = word == word.toUpperCase();
      if (startsUpper || allUpper) score += 1;
    }

    final lettersOnly = line.replaceAll(RegExp(r'[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]'), '');
    if (lettersOnly.length >= 6 && lettersOnly == lettersOnly.toUpperCase()) {
      score -= 5;
    }

    if (normalized.contains('ficha tecnica') ||
        normalized.contains('datos basicos') ||
        normalized.contains('informacion basica')) {
      score -= 8;
    }

    final topHalfLimit = (totalLines * 0.55).ceil();
    if (lineIndex <= topHalfLimit) {
      score += 1;
    } else {
      score -= 1;
    }

    return score;
  }

  String? _sanitizeNameCandidate(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (_isBoliviaDepartmentLine(trimmed) ||
        _containsBoliviaDepartmentMention(trimmed)) {
      return null;
    }
    return trimmed;
  }

  List<String> _tokenizeWords(String line) {
    return line
        .split(RegExp(r'\s+'))
        .map((part) => part.replaceAll(RegExp(r'[^A-Za-zÁÉÍÓÚÜÑáéíóúüñ]'), ''))
        .where((part) => part.isNotEmpty)
        .toList();
  }

  bool _normalizedContainsAny(String text, List<String> needles) {
    final normalized = _normalizeText(text);
    final tokens = normalized.split(RegExp(r'[^a-z0-9]+')).toSet();

    for (final needle in needles) {
      if (needle.contains(' ')) {
        if (normalized.contains(needle)) return true;
        continue;
      }
      if (tokens.contains(needle)) return true;
    }
    return false;
  }

  bool _isBoliviaDepartmentLine(String text) {
    final normalized = _normalizeText(text).trim();
    if (normalized.isEmpty) return false;

    final normalizedCompact = normalized
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
    if (normalizedCompact.isEmpty) return false;

    if (_boliviaDepartmentAbbreviations.contains(normalizedCompact)) {
      return true;
    }

    for (final department in _boliviaDepartments) {
      if (normalizedCompact == department) return true;
    }

    final hasDepartmentContext = _departmentContextWords.any(
      (word) => RegExp('(^|\\s)$word(\\s|\$)').hasMatch(normalizedCompact),
    );
    if (hasDepartmentContext) {
      for (final department in _boliviaDepartments) {
        if (RegExp(
          '(^|\\s)${RegExp.escape(department)}(\\s|\$)',
        ).hasMatch(normalizedCompact)) {
          return true;
        }
      }
    }

    final words = normalizedCompact.split(RegExp(r'\s+'));
    if (words.length <= 3) {
      for (final department in _boliviaDepartments) {
        if (RegExp(
          '(^|\\s)${RegExp.escape(department)}(\\s|\$)',
        ).hasMatch(normalizedCompact)) {
          return true;
        }
      }
    }
    return false;
  }

  bool _containsBoliviaDepartmentMention(String text) {
    final normalized = _normalizeText(text);
    final compact = normalized.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    if (compact.isEmpty) return false;

    if (_boliviaDepartmentAbbreviations.contains(compact)) return true;

    for (final department in _boliviaDepartments) {
      if (RegExp(
        '(^|\\s)${RegExp.escape(department)}(\\s|\$)',
      ).hasMatch(compact)) {
        return true;
      }
    }
    return false;
  }

  String _normalizeText(String text) {
    return text
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u')
        .replaceAll('ü', 'u')
        .replaceAll('ñ', 'n');
  }

  String? _extractLikelyAddress(List<String> lines) {
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.contains('av') ||
          lower.contains('avenida') ||
          lower.contains('calle') ||
          lower.contains('zona') ||
          lower.contains('barrio') ||
          lower.contains('nro') ||
          lower.contains('#')) {
        return line;
      }
    }
    return null;
  }

  String? _extractPhone(String text) {
    final match = RegExp(r'(\+?591[\s-]?)?(\d[\s-]?){7,8}').firstMatch(text);
    if (match == null) return null;
    final raw = match.group(0) ?? '';
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7) return null;
    return digits;
  }

  static const List<String> _nameContextStopwords = [
    'nombre',
    'destinatario',
    'cliente',
    'ficha',
    'tecnica',
    'ficha tecnica',
    'informacion',
    'datos',
    'basicos',
    'direccion',
    'domicilio',
    'calle',
    'avenida',
    'av ',
    'zona',
    'barrio',
    'nro',
    'numero',
    'telefono',
    'celular',
    'whatsapp',
    'factura',
    'codigo',
    'cod',
    'detalle',
    'producto',
    'cantidad',
    'precio',
    'total',
    'nit',
    'ci',
  ];

  static const List<String> _boliviaDepartments = [
    'la paz',
    'cochabamba',
    'santa cruz',
    'oruro',
    'potosi',
    'chuquisaca',
    'tarija',
    'beni',
    'pando',
    'santa cruz de la sierra',
  ];

  static const Set<String> _boliviaDepartmentAbbreviations = {
    'lpz',
    'cbb',
    'cbba',
    'scz',
    'oru',
    'pts',
    'chq',
    'tja',
    'bni',
    'pnd',
  };

  static const List<String> _departmentContextWords = [
    'departamento',
    'depto',
    'dpto',
    'ciudad',
    'provincia',
  ];

  @override
  void dispose() {
    _torchEnabled = false;
    _cameraController?.dispose();
    _textRecognizer?.close();
    _barcodeScanner?.close();
    _cameraTick.dispose();
    _scanTick.dispose();
    super.dispose();
  }
}
