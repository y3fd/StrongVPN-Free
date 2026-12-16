import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Secure storage service backed by Android Keystore / iOS Keychain.
/// Handles secure storage of user credentials and VPN configurations,
/// with automatic migration from legacy plaintext SharedPreferences.
class SecureStorageService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );

  static const String _keySavedPassword = 'saved_password';
  static const String _keyLastVpnConfig = 'last_vpn_config_json';
  static const String _keyDeviceId = 'strong_device_id';

  static bool _migrated = false;

  /// Migrates plaintext secrets from SharedPreferences to encrypted secure storage once.
  static Future<void> initAndMigrate() async {
    if (_migrated) return;
    try {
      final prefs = await SharedPreferences.getInstance();

      // Migrate saved_password
      if (prefs.containsKey(_keySavedPassword)) {
        final legacyPassword = prefs.getString(_keySavedPassword);
        if (legacyPassword != null && legacyPassword.isNotEmpty) {
          final existing = await _storage.read(key: _keySavedPassword);
          if (existing == null || existing.isEmpty) {
            await _storage.write(key: _keySavedPassword, value: legacyPassword);
          }
        }
        await prefs.remove(_keySavedPassword);
      }

      // Migrate last_vpn_config_json
      if (prefs.containsKey(_keyLastVpnConfig)) {
        final legacyConfig = prefs.getString(_keyLastVpnConfig);
        if (legacyConfig != null && legacyConfig.isNotEmpty) {
          final existing = await _storage.read(key: _keyLastVpnConfig);
          if (existing == null || existing.isEmpty) {
            await _storage.write(key: _keyLastVpnConfig, value: legacyConfig);
          }
        }
        await prefs.remove(_keyLastVpnConfig);
      }
    } catch (_) {
      // Do not let migration failures crash startup
    } finally {
      _migrated = true;
    }
  }

  // --- Password Management ---

  static Future<String?> getSavedPassword() async {
    await initAndMigrate();
    try {
      return await _storage.read(key: _keySavedPassword);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setSavedPassword(String password) async {
    await initAndMigrate();
    await _storage.write(key: _keySavedPassword, value: password);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keySavedPassword)) {
      await prefs.remove(_keySavedPassword);
    }
  }

  static Future<void> deleteSavedPassword() async {
    await initAndMigrate();
    await _storage.delete(key: _keySavedPassword);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keySavedPassword)) {
      await prefs.remove(_keySavedPassword);
    }
  }

  // --- VPN Config Management ---

  static Future<String?> getLastVpnConfig() async {
    await initAndMigrate();
    try {
      return await _storage.read(key: _keyLastVpnConfig);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setLastVpnConfig(String configJson) async {
    await initAndMigrate();
    await _storage.write(key: _keyLastVpnConfig, value: configJson);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyLastVpnConfig)) {
      await prefs.remove(_keyLastVpnConfig);
    }
  }

  static Future<void> deleteLastVpnConfig() async {
    await initAndMigrate();
    await _storage.delete(key: _keyLastVpnConfig);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyLastVpnConfig)) {
      await prefs.remove(_keyLastVpnConfig);
    }
  }

  /// Clears user credentials on logout or remote kickout
  static Future<void> clearAll() async {
    await deleteSavedPassword();
    await deleteLastVpnConfig();
  }

  // --- Device ID Management ---

  static Future<String?> getDeviceId() async {
    await initAndMigrate();
    try {
      return await _storage.read(key: _keyDeviceId);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setDeviceId(String id) async {
    await initAndMigrate();
    try {
      await _storage.write(key: _keyDeviceId, value: id);
    } catch (_) {}
  }
}
