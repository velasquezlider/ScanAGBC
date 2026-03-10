import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SessionSecurityService {
  SessionSecurityService({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
          );

  static const _sessionEmailKey = 'session_email';
  static const _biometricEnabledKey = 'biometric_enabled';
  static const _rememberPromptShownKey = 'remember_prompt_shown';

  final FlutterSecureStorage _storage;

  Future<String?> readSessionEmail() {
    return _storage.read(key: _sessionEmailKey);
  }

  Future<void> saveSessionEmail(String email) {
    return _storage.write(key: _sessionEmailKey, value: email.trim());
  }

  Future<void> clearSession() async {
    await _storage.delete(key: _sessionEmailKey);
    await _storage.write(key: _biometricEnabledKey, value: 'false');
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

  Future<bool> isRememberPromptShown() async {
    final value = await _storage.read(key: _rememberPromptShownKey);
    return value == 'true';
  }

  Future<void> setRememberPromptShown(bool shown) {
    return _storage.write(
      key: _rememberPromptShownKey,
      value: shown ? 'true' : 'false',
    );
  }
}
