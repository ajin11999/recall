import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persisted lightweight app preferences (theme mode, preferred manual language, view mode).
class AppPreferences {
  AppPreferences._();

  static const _storage = FlutterSecureStorage();
  static const _kThemeMode = 'pref_theme_mode';
  static const _kManualLang = 'pref_manual_language';
  static const _kGridView = 'pref_inventory_grid';
  static const _kLastServerUrl = 'pref_last_server_url';

  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);
  static final ValueNotifier<String> manualTargetLanguage = ValueNotifier('en');
  static final ValueNotifier<bool> inventoryGridView = ValueNotifier(false);
  static String lastServerUrl = 'https://recall.bidipeppercrap.workers.dev';

  static Future<void> load() async {
    try {
      final modeStr = await _storage.read(key: _kThemeMode);
      themeMode.value = switch (modeStr) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      final lang = await _storage.read(key: _kManualLang);
      if (lang != null && lang.isNotEmpty) {
        manualTargetLanguage.value = lang;
      }
      final grid = await _storage.read(key: _kGridView);
      if (grid != null) {
        inventoryGridView.value = grid == 'true';
      }
      final savedUrl = await _storage.read(key: _kLastServerUrl);
      if (savedUrl != null && savedUrl.isNotEmpty) {
        lastServerUrl = savedUrl;
      }
    } catch (_) {
      // Safe fallback to defaults (e.g. in tests or restricted storage environments)
    }
  }

  static Future<void> setThemeMode(ThemeMode mode) async {
    themeMode.value = mode;
    try {
      final val = switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
      await _storage.write(key: _kThemeMode, value: val);
    } catch (_) {}
  }

  static Future<void> setManualTargetLanguage(String code) async {
    manualTargetLanguage.value = code;
    try {
      await _storage.write(key: _kManualLang, value: code);
    } catch (_) {}
  }

  static Future<void> setInventoryGridView(bool grid) async {
    inventoryGridView.value = grid;
    try {
      await _storage.write(key: _kGridView, value: grid ? 'true' : 'false');
    } catch (_) {}
  }

  static Future<void> setLastServerUrl(String url) async {
    if (url.trim().isEmpty) return;
    lastServerUrl = url.trim();
    try {
      await _storage.write(key: _kLastServerUrl, value: lastServerUrl);
    } catch (_) {}
  }
}
