import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../controllers/scanner_controller.dart';
import '../../models/scan_result.dart';
import '../../services/app_services.dart';
import '../../theme/app_theme.dart';
import '../../utils/user_display.dart';
import 'gallery_roi_page.dart';
import 'scan_confirm_page.dart';
import 'widgets/scanner/profile_drawer.dart';
import 'widgets/scanner/scanner_body.dart';
import 'widgets/scanner/torch_action_button.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({
    super.key,
    required this.controller,
    required this.services,
    required this.userEmail,
    required this.isDevMode,
    required this.connectedDatabaseName,
    required this.connectedDatabaseHost,
  });

  final ScannerController controller;
  final AppServices services;
  final String userEmail;
  final bool isDevMode;
  final String connectedDatabaseName;
  final String connectedDatabaseHost;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage>
    with SingleTickerProviderStateMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final AnimationController _lineController;
  final ImagePicker _imagePicker = ImagePicker();
  late final _sessionSecurityService = widget.services.sessionSecurityService;
  late final _biometricAuthService = widget.services.biometricAuthService;
  late final String _displayName;
  bool _rememberSession = false;
  bool _useBiometric = false;
  bool _biometricAvailable = false;
  bool _scanActionLocked = false;
  final List<String> _recentCodes = [];
  String? _lastAddedBarcodeSnapshot;
  SharedPreferences? _prefs;
  Timer? _persistRecentCodesTimer;
  bool _recentCodesDirty = false;

  static const String _recentCodesKey = 'scanner_recent_codes';
  static const int _recentCodesLimit = 3;

  @override
  void initState() {
    super.initState();
    _displayName = displayNameFromEmail(widget.userEmail);
    _lineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _loadSecurityPreferences();
    _loadRecentCodes();
  }

  @override
  void dispose() {
    _persistRecentCodesTimer?.cancel();
    if (_recentCodesDirty) {
      unawaited(_flushRecentCodes());
    }
    _lineController.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  void _logout() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _loadSecurityPreferences() async {
    final rememberSessionEnabled = await _sessionSecurityService
        .isRememberSessionEnabled();
    final savedEmail = await _sessionSecurityService.readSessionEmail();
    final biometricEnabled = await _sessionSecurityService.isBiometricEnabled();
    final biometricAvailable = await _biometricAuthService.isAvailable();

    if (rememberSessionEnabled &&
        (savedEmail == null || savedEmail.trim().isEmpty)) {
      await _sessionSecurityService.saveSessionEmail(widget.userEmail);
    }

    if (!mounted) return;
    setState(() {
      _rememberSession = rememberSessionEnabled;
      _useBiometric = _rememberSession && biometricEnabled;
      _biometricAvailable = biometricAvailable;
    });
  }

  Future<void> _setRememberSession(bool enabled) async {
    if (enabled) {
      await _sessionSecurityService.setRememberSessionEnabled(true);
      await _sessionSecurityService.saveSessionEmail(widget.userEmail);
      if (!mounted) return;
      setState(() {
        _rememberSession = true;
      });
      return;
    }

    await _sessionSecurityService.clearSession();
    if (!mounted) return;
    setState(() {
      _rememberSession = false;
      _useBiometric = false;
    });
  }

  Future<void> _setUseBiometric(bool enabled) async {
    if (!_rememberSession) return;
    if (!_biometricAvailable && enabled) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Este dispositivo no tiene huella disponible.'),
          ),
        );
      }
      return;
    }

    await _sessionSecurityService.setBiometricEnabled(enabled);
    if (!mounted) return;
    setState(() {
      _useBiometric = enabled;
    });
  }

  Future<void> _scanFromGalleryWithCrop() async {
    if (_scanActionLocked) return;
    final controller = widget.controller;
    if (controller.isProcessing) return;

    _scanActionLocked = true;
    try {
      final image = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (!mounted || image == null) return;

      final hasSelection =
          await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) =>
                  GalleryRoiPage(imagePath: image.path, controller: controller),
            ),
          ) ==
          true;
      if (!hasSelection || !mounted) return;
      await _openScanConfirmPage();
    } finally {
      _scanActionLocked = false;
    }
  }

  Future<void> _scanFromCameraAndShowModal() async {
    if (_scanActionLocked) return;
    final controller = widget.controller;
    if (controller.isProcessing) return;
    if (!controller.cameraReady) {
      _scanActionLocked = true;
      try {
        await controller.initCamera();
        if (!mounted) return;
        if (controller.cameraReady) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Camara activada. Ahora toca Escanear.'),
            ),
          );
        } else {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(controller.status)));
          if (controller.cameraPermissionDenied) {
            await _showCameraPermissionHelpDialog();
          }
        }
      } finally {
        _scanActionLocked = false;
      }
      return;
    }
    _scanActionLocked = true;
    try {
      await controller.scanFicha();
      if (!mounted) return;
      await _showScanResultModalIfDetected();
    } finally {
      _scanActionLocked = false;
    }
  }

  Future<void> _showCameraPermissionHelpDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Permiso de camara requerido'),
          content: const Text(
            'Para escanear, habilita la camara en:\n'
            'Ajustes > Apps > ScanAGBC > Permisos > Camara.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Entendido'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showScanResultModalIfDetected() async {
    final controller = widget.controller;
    if (!controller.hasDetectedContent) return;
    _captureRecentCodes();

    final continueToConfirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: AppTheme.yellowField,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppTheme.blue),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Escaneo completado',
                  style: TextStyle(
                    color: AppTheme.blue,
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 10),
                _ScanSummaryBox(
                  title: 'Codigo de barras',
                  value: controller.barcodeResult,
                ),
                const SizedBox(height: 8),
                _ScanSummaryBox(
                  title: 'Texto OCR',
                  value: controller.ocrResult,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: const Text('Cerrar'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.blue,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Continuar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );

    if (continueToConfirm == true && mounted) {
      await _openScanConfirmPage();
    }
  }

  Future<void> _openScanConfirmPage() async {
    final scannerController = widget.controller;
    _captureRecentCodes();
    final cameraController = scannerController.cameraController;
    final canPausePreview =
        cameraController != null && cameraController.value.isInitialized;

    if (canPausePreview) {
      try {
        await cameraController.pausePreview();
      } catch (_) {
        // Continue even if preview pause is not supported on the device.
      }
    }

    try {
      if (!mounted || !scannerController.hasDetectedContent) return;
      if (scannerController.lastData == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No se pudo preparar los datos escaneados. Intenta nuevamente.',
              ),
            ),
          );
        }
        return;
      }
      await Navigator.of(context).push(
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              ScanConfirmPage(
                data: scannerController.lastData!,
                scanRepository: scannerController.scanRepository,
                onSaved: _addConfirmedResult,
              ),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        ),
      );
    } finally {
      if (mounted && canPausePreview) {
        try {
          await cameraController.resumePreview();
        } catch (_) {
          // Ignore resume failures to avoid blocking navigation return.
        }
      }
    }
  }

  void _captureRecentCodes() {
    final raw = widget.controller.barcodeResult.trim();
    if (raw.isEmpty || raw == 'Sin detectar') return;
    if (raw == _lastAddedBarcodeSnapshot) return;
    _lastAddedBarcodeSnapshot = raw;

    final codes = raw
        .split('\n')
        .map((code) => code.trim())
        .where((code) => code.isNotEmpty)
        .toList();
    _insertRecentCodes(codes);
  }

  void _insertRecentCodes(List<String> codes) {
    if (codes.isEmpty) return;

    setState(() {
      for (final code in codes) {
        _recentCodes.remove(code);
        _recentCodes.insert(0, code);
      }
      if (_recentCodes.length > _recentCodesLimit) {
        _recentCodes.removeRange(_recentCodesLimit, _recentCodes.length);
      }
    });

    _schedulePersistRecentCodes();
  }

  Future<void> _loadRecentCodes() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList(_recentCodesKey) ?? const <String>[];
    if (!mounted) return;
    _prefs = prefs;
    if (stored.isEmpty) return;
    setState(() {
      _recentCodes
        ..clear()
        ..addAll(stored.take(_recentCodesLimit));
    });
  }

  Future<void> _persistRecentCodes() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setStringList(
      _recentCodesKey,
      List<String>.from(_recentCodes.take(_recentCodesLimit)),
    );
  }

  void _schedulePersistRecentCodes() {
    _recentCodesDirty = true;
    _persistRecentCodesTimer?.cancel();
    _persistRecentCodesTimer = Timer(
      const Duration(milliseconds: 600),
      _flushRecentCodes,
    );
  }

  Future<void> _flushRecentCodes() async {
    if (!_recentCodesDirty) return;
    _recentCodesDirty = false;
    await _persistRecentCodes();
  }

  void _addConfirmedResult(ScanResult result) {
    final code = result.barcodeText.trim();
    if (code.isEmpty) return;
    _insertRecentCodes([code]);
  }

  Future<void> _showRecentCodes() async {
    if (_recentCodes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Aun no hay codigos escaneados.')),
        );
      }
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          decoration: BoxDecoration(
            color: AppTheme.yellowField,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            border: Border.all(color: AppTheme.blue, width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x331B305F),
                blurRadius: 18,
                offset: Offset(0, -6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.list_alt_rounded,
                    color: AppTheme.blue,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Ultimos codigos escaneados',
                      style: TextStyle(
                        color: AppTheme.blue,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x66FFFFFF),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0x661B305F)),
                    ),
                    child: Text(
                      '${_recentCodes.length}',
                      style: const TextStyle(
                        color: AppTheme.blue,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Toca un codigo para copiarlo.',
                style: TextStyle(
                  color: AppTheme.blueMid,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _recentCodes.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final code = _recentCodes[index];
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: code));
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Codigo copiado al portapapeles.'),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Ink(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCCFFF7E7),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0x661B305F)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFE9A8),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0x801B305F),
                                  ),
                                ),
                                child: Text(
                                  '${index + 1}',
                                  style: const TextStyle(
                                    color: AppTheme.blue,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  code,
                                  style: const TextStyle(
                                    color: AppTheme.blue,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.copy_rounded,
                                color: AppTheme.blue,
                                size: 18,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        title: const Text('Escaneo'),
        backgroundColor: AppTheme.yellow,
        foregroundColor: AppTheme.blue,
        actions: [
          TorchActionButton(controller: widget.controller),
          IconButton(
            tooltip: 'Perfil',
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      endDrawer: ProfileDrawer(
        displayName: _displayName,
        email: widget.userEmail,
        isDevMode: widget.isDevMode,
        connectedDatabaseName: widget.connectedDatabaseName,
        connectedDatabaseHost: widget.connectedDatabaseHost,
        rememberSession: _rememberSession,
        useBiometric: _useBiometric,
        biometricAvailable: _biometricAvailable,
        onRememberSessionChanged: _setRememberSession,
        onUseBiometricChanged: _setUseBiometric,
        onLogout: _logout,
      ),
      body: ScannerBody(
        controller: widget.controller,
        lineAnimation: _lineController,
        onScanFromCamera: _scanFromCameraAndShowModal,
        onScanFromGallery: _scanFromGalleryWithCrop,
        onShowRecentCodes: _showRecentCodes,
      ),
    );
  }
}

class _ScanSummaryBox extends StatelessWidget {
  const _ScanSummaryBox({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.yellowSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.blue),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppTheme.blue,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(
            value,
            style: const TextStyle(
              color: AppTheme.blue,
              fontWeight: FontWeight.w600,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}
