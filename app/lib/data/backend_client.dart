import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class BackendException implements Exception {
  BackendException(this.message);
  final String message;
  @override
  String toString() => message;
}

class PlaylistEntry {
  const PlaylistEntry({required this.url, this.title, this.duration});
  final String url;
  final String? title;
  final num? duration; // segundos
}

class PlaylistInfo {
  const PlaylistInfo({
    required this.isPlaylist,
    this.title = '',
    this.entries = const [],
    this.unavailable = 0,
    this.truncated = false,
    this.maxItems = 0,
  });

  final bool isPlaylist;
  final String title;
  final List<PlaylistEntry> entries;
  final int unavailable;
  final bool truncated;
  final int maxItems;

  factory PlaylistInfo.fromJson(Map<String, dynamic> j) => PlaylistInfo(
        isPlaylist: j['is_playlist'] == true,
        title: (j['title'] as String?) ?? 'Playlist',
        entries: [
          for (final e in (j['entries'] as List? ?? const []))
            PlaylistEntry(
              url: e['url'] as String,
              title: e['title'] as String?,
              duration: e['duration'] as num?,
            ),
        ],
        unavailable: (j['unavailable'] as num?)?.toInt() ?? 0,
        truncated: j['truncated'] == true,
        maxItems: (j['max_items'] as num?)?.toInt() ?? 0,
      );
}

/// Cliente de la API de extraccion (backend/app/main.py).
class BackendClient {
  BackendClient(String baseUrl, this.apiKey) : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), '');

  final String baseUrl;
  final String apiKey;

  Uri _u(String path) => Uri.parse('$baseUrl$path');
  Map<String, String> get _headers => {'X-API-Key': apiKey, 'Content-Type': 'application/json'};

  // El primer llamado puede tardar ~20-40 s si el contenedor estaba apagado (scale-to-zero).
  static const _coldStartTimeout = Duration(seconds: 90);

  Future<String> ping() async {
    final r = await http.get(_u('/api/ping'), headers: _headers).timeout(_coldStartTimeout);
    final data = _decode(r);
    return data['yt_dlp'] as String? ?? '?';
  }

  Future<Map<String, dynamic>> createJob(String url) async {
    final r = await http
        .post(_u('/api/jobs'), headers: _headers, body: jsonEncode({'url': url}))
        .timeout(_coldStartTimeout);
    return _decode(r);
  }

  /// Lee el indice de una playlist (sin descargar). Para playlists grandes puede tardar.
  Future<PlaylistInfo> expandPlaylist(String url) async {
    final r = await http
        .post(_u('/api/playlists/expand'), headers: _headers, body: jsonEncode({'url': url}))
        .timeout(const Duration(seconds: 180));
    return PlaylistInfo.fromJson(_decode(r));
  }

  Future<Map<String, dynamic>> job(String id) async {
    final r = await http.get(_u('/api/jobs/$id'), headers: _headers).timeout(const Duration(seconds: 30));
    return _decode(r);
  }

  /// Descarga en streaming (no carga el archivo completo en memoria).
  /// Devuelve false si el recurso no existe (p. ej. sin caratula).
  Future<bool> download(String id, String kind, File dest) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', _u('/api/jobs/$id/$kind'))..headers.addAll(_headers);
      final resp = await client.send(req).timeout(const Duration(seconds: 60));
      if (resp.statusCode == 404) return false;
      if (resp.statusCode != 200) {
        throw BackendException('Error ${resp.statusCode} al descargar $kind');
      }
      final sink = dest.openWrite();
      try {
        await resp.stream.pipe(sink);
      } catch (e) {
        await sink.close();
        if (await dest.exists()) await dest.delete();
        rethrow;
      }
      return true;
    } finally {
      client.close();
    }
  }

  Future<void> deleteJob(String id) async {
    try {
      await http.delete(_u('/api/jobs/$id'), headers: _headers).timeout(const Duration(seconds: 15));
    } catch (_) {
      // No es critico: el servidor limpia solo despues de 1 hora.
    }
  }

  Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {}
    if (r.statusCode >= 200 && r.statusCode < 300 && body != null) return body;
    final detail = body?['detail'];
    if (r.statusCode == 401) throw BackendException('API key inválida');
    throw BackendException(detail is String ? detail : 'Error del servidor (${r.statusCode})');
  }
}
