import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'config/postgres_config.dart';
import 'repositories/postgres_scan_repository.dart';
import 'repositories/scan_repository.dart';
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

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      showPerformanceOverlay: _showFrameOverlay,
      title: 'ScanAGBC',
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: const Color(0xFFFFE07A),
      ),
      home: LoginPage(
        scanRepository: _scanRepository,
        isDevMode: _isDevMode,
        connectedDatabaseName: _postgresConfig.database,
        connectedDatabaseHost: _postgresConfig.host,
      ),
    );
  }
}
