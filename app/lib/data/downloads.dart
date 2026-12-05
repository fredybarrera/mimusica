import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models.dart';
import 'backend_client.dart';
import 'library.dart';
import 'settings.dart';
import 'title_cleaner.dart';

enum DownloadState { sending, processing, downloading, done, existing, error }

class DownloadTask {
  DownloadTask(this.url, {this.title});
  final String url;
  DownloadState state = DownloadState.sending;
  String? title;
  String? error;

  String get label => switch (state) {
        DownloadState.sending => 'Enviando al servidor…',
        DownloadState.processing => 'Extrayendo audio…',
        DownloadState.downloading => 'Descargando al teléfono…',
        DownloadState.done => 'Guardada en la biblioteca',
        DownloadState.existing => 'Ya estaba en tu biblioteca',
        DownloadState.error => error ?? 'Error',
      };

  bool get finished =>
      state == DownloadState.done || state == DownloadState.existing || state == DownloadState.error;
}

/// Progreso de la descarga de una playlist completa.
class PlaylistBatch {
  PlaylistBatch(this.name, this.total);
  final String name;
  final int total;
  int done = 0; // descargadas ahora
  int existing = 0; // ya estaban en la biblioteca
  int failed = 0;

  int get processed => done + existing + failed;
  bool get finished => processed >= total;
}

/// Orquesta: link -> backend (extraccion) -> descarga al telefono -> biblioteca.
class DownloadManager extends ChangeNotifier {
  DownloadManager(this._settings, this._library);

  /// Canciones de una misma playlist que se procesan en paralelo.
  static const playlistConcurrency = 2;

  final Settings _settings;
  final LibraryService _library;
  final List<DownloadTask> tasks = [];
  final List<PlaylistBatch> batches = [];

  /// Extrae el primer link http(s) de un texto compartido (p. ej. desde YouTube).
  static String? extractUrl(String text) => RegExp(r'https?://\S+').firstMatch(text)?.group(0);

  /// Links que podrian ser playlists (el backend confirma si lo son).
  static bool looksLikePlaylist(String url) =>
      RegExp(r'[?&]list=|/playlist|/sets/|/album/', caseSensitive: false).hasMatch(url);

  void clearFinished() {
    tasks.removeWhere((t) => t.finished);
    batches.removeWhere((b) => b.finished);
    notifyListeners();
  }

  BackendClient _client() {
    if (!_settings.isConfigured) {
      throw BackendException('Configura la URL del backend y la API key en Ajustes');
    }
    return BackendClient(_settings.backendUrl, _settings.apiKey);
  }

  Future<PlaylistInfo> expand(String url) => _client().expandPlaylist(url);

  /// Cuantas canciones de la playlist ya estan en la biblioteca.
  int countExisting(PlaylistInfo info) => info.entries.where((e) => _library.bySource(e.url) != null).length;

  // ------------------------------------------------------------------ una cancion

  /// Descarga una cancion. Devuelve el id de la cancion en la biblioteca
  /// (nuevo o existente), o null si fallo.
  Future<String?> add(String url, {String? title}) async {
    final task = DownloadTask(url, title: title);
    tasks.insert(0, task);
    notifyListeners();

    final existing = _library.bySource(url);
    if (existing != null) {
      task
        ..title = existing.title
        ..state = DownloadState.existing;
      notifyListeners();
      return existing.id;
    }

    BackendClient client;
    try {
      client = _client();
    } on BackendException catch (e) {
      _fail(task, e.message);
      return null;
    }

    String? jobId;
    try {
      var job = await client.createJob(url);
      jobId = job['id'] as String;
      task.state = DownloadState.processing;
      notifyListeners();

      final deadline = DateTime.now().add(const Duration(minutes: 30));
      while (job['status'] == 'queued' || job['status'] == 'running') {
        if (DateTime.now().isAfter(deadline)) throw BackendException('Tiempo de espera agotado');
        await Future<void>.delayed(const Duration(seconds: 3));
        job = await client.job(jobId);
        final t = job['title'] as String?;
        if (t != null && task.title != t) {
          task.title = t;
          notifyListeners();
        }
      }
      if (job['status'] == 'error') throw BackendException(job['error'] as String? ?? 'Error al extraer');

      task.state = DownloadState.downloading;
      notifyListeners();

      final id = newId();
      final ext = job['audio_ext'] as String? ?? 'm4a';
      final audioName = '$id.$ext';
      await client.download(jobId, 'audio', File(p.join(_library.musicDir.path, audioName)));

      String? artName;
      if (job['has_thumbnail'] == true) {
        final candidate = '$id.jpg';
        try {
          if (await client.download(jobId, 'thumbnail', File(p.join(_library.artDir.path, candidate)))) {
            artName = candidate;
          }
        } catch (_) {
          // La caratula es opcional.
        }
      }

      final duration = job['duration'] as num?;
      final meta = cleanMeta(job['title'] as String? ?? 'Sin título', job['artist'] as String?);
      await _library.addTrack(Track(
        id: id,
        title: meta.title,
        artist: meta.artist,
        album: job['album'] as String?,
        durationMs: duration == null ? null : (duration * 1000).round(),
        fileName: audioName,
        artFileName: artName,
        sourceUrl: url,
        addedAt: DateTime.now().millisecondsSinceEpoch,
      ));
      task.state = DownloadState.done;
      notifyListeners();
      return id;
    } on TimeoutException {
      _fail(task, 'El servidor no respondió a tiempo');
    } on SocketException {
      _fail(task, 'Sin conexión con el servidor');
    } catch (e) {
      _fail(task, e.toString());
    } finally {
      if (jobId != null) unawaited(client.deleteJob(jobId));
    }
    return null;
  }

  // ------------------------------------------------------------------ playlist

  /// Descarga todas las canciones de [info] y las agrega, en el mismo orden, a una
  /// playlist local con el mismo nombre (se reutiliza si ya existe: compartir de nuevo
  /// la misma playlist solo baja las canciones nuevas).
  Future<void> addPlaylist(PlaylistInfo info) async {
    // Sin repetidos dentro de la misma playlist.
    final seen = <String>{};
    final entries = [
      for (final e in info.entries)
        if (seen.add(sourceKey(e.url))) e,
    ];
    final batch = PlaylistBatch(info.title, entries.length);
    batches.insert(0, batch);
    notifyListeners();

    final playlistId = _library.playlistByName(info.title)?.id ?? await _library.createPlaylist(info.title);
    final trackIds = List<String?>.filled(entries.length, null);

    var next = 0;
    Future<void> worker() async {
      while (next < entries.length) {
        final i = next++;
        final wasInLibrary = _library.bySource(entries[i].url) != null;
        final id = await add(entries[i].url, title: entries[i].title);
        trackIds[i] = id;
        if (id == null) {
          batch.failed++;
        } else if (wasInLibrary) {
          batch.existing++;
        } else {
          batch.done++;
        }
        notifyListeners();
        await _syncPlaylistOrder(playlistId, trackIds);
      }
    }

    await Future.wait([for (var w = 0; w < playlistConcurrency; w++) worker()]);
  }

  Future<void> _orderLock = Future.value();

  /// Deja la playlist local en el orden de la original. Las canciones que el usuario
  /// haya agregado a mano a esa playlist se conservan al final.
  Future<void> _syncPlaylistOrder(int playlistId, List<String?> trackIds) {
    _orderLock = _orderLock.then((_) async {
      final ordered = trackIds.whereType<String>().toList();
      final fromSource = ordered.toSet();
      final current = await _library.playlistTracks(playlistId);
      final extras = current.map((t) => t.id).where((id) => !fromSource.contains(id)).toList();
      await _library.setPlaylistOrder(playlistId, [...ordered, ...extras]);
    }).catchError((Object e) => debugPrint('No se pudo ordenar la playlist: $e'));
    return _orderLock;
  }

  void _fail(DownloadTask task, String message) {
    task.state = DownloadState.error;
    task.error = message;
    notifyListeners();
  }
}
