import 'package:flutter/material.dart';

import '../../../../theme/app_theme.dart';

class ProfileDrawer extends StatelessWidget {
  const ProfileDrawer({
    super.key,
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
                          value: rememberSession &&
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
