import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/scanned_ficha_data.dart';
import '../repositories/scan_repository.dart';
import '../utils/ocr_parser.dart';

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
  bool _cameraPermissionDenied = false;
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
  bool get cameraPermissionDenied => _cameraPermissionDenied;
  String get barcodeResult => _barcodeResult;
  String get ocrResult => _ocrResult;
  String get status => _status;
  ScannedFichaData? get lastData => _lastData;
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
      _cameraPermissionDenied = false;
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
    } on CameraException catch (error) {
      final lowerCode = error.code.toLowerCase();
      final denied = lowerCode.contains('cameraaccessdenied');
      _cameraPermissionDenied = denied;
      _status = denied
          ? 'Permiso de camara denegado. Habilitalo en Ajustes > Apps > ScanAGBC > Permisos.'
          : 'No se pudo iniciar la camara. Intenta nuevamente.';
      _notifyScanUi();
    } catch (_) {
      _cameraPermissionDenied = false;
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
      await _scanFromImagePath(
        photo.path,
        useRoiFiltering: true,
        deleteImageOnFinish: true,
      );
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
    Size? imageSize,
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
        imageSize: imageSize,
      );
    } catch (_) {
      _status = 'Error al escanear. Intenta nuevamente.';
    } finally {
      _isProcessing = false;
      _notifyScanUi();
    }
  }

  Future<void> _scanFromImagePath(
    String imagePath, {
    Rect? normalizedBarcodeRoi,
    Rect? normalizedOcrRoi,
    Size? imageSize,
    bool useRoiFiltering = true,
    bool deleteImageOnFinish = false,
  }) async {
    try {
      final barcodeScanner = _barcodeScanner ??= BarcodeScanner();
      final textRecognizer = _textRecognizer ??= TextRecognizer();
      final inputImage = InputImage.fromFilePath(imagePath);
      final resolvedSize = imageSize ?? await _readImageSize(imagePath);
      final fullRoi = Rect.fromLTWH(
        0,
        0,
        resolvedSize.width,
        resolvedSize.height,
      );
      final defaultRoi = useRoiFiltering
          ? _buildScanRoi(resolvedSize)
          : fullRoi;
      final barcodeRoi = normalizedBarcodeRoi == null
          ? defaultRoi
          : _buildRoiFromNormalizedRect(
              size: resolvedSize,
              normalizedRoi: normalizedBarcodeRoi,
            );
      final ocrRoi = normalizedOcrRoi == null
          ? defaultRoi
          : _buildRoiFromNormalizedRect(
              size: resolvedSize,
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

      await _applyScanOutput(
        barcodeText: normalizedBarcodeText,
        ocrText: normalizedOcrText,
        statusMessage: nothingDetected
            ? 'No se detecto informacion. Ajusta distancia, luz y encuadre.'
            : 'Resultados detectados.',
      );
    } finally {
      if (deleteImageOnFinish) {
        await _cleanupScanImage(imagePath);
      }
    }
  }

  Future<void> _applyScanOutput({
    required String barcodeText,
    required String ocrText,
    required String statusMessage,
  }) async {
    _barcodeResult = barcodeText.isEmpty ? 'Sin detectar' : barcodeText;
    _ocrResult = ocrText.isEmpty ? 'Sin detectar' : ocrText;
    _status = statusMessage;
    try {
      _lastData = await compute(parseScannedFichaData, {
        'barcodeText': barcodeText,
        'ocrText': ocrText,
      });
    } catch (e) {
      try {
        _lastData = parseScannedFichaData({
          'barcodeText': barcodeText,
          'ocrText': ocrText,
        });
      } catch (e) {
        _lastData = ScannedFichaData(
          barcode: barcodeText.trim(),
          nombre: '',
          direccion: '',
          telefono: '',
          ocrRaw: ocrText,
          ocrTokens: const [],
        );
      }
    }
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

  Future<void> _cleanupScanImage(String imagePath) async {
    try {
      final file = File(imagePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup failures for temporary camera images.
    }
  }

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
