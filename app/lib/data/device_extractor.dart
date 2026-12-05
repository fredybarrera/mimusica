import 'package:flutter/services.dart';

import 'backend_client.dart';

/// Resultado de extraer y descargar una cancion en el telefono.
class DeviceExtraction {
  DeviceExtraction({
    required this.title,
    required this.artist,
    required this.durationSeconds,
    required this.ext,
    required this.artPath,
  });
  final String title;
  final String? artist;
  final num? durationSeconds;
  final String ext;
  final String? artPath;
}

class DeviceExtractorException implements Exception {
  DeviceExtractorException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Extraccion de audio en el telefono (NewPipe Extractor, ver ExtractorChannel.kt).
class DeviceExtractor {
  DeviceExtractor() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        final a = call.arguments as Map;
        final cb = _progress[a['taskId'] as String];
        final total = (a['total'] as num).toInt();
        if (cb != null && total > 0) cb((a['done'] as num).toInt() / total);
      }
    });
  }

  static const _channel = MethodChannel('mimusica/extractor');
  final _progress = <String, void Function(double)>{};
  var _seq = 0;

  /// Descarga el audio de [url] a `audioBase.ext` y la caratula a [artPath].
  Future<DeviceExtraction> extract(
    String url, {
    required String audioBase,
    required String artPath,
    required int maxSeconds,
    void Function(double fraction)? onProgress,
  }) async {
    final taskId = 't${_seq++}';
    if (onProgress != null) _progress[taskId] = onProgress;
    try {
      final r = await _channel.invokeMapMethod<String, Object?>('extract', {
        'url': url,
        'audioBase': audioBase,
        'artPath': artPath,
        'taskId': taskId,
        'maxSeconds': maxSeconds,
      });
      return DeviceExtraction(
        title: (r!['title'] as String?) ?? 'Sin título',
        artist: r['artist'] as String?,
        durationSeconds: r['duration'] as num?,
        ext: (r['ext'] as String?) ?? 'm4a',
        artPath: r['art'] as String?,
      );
    } on PlatformException catch (e) {
      throw DeviceExtractorException(e.message ?? e.code);
    } finally {
      _progress.remove(taskId);
    }
  }

  Future<PlaylistInfo> playlist(String url, {int maxItems = 200}) async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('playlist', {'url': url, 'maxItems': maxItems});
      return PlaylistInfo.fromJson(r!);
    } on PlatformException catch (e) {
      throw DeviceExtractorException(e.message ?? e.code);
    }
  }
}
