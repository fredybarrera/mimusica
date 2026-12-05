import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Configuracion del backend. Se puede precargar al compilar:
///   flutter build apk --dart-define=BACKEND_URL=https://...azurecontainerapps.io
class Settings extends ChangeNotifier {
  Settings._(this._prefs);
  final SharedPreferences _prefs;

  static const _kUrl = 'backend_url';
  static const _kKey = 'api_key';
  static const _defaultUrl = String.fromEnvironment('BACKEND_URL');

  static Future<Settings> load() async => Settings._(await SharedPreferences.getInstance());

  String get backendUrl => _prefs.getString(_kUrl) ?? _defaultUrl;
  String get apiKey => _prefs.getString(_kKey) ?? '';
  bool get isConfigured => backendUrl.isNotEmpty && apiKey.isNotEmpty;

  Future<void> save({required String backendUrl, required String apiKey}) async {
    await _prefs.setString(_kUrl, backendUrl.trim().replaceAll(RegExp(r'/+$'), ''));
    await _prefs.setString(_kKey, apiKey.trim());
    notifyListeners();
  }
}
