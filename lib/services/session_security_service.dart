import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SessionSecurityService {
  SessionSecurityService({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  static const _sessionEmailKey = 'session_email';
  static const _rememberSessionKey = 'remember_session';
  static const _biometricEnabledKey = 'biometric_enabled';
  static const _lastAuthAtKey = 'last_auth_at';

  final FlutterSecureStorage _storage;

  Future<String?> readSessionEmail() {
    return _storage.read(key: _sessionEmailKey);
  }

  Future<void> saveSessionEmail(String email) {
    return _storage.write(key: _sessionEmailKey, value: email.trim());
  }

  Future<void> clearSession() async {
    await _storage.delete(key: _sessionEmailKey);
    await _storage.write(key: _rememberSessionKey, value: 'false');
    await _storage.write(key: _biometricEnabledKey, value: 'false');
    await _storage.delete(key: _lastAuthAtKey);
  }

  Future<bool> isRememberSessionEnabled() async {
    final value = await _storage.read(key: _rememberSessionKey);
    return value == 'true';
  }

  Future<void> setRememberSessionEnabled(bool enabled) {
    return _storage.write(
      key: _rememberSessionKey,
      value: enabled ? 'true' : 'false',
    );
  }

  Future<bool> isBiometricEnabled() async {
    final value = await _storage.read(key: _biometricEnabledKey);
    return value == 'true';
  }

  Future<void> setBiometricEnabled(bool enabled) {
    return _storage.write(
      key: _biometricEnabledKey,
      value: enabled ? 'true' : 'false',
    );
  }

  Future<DateTime?> readLastAuthAt() async {
    final value = await _storage.read(key: _lastAuthAtKey);
    if (value == null || value.trim().isEmpty) return null;
    return DateTime.tryParse(value);
  }

  Future<void> saveLastAuthAt(DateTime time) {
    return _storage.write(
      key: _lastAuthAtKey,
      value: time.toUtc().toIso8601String(),
    );
  }

}
