import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../controllers/scanner_controller.dart';
import '../../models/scan_result.dart';
import '../../services/biometric_auth_service.dart';
import '../../services/session_security_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/user_display.dart';
import 'gallery_roi_page.dart';
import 'scan_confirm_page.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({
    super.key,
    required this.controller,
    required this.userEmail,
    required this.isDevMode,
    required this.connectedDatabaseName,
    required this.connectedDatabaseHost,
  });

  final ScannerController controller;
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
  final SessionSecurityService _sessionSecurityService =
      SessionSecurityService();
  final BiometricAuthService _biometricAuthService = BiometricAuthService();
  late final String _displayName;
  bool _rememberSession = false;
  bool _useBiometric = false;
  bool _biometricAvailable = false;
  bool _scanActionLocked = false;
  final List<String> _recentCodes = [];
  String? _lastAddedBarcodeSnapshot;
  SharedPreferences? _prefs;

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
    _lineController.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  void _logout() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _loadSecurityPreferences() async {
    final savedEmail = await _sessionSecurityService.readSessionEmail();
    final biometricEnabled = await _sessionSecurityService.isBiometricEnabled();
    final biometricAvailable = await _biometricAuthService.isAvailable();

    if (!mounted) return;
    setState(() {
      _rememberSession = savedEmail != null && savedEmail.trim().isNotEmpty;
      _useBiometric = _rememberSession && biometricEnabled;
      _biometricAvailable = biometricAvailable;
    });
  }

  Future<void> _setRememberSession(bool enabled) async {
    if (enabled) {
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

      final hasSelection = await Navigator.of(context).push<bool>(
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Camara activada. Ahora toca Escanear.'),
          ),
        );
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

    _persistRecentCodes();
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                            border: Border.all(
                              color: const Color(0x661B305F),
                            ),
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
          _TorchActionButton(controller: widget.controller),
          IconButton(
            tooltip: 'Perfil',
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      endDrawer: _ProfileDrawer(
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
      body: _ScannerBody(
        controller: widget.controller,
        lineAnimation: _lineController,
        onScanFromCamera: _scanFromCameraAndShowModal,
        onScanFromGallery: _scanFromGalleryWithCrop,
        onShowRecentCodes: _showRecentCodes,
      ),
    );
  }
}

class _TorchActionButton extends StatelessWidget {
  const _TorchActionButton({required this.controller});

  final ScannerController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.cameraListenable,
      builder: (context, _) {
        return IconButton(
          tooltip: controller.torchEnabled
              ? 'Apagar linterna'
              : 'Encender linterna',
          onPressed: controller.cameraReady ? controller.toggleTorch : null,
          icon: Icon(
            controller.torchEnabled
                ? Icons.flashlight_on_rounded
                : Icons.flashlight_off_rounded,
          ),
        );
      },
    );
  }
}

class _ProfileDrawer extends StatelessWidget {
  const _ProfileDrawer({
    required this.displayName,
    required this.email,
    required this.isDevMode,
    required this.connectedDatabaseName,
    required this.connectedDatabaseHost,
    required this.rememberSession,
    required this.useBiometric,
    required this.biometricAvailable,
    required this.onRememberSessionChanged,
    required this.onUseBiometricChanged,
    required this.onLogout,
  });

  final String displayName;
  final String email;
  final bool isDevMode;
  final String connectedDatabaseName;
  final String connectedDatabaseHost;
  final bool rememberSession;
  final bool useBiometric;
  final bool biometricAvailable;
  final ValueChanged<bool> onRememberSessionChanged;
  final ValueChanged<bool> onUseBiometricChanged;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return Drawer(
      width: 285,
      backgroundColor: const Color(0xFFFFF3CF),
      child: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [AppTheme.yellowLight, Color(0xFFF3DEAA)],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 0.25,
                    child: Image.asset(
                      'assets/images/logo.png',
                      height: 64,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.yellow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.blue),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x331B305F),
                          blurRadius: 14,
                          offset: Offset(0, 7),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const CircleAvatar(
                              radius: 23,
                              backgroundColor: AppTheme.blue,
                              child: Icon(
                                Icons.person_rounded,
                                color: AppTheme.yellowField,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppTheme.blue,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    email,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppTheme.blue,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFE9A8),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0x801B305F)),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.verified_user_outlined,
                                size: 16,
                                color: AppTheme.blue,
                              ),
                              SizedBox(width: 7),
                              Text(
                                'Cuenta activa',
                                style: TextStyle(
                                  color: AppTheme.blue,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (isDevMode) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x80FFE1A8),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0x801B305F)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'DEV | BD: $connectedDatabaseName',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.blue,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'IP: $connectedDatabaseHost',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.blue,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  const _DrawerSectionTitle(
                    icon: Icons.security_outlined,
                    title: 'Seguridad',
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x80FFF1CF),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x661B305F)),
                    ),
                    child: Column(
                      children: [
                        _DrawerSwitchTile(
                          icon: Icons.schedule_rounded,
                          label: 'Recordar sesion',
                          value: rememberSession,
                          onChanged: onRememberSessionChanged,
                        ),
                        const Divider(height: 8, color: Color(0x331B305F)),
                        _DrawerSwitchTile(
                          icon: biometricAvailable
                              ? Icons.fingerprint_rounded
                              : Icons.block_rounded,
                          label: biometricAvailable
                              ? 'Usar huella para ingresar'
                              : 'Huella no disponible',
                          value:
                              rememberSession &&
                              biometricAvailable &&
                              useBiometric,
                          onChanged: rememberSession && biometricAvailable
                              ? onUseBiometricChanged
                              : null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const _DrawerSectionTitle(
                    icon: Icons.logout_rounded,
                    title: 'Sesion',
                  ),
                  const SizedBox(height: 8),
                  _DrawerActionButton(
                    icon: Icons.logout_rounded,
                    label: 'Cerrar sesion',
                    onTap: onLogout,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerSectionTitle extends StatelessWidget {
  const _DrawerSectionTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppTheme.blue),
        const SizedBox(width: 7),
        Text(
          title,
          style: const TextStyle(
            color: AppTheme.blue,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

class _DrawerSwitchTile extends StatelessWidget {
  const _DrawerSwitchTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
      activeThumbColor: AppTheme.blue,
      inactiveTrackColor: const Color(0x66A8B6CD),
      secondary: Icon(icon, color: AppTheme.blue),
      title: Text(
        label,
        style: const TextStyle(
          color: AppTheme.blue,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _DrawerActionButton extends StatelessWidget {
  const _DrawerActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [AppTheme.blue, AppTheme.blueMid],
            ),
            borderRadius: BorderRadius.circular(12),
            boxShadow: const [
              BoxShadow(
                color: Color(0x331B305F),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScannerBody extends StatelessWidget {
  const _ScannerBody({
    required this.controller,
    required this.lineAnimation,
    required this.onScanFromCamera,
    required this.onScanFromGallery,
    required this.onShowRecentCodes,
  });

  final ScannerController controller;
  final Animation<double> lineAnimation;
  final Future<void> Function() onScanFromCamera;
  final Future<void> Function() onScanFromGallery;
  final Future<void> Function() onShowRecentCodes;

  static const double _actionsBottomInset = 14.0;
  static const double _actionsOuterPadding = 16.0;
  static const double _actionsInnerPadding = 10.0;
  static const double _actionsVerticalGap = 12.0;
  static const double _actionButtonHeight = 56.0;
  static const double _actionsEstimatedHeight =
      _actionsInnerPadding * 2 + _actionButtonHeight;

  double _hintBottomInset(BuildContext context) {
    final bottom =
        _actionsBottomInset +
        _actionsOuterPadding +
        _actionsEstimatedHeight +
        _actionsVerticalGap;
    final maxInset = MediaQuery.of(context).size.height * 0.42;
    return bottom.clamp(96.0, maxInset);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.cameraListenable,
        controller.scanListenable,
      ]),
      builder: (context, _) {
        return Stack(
          fit: StackFit.expand,
          children: [
            _CameraPreviewCard(
              controller: controller,
              lineAnimation: lineAnimation,
              onScan: onScanFromCamera,
              fullScreen: true,
            ),
            if (!controller.cameraReady && !controller.initializingCamera)
              _SwipeHintOverlay(
                bottomInset: _hintBottomInset(context),
              ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                decoration: BoxDecoration(
                  color: const Color(0xD9FFF1CC),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: const Color(0x661B305F), width: 1.1),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x2A1B305F),
                      blurRadius: 12,
                      offset: Offset(0, 5),
                    ),
                  ],
                ),
                child: _ScanActionsBar(
                  controller: controller,
                  onScanFromCamera: onScanFromCamera,
                  onScanFromGallery: onScanFromGallery,
                  onShowRecentCodes: onShowRecentCodes,
                  embedded: true,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CameraPreviewCard extends StatelessWidget {
  const _CameraPreviewCard({
    required this.controller,
    required this.lineAnimation,
    required this.onScan,
    this.fullScreen = false,
  });

  final ScannerController controller;
  final Animation<double> lineAnimation;
  final Future<void> Function() onScan;
  final bool fullScreen;

  Future<void> _handlePreviewTap() async {
    if (controller.isProcessing) return;
    if (!controller.cameraReady) return;
    await onScan();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.cameraListenable,
        controller.scanListenable,
      ]),
      builder: (context, _) {
        final content = GestureDetector(
          onTap: _handlePreviewTap,
          onVerticalDragEnd: (details) async {
            if (controller.cameraReady || controller.initializingCamera) return;
            final velocity = details.primaryVelocity ?? 0;
            if (velocity < -800) {
              await controller.initCamera();
            }
          },
          behavior: HitTestBehavior.opaque,
          child: Container(
            decoration: fullScreen
                ? (controller.cameraReady
                      ? const BoxDecoration(color: Color.fromRGBO(255, 254, 254, 0.84))
                      : const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              AppTheme.yellowLight,
                              AppTheme.yellowField,
                              AppTheme.orangeWarm,
                            ],
                          ),
                        ))
                : BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppTheme.yellow,
                      width: 2,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x331B305F),
                        blurRadius: 16,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
            child: ClipRRect(
              borderRadius: fullScreen
                  ? BorderRadius.zero
                  : BorderRadius.circular(4),
              child: RepaintBoundary(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildCameraLayer(controller),
                    if (controller.cameraReady)
                      _ScannerOverlay(
                        progress: lineAnimation,
                        showAnimation:
                            controller.cameraReady &&
                            !controller.initializingCamera,
                        widthFactor: ScannerController.scanAreaWidthFactor,
                        heightFactor: ScannerController.scanAreaHeightFactor,
                      )
                    ,
                    _LogoOverlay(cameraReady: controller.cameraReady),
                  ],
                ),
              ),
            ),
          ),
        );

        if (fullScreen) return content;
        final size = MediaQuery.of(context).size;
        final rawAspect =
            controller.cameraController?.value.aspectRatio ?? (16 / 9);
        final previewAspect = rawAspect > 1 ? (1 / rawAspect) : rawAspect;
        final previewHeight = ((size.width - 32) / previewAspect).clamp(
          220.0,
          size.height * 0.7,
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: SizedBox(
            height: previewHeight,
            width: double.infinity,
            child: content,
          ),
        );
      },
    );
  }

  Widget _buildCameraLayer(ScannerController controller) {
    if (controller.initializingCamera) {
      return const Center(child: CircularProgressIndicator());
    }
    if (controller.cameraReady) {
      final cameraController = controller.cameraController!;
      return LayoutBuilder(
        builder: (context, constraints) {
          return Center(
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: CameraPreview(cameraController),
            ),
          );
        },
      );
    }
    return const SizedBox.expand();
  }
}

class _ScanActionsBar extends StatelessWidget {
  const _ScanActionsBar({
    required this.controller,
    required this.onScanFromCamera,
    required this.onScanFromGallery,
    required this.onShowRecentCodes,
    this.embedded = false,
  });

  final ScannerController controller;
  final Future<void> Function() onScanFromCamera;
  final Future<void> Function() onScanFromGallery;
  final Future<void> Function() onShowRecentCodes;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.cameraListenable,
        controller.scanListenable,
      ]),
      builder: (context, _) {
        final canScan =
            controller.cameraReady && !controller.isProcessing;
        final actionsRow = Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _ScanActionButton(
              icon: Icons.photo_library_outlined,
              tooltip: 'Galeria',
              compact: true,
              onPressed: controller.isProcessing ? null : onScanFromGallery,
            ),
            _ScanActionButton.primary(
              icon: controller.isProcessing
                  ? Icons.autorenew_rounded
                  : Icons.camera_alt_rounded,
              tooltip: controller.isProcessing
                  ? 'Escaneando'
                  : (controller.cameraReady
                        ? 'Escanear ahora'
                        : 'Activa la camara'),
              onPressed: canScan ? onScanFromCamera : null,
            ),
            _ScanActionButton.confirm(
              icon: Icons.list_alt_rounded,
              tooltip: 'Ultimos codigos',
              compact: true,
              onPressed: onShowRecentCodes,
            ),
          ],
        );

        if (embedded) return actionsRow;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: actionsRow,
        );
      },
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

class _ScannerOverlay extends StatelessWidget {
  const _ScannerOverlay({
    required this.progress,
    required this.showAnimation,
    required this.widthFactor,
    required this.heightFactor,
  });

  final Animation<double> progress;
  final bool showAnimation;
  final double widthFactor;
  final double heightFactor;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final areaWidth = constraints.maxWidth * widthFactor;
        final areaHeight = constraints.maxHeight * heightFactor;
        final areaLeft = (constraints.maxWidth - areaWidth) / 2;
        final areaTop = (constraints.maxHeight - areaHeight) / 2;
        const cornerSize = 78.0;

        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _OutsideRoiMaskPainter(
                    roiRect: Rect.fromLTWH(
                      areaLeft,
                      areaTop,
                      areaWidth,
                      areaHeight,
                    ),
                    overlayOpacity: showAnimation ? 0.68 : 0.90,
                  ),
                ),
              ),
            ),
            Positioned(
              left: areaLeft,
              top: areaTop,
              width: areaWidth,
              height: areaHeight,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: const Color(0xCCFDECC0),
                      width: 1.7,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    color: const Color(0x0E1B305F),
                  ),
                ),
              ),
            ),
            _CornerMarker(
              left: areaLeft,
              top: areaTop,
              isLeft: true,
              isTop: true,
              size: cornerSize,
            ),
            _CornerMarker(
              left: areaLeft + areaWidth - cornerSize,
              top: areaTop,
              isLeft: false,
              isTop: true,
              size: cornerSize,
            ),
            _CornerMarker(
              left: areaLeft,
              top: areaTop + areaHeight - cornerSize,
              isLeft: true,
              isTop: false,
              size: cornerSize,
            ),
            _CornerMarker(
              left: areaLeft + areaWidth - cornerSize,
              top: areaTop + areaHeight - cornerSize,
              isLeft: false,
              isTop: false,
              size: cornerSize,
            ),
            if (showAnimation)
              AnimatedBuilder(
                animation: progress,
                builder: (context, _) {
                  final scanY = areaTop + (areaHeight - 2) * progress.value;
                  return Positioned(
                    left: areaLeft + 10,
                    top: scanY,
                    width: areaWidth - 20,
                    height: 2,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0x00F5BD28),
                            AppTheme.orangeWarm,
                            Color(0x00F5BD28),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class _LogoOverlay extends StatelessWidget {
  const _LogoOverlay({required this.cameraReady});

  final bool cameraReady;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          const topPadding = 72.0;
          const logoHeight = 140.0;
          final idleTop = (constraints.maxHeight - logoHeight) * 0.42;
          final activeTop = topPadding;
          final targetTop = cameraReady ? activeTop : idleTop;
          final maxTop = constraints.maxHeight - logoHeight;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                top: targetTop.clamp(
                  0.0,
                  maxTop,
                ),
                child: Center(
                  child: Image.asset(
                    'assets/images/logo.png',
                    height: logoHeight,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SwipeHintOverlay extends StatelessWidget {
  const _SwipeHintOverlay({required this.bottomInset});

  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _SwipeArrowHint(),
              const SizedBox(height: 8),
              const _SwipeHintBubble(),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwipeHintBubble extends StatefulWidget {
  const _SwipeHintBubble();

  @override
  State<_SwipeHintBubble> createState() => _SwipeHintBubbleState();
}

class _SwipeHintBubbleState extends State<_SwipeHintBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _offset = Tween<double>(begin: 8, end: 0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Transform.translate(
          offset: Offset(0, -_offset.value),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xCCFFF1CF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x661B305F)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x331B305F),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.swipe_up_rounded, color: AppTheme.blue, size: 18),
                SizedBox(width: 6),
                Text(
                  'Desliza hacia arriba para activar la camara',
                  style: TextStyle(
                    color: AppTheme.blue,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SwipeArrowHint extends StatefulWidget {
  const _SwipeArrowHint();

  @override
  State<_SwipeArrowHint> createState() => _SwipeArrowHintState();
}

class _SwipeArrowHintState extends State<_SwipeArrowHint>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _offset;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _offset = Tween<double>(begin: 10, end: -2).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );
    _opacity = Tween<double>(begin: 0.35, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Opacity(
          opacity: _opacity.value,
          child: Transform.translate(
            offset: Offset(0, -_offset.value),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.expand_less_rounded,
                  color: AppTheme.blue,
                  size: 42,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CornerMarker extends StatelessWidget {
  const _CornerMarker({
    required this.left,
    required this.top,
    required this.isLeft,
    required this.isTop,
    required this.size,
  });

  final double left;
  final double top;
  final bool isLeft;
  final bool isTop;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: SizedBox(
          width: size,
          height: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                left: isLeft
                    ? const BorderSide(color: AppTheme.yellow, width: 4)
                    : BorderSide.none,
                right: !isLeft
                    ? const BorderSide(color: AppTheme.yellow, width: 4)
                    : BorderSide.none,
                top: isTop
                    ? const BorderSide(color: AppTheme.yellow, width: 4)
                    : BorderSide.none,
                bottom: !isTop
                    ? const BorderSide(color: AppTheme.yellow, width: 4)
                    : BorderSide.none,
              ),
              borderRadius: BorderRadius.only(
                topLeft: isLeft && isTop
                    ? const Radius.circular(24)
                    : Radius.zero,
                topRight: !isLeft && isTop
                    ? const Radius.circular(24)
                    : Radius.zero,
                bottomLeft: isLeft && !isTop
                    ? const Radius.circular(24)
                    : Radius.zero,
                bottomRight: !isLeft && !isTop
                    ? const Radius.circular(24)
                    : Radius.zero,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanActionButton extends StatelessWidget {
  const _ScanActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.compact = false,
  }) : _primary = false,
       _confirm = false;

  const _ScanActionButton.primary({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  }) : compact = false,
       _primary = true,
       _confirm = false;

  const _ScanActionButton.confirm({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.compact = false,
  }) : _primary = false,
       _confirm = true;

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool compact;
  final bool _primary;
  final bool _confirm;

  @override
  Widget build(BuildContext context) {
    final isEnabled = onPressed != null;
    final isConfirmActive = _confirm && isEnabled;
    final foregroundColor = isConfirmActive
        ? Colors.white
        : AppTheme.blueDark;
    final backgroundColor = isConfirmActive
        ? AppTheme.confirmBlue
        : _primary
        ? const Color(0xFFFFCD45)
        : const Color(0xFFFFF5DA);
    final borderColor = _confirm
        ? (isEnabled ? AppTheme.confirmBlueDark : const Color(0x6688AEDD))
        : const Color(0xB3142A54);
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: foregroundColor,
      disabledForegroundColor: _confirm
          ? const Color(0x99708AB5)
          : const Color(0x99627BA8),
      side: BorderSide(color: borderColor, width: _primary ? 2.1 : 1.5),
      backgroundColor: backgroundColor,
      disabledBackgroundColor: _confirm
          ? const Color(0x99D6E3F7)
          : const Color(0x99EFE5CB),
      shape: const CircleBorder(),
      padding: EdgeInsets.all(_primary ? 22 : (compact ? 16 : 19)),
    );

    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: isEnabled
              ? [
                  BoxShadow(
                    color: _primary
                        ? const Color(0x3D1B305F)
                        : const Color(0x281B305F),
                    blurRadius: _primary ? 10 : 7,
                    offset: const Offset(0, 4),
                  ),
                ]
              : const [],
        ),
        child: OutlinedButton(
          onPressed: onPressed,
          style: buttonStyle,
          child: Icon(icon, size: _primary ? 32 : (compact ? 24 : 27)),
        ),
      ),
    );
  }
}

class _OutsideRoiMaskPainter extends CustomPainter {
  const _OutsideRoiMaskPainter({
    required this.roiRect,
    required this.overlayOpacity,
  });

  final Rect roiRect;
  final double overlayOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final overlayPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppTheme.yellowLight.withValues(alpha: overlayOpacity),
          AppTheme.orangeWarm.withValues(alpha: overlayOpacity),
        ],
      ).createShader(Offset.zero & size);
    final clearPaint = Paint()..blendMode = BlendMode.clear;
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(Offset.zero & size, overlayPaint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(roiRect, const Radius.circular(10)),
      clearPaint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OutsideRoiMaskPainter oldDelegate) {
    return oldDelegate.roiRect != roiRect ||
        oldDelegate.overlayOpacity != overlayOpacity;
  }
}
