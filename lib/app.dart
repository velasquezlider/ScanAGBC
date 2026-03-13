import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'config/postgres_config.dart';
import 'repositories/postgres_scan_repository.dart';
import 'repositories/scan_repository.dart';
import 'services/app_services.dart';
import 'theme/app_theme.dart';
import 'views/login/login_page.dart';

class ScanAgbcApp extends StatelessWidget {
  const ScanAgbcApp({super.key});

  static const String _appEnv = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'prod',
  );
  static const bool _showFrameOverlay = bool.fromEnvironment(
    'SHOW_FRAME_OVERLAY',
    defaultValue: false,
  );

  static final PostgresConfig _postgresConfig = PostgresConfig.fromEnvironment();
  static final ScanRepository _scanRepository = PostgresScanRepository(
    _postgresConfig,
  );
  static final bool _isDevMode = kDebugMode || _appEnv.toLowerCase() == 'dev';
  static final AppServices _services = AppServices();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      showPerformanceOverlay: _showFrameOverlay,
      title: 'ScanAGBC',
      theme: AppTheme.buildTheme(),
      home: LoginPage(
        scanRepository: _scanRepository,
        services: _services,
        isDevMode: _isDevMode,
        connectedDatabaseName: _postgresConfig.database,
        connectedDatabaseHost: _postgresConfig.host,
      ),
    );
  }
}
