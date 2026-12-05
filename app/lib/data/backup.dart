import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'library.dart';
import 'settings.dart';

/// Exporta / restaura la biblioteca completa en un .zip que el usuario guarda donde quiera
/// (Google Drive, carpeta del telefono, tarjeta SD), sin depender del computador.
///
/// Formato del zip:
///   library.json  -> {format, version, created_at, settings, tracks, playlists}
///   `music/{id}.m4a`
///   `art/{id}.jpg`
/// La escritura/lectura del zip la hace Kotlin (BackupChannel.kt) por streaming.
class BackupService extends ChangeNotifier {
  BackupService(this._library, this._settings) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        final m = call.arguments as Map;
        bytesDone = (m['done'] as num).toInt();
        bytesTotal = (m['total'] as num).toInt();
        notifyListeners();
      }
    });
  }

  static const _channel = MethodChannel('mimusica/backup');
  static const format = 'mimusica-backup';
  static const version = 1;

  final LibraryService _library;
  final Settings _settings;

  String? busyLabel; // null = sin operacion en curso
  int bytesDone = 0;
  int bytesTotal = 0;

  bool get busy => busyLabel != null;
  double? get progress => bytesTotal > 0 ? (bytesDone / bytesTotal).clamp(0.0, 1.0) : null;

  void _start(String label) {
    busyLabel = label;
    bytesDone = 0;
    bytesTotal = 0;
    notifyListeners();
  }

  void _end() {
    busyLabel = null;
    notifyListeners();
  }

  /// Devuelve true si se guardo, false si el usuario cancelo.
  Future<bool> export() async {
    _start('Creando respaldo…');
    final tmp = await getTemporaryDirectory();
    final json = File(p.join(tmp.path, 'library.json'));
    try {
      await json.writeAsString(jsonEncode({
        'format': format,
        'version': version,
        'created_at': DateTime.now().toIso8601String(),
        'settings': {'backend_url': _settings.backendUrl, 'api_key': _settings.apiKey},
        ...await _library.exportLibraryJson(),
      }));
      final d = DateTime.now();
      final stamp = '${d.year}-${_pad2(d.month)}-${_pad2(d.day)}_${_pad2(d.hour)}${_pad2(d.minute)}';
      final uri = await _channel.invokeMethod<String>('export', {
        'fileName': 'MiMusica-respaldo-$stamp.zip',
        'jsonPath': json.path,
        'musicDir': _library.musicDir.path,
        'artDir': _library.artDir.path,
      });
      return uri != null;
    } finally {
      if (await json.exists()) await json.delete();
      _end();
    }
  }

  /// Devuelve el resumen, o null si el usuario cancelo.
  Future<RestoreSummary?> restore() async {
    _start('Leyendo respaldo…');
    final docs = await getApplicationDocumentsDirectory();
    // En la misma particion que la biblioteca: mover archivos es instantaneo.
    final staging = Directory(p.join(docs.path, 'restore_tmp'));
    try {
      final path = await _channel.invokeMethod<String>('import', {'stagingDir': staging.path});
      if (path == null) return null;

      busyLabel = 'Restaurando biblioteca…';
      notifyListeners();
      final data = jsonDecode(await File(p.join(path, 'library.json')).readAsString()) as Map<String, dynamic>;
      if (data['format'] != format) throw const FormatException('El archivo no es un respaldo de MiMusica');
      if ((data['version'] as num? ?? 0) > version) {
        throw const FormatException('El respaldo es de una versión más nueva de la app: actualízala primero');
      }

      final summary = await _library.mergeBackup(Directory(path), data);
      final s = data['settings'] as Map?;
      if (!_settings.isConfigured && s != null && (s['backend_url'] as String? ?? '').isNotEmpty) {
        await _settings.save(backendUrl: s['backend_url'] as String, apiKey: s['api_key'] as String? ?? '');
      }
      return summary;
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
      _end();
    }
  }

  static String _pad2(int n) => n.toString().padLeft(2, '0');
}

String formatBytes(int bytes) {
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(2)} GB';
  return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
}
