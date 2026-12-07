import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ExtractionMode {
  /// En el telefono; si falla y hay servidor configurado, en el servidor.
  auto,

  /// Solo en el telefono (NewPipe Extractor).
  device,

  /// Solo en el servidor del PC (yt-dlp).
  server,
}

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

  static const _kMode = 'extraction_mode';

  /// Donde se extrae el audio de un link (por defecto: telefono y, si falla, el servidor).
  ExtractionMode get extractionMode =>
      ExtractionMode.values.asNameMap()[_prefs.getString(_kMode)] ?? ExtractionMode.auto;

  Future<void> setExtractionMode(ExtractionMode mode) async {
    await _prefs.setString(_kMode, mode.name);
    notifyListeners();
  }

  static const _kNormalize = 'normalize_volume';

  /// Emparejar el volumen entre canciones (activado por defecto).
  bool get normalizeVolume => _prefs.getBool(_kNormalize) ?? true;

  Future<void> setNormalizeVolume(bool v) async {
    await _prefs.setBool(_kNormalize, v);
    notifyListeners();
  }

  Future<void> save({required String backendUrl, required String apiKey}) async {
    await _prefs.setString(_kUrl, backendUrl.trim().replaceAll(RegExp(r'/+$'), ''));
    await _prefs.setString(_kKey, apiKey.trim());
    notifyListeners();
  }
}
