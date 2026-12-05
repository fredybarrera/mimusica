import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import 'database.dart';
import 'title_cleaner.dart';

class RestoreSummary {
  int added = 0;
  int existing = 0;
  int missing = 0;
  int playlistsCreated = 0;
  int playlistsMerged = 0;
}

/// Biblioteca local: archivos de audio + caratulas + base de datos.
/// Mantiene en memoria la lista de canciones y playlists para que la UI
/// y Android Auto respondan rapido.
class LibraryService extends ChangeNotifier {
  LibraryService._(this._db, this.musicDir, this.artDir);

  final AppDatabase _db;
  final Directory musicDir;
  final Directory artDir;

  List<Track> _tracks = [];
  List<Playlist> _playlists = [];

  List<Track> get tracks => _tracks;
  List<Playlist> get playlists => _playlists;

  static Future<LibraryService> init() async {
    final db = await AppDatabase.open();
    final docs = await getApplicationDocumentsDirectory();
    final music = Directory(p.join(docs.path, 'music'));
    final art = Directory(p.join(docs.path, 'art'));
    await music.create(recursive: true);
    await art.create(recursive: true);
    final lib = LibraryService._(db, music, art);
    await lib.refresh();
    return lib;
  }

  Map<String, Track> _bySource = {};

  Future<void> refresh() async {
    _tracks = await _db.allTracks();
    _playlists = await _db.playlists();
    _bySource = {
      for (final t in _tracks)
        if (t.sourceUrl != null) sourceKey(t.sourceUrl!): t,
    };
    notifyListeners();
  }

  /// Cancion ya descargada desde el mismo origen (mismo video), si existe.
  Track? bySource(String url) => _bySource[sourceKey(url)];

  Playlist? playlistByName(String name) {
    final n = name.trim().toLowerCase();
    for (final pl in _playlists) {
      if (pl.name.trim().toLowerCase() == n) return pl;
    }
    return null;
  }

  String audioPath(Track t) => p.join(musicDir.path, t.fileName);
  String? artPath(Track t) => t.artFileName == null ? null : p.join(artDir.path, t.artFileName!);

  Track? byId(String id) {
    for (final t in _tracks) {
      if (t.id == id) return t;
    }
    return null;
  }

  List<Track> sorted(LibrarySort sort, {String query = ''}) {
    final q = query.trim().toLowerCase();
    final list = q.isEmpty
        ? List<Track>.of(_tracks)
        : _tracks
            .where((t) =>
                t.title.toLowerCase().contains(q) ||
                (t.artist ?? '').toLowerCase().contains(q) ||
                (t.album ?? '').toLowerCase().contains(q))
            .toList();
    switch (sort) {
      case LibrarySort.recent:
        list.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      case LibrarySort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case LibrarySort.artist:
        list.sort((a, b) {
          final c = a.artistOrUnknown.toLowerCase().compareTo(b.artistOrUnknown.toLowerCase());
          return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });
    }
    return list;
  }

  // ------------------------------------------------------------- alta / baja

  /// Importa archivos de audio que ya estan en el telefono (se copian a la app).
  Future<int> importFromDevice() async {
    // file_picker 13+: estatico, seleccion multiple; lista vacia si se cancela.
    final files = await FilePicker.pickFiles(type: FileType.audio);
    if (files.isEmpty) return 0;
    var count = 0;
    final probe = AudioPlayer();
    try {
      for (final f in files) {
        if (f.path == null) continue;
        final id = newId();
        final ext = p.extension(f.path!).toLowerCase();
        final fileName = '$id$ext';
        final dest = p.join(musicDir.path, fileName);
        await File(f.path!).copy(dest);
        Duration? duration;
        try {
          duration = await probe.setFilePath(dest);
        } catch (_) {}
        await _db.insertTrack(Track(
          id: id,
          title: p.basenameWithoutExtension(f.name),
          durationMs: duration?.inMilliseconds,
          fileName: fileName,
          addedAt: DateTime.now().millisecondsSinceEpoch,
        ));
        count++;
      }
    } finally {
      await probe.dispose();
    }
    await refresh();
    return count;
  }

  /// Registra una cancion ya descargada en las carpetas de la app.
  Future<void> addTrack(Track t) async {
    await _db.insertTrack(t);
    await refresh();
  }

  Future<void> updateTrack(Track t) async {
    await _db.updateTrack(t);
    await refresh();
  }

  /// Canciones cuyo titulo/artista cambiaria al limpiarlos (ver title_cleaner.dart).
  List<({Track before, Track after})> pendingTitleCleanups() {
    final out = <({Track before, Track after})>[];
    for (final t in tracks) {
      final c = cleanMeta(t.title, t.artist);
      if (c.title != t.title || c.artist != t.artist) {
        out.add((before: t, after: t.copyWith(title: c.title, artist: c.artist)));
      }
    }
    return out;
  }

  Future<void> updateTracks(Iterable<Track> list) async {
    for (final t in list) {
      await _db.updateTrack(t);
    }
    await refresh();
  }

  Future<void> deleteTrack(Track t) async {
    await _db.deleteTrack(t.id);
    await _deleteQuietly(audioPath(t));
    final art = artPath(t);
    if (art != null) await _deleteQuietly(art);
    await refresh();
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Espacio usado por la musica, en bytes.
  Future<int> storageBytes() async {
    var total = 0;
    for (final dir in [musicDir, artDir]) {
      await for (final e in dir.list()) {
        if (e is File) total += await e.length();
      }
    }
    return total;
  }

  // ------------------------------------------------------------- respaldo

  /// Contenido de library.json: canciones y playlists (con su orden).
  Future<Map<String, Object?>> exportLibraryJson() async => {
        'tracks': [for (final t in _tracks) t.toMap()],
        'playlists': [
          for (final pl in _playlists)
            {
              'name': pl.name,
              'track_ids': [for (final t in await _db.playlistTracks(pl.id)) t.id],
            },
        ],
      };

  /// Combina un respaldo extraido en [staging] con la biblioteca actual.
  /// No borra nada; no duplica canciones (mismo id o mismo origen).
  Future<RestoreSummary> mergeBackup(Directory staging, Map<String, dynamic> json) async {
    final s = RestoreSummary();
    final idMap = <String, String>{}; // id en el respaldo -> id en la biblioteca

    for (final raw in (json['tracks'] as List? ?? const [])) {
      final t = Track.fromMap(Map<String, Object?>.from(raw as Map));
      // Seguridad: solo nombres de archivo simples (sin rutas como "../").
      final safeNames = t.fileName == p.basename(t.fileName) &&
          (t.artFileName == null || t.artFileName == p.basename(t.artFileName!));
      if (!safeNames) {
        s.missing++;
        continue;
      }
      final sameId = byId(t.id);
      final sameSource = t.sourceUrl == null ? null : bySource(t.sourceUrl!);
      final existing = sameId ?? sameSource;
      if (existing != null) {
        idMap[t.id] = existing.id;
        s.existing++;
        continue;
      }
      final audio = File(p.join(staging.path, 'music', t.fileName));
      if (!await audio.exists()) {
        s.missing++;
        continue;
      }
      await _moveFile(audio, p.join(musicDir.path, t.fileName));
      var track = t;
      if (t.artFileName != null) {
        final art = File(p.join(staging.path, 'art', t.artFileName!));
        if (await art.exists()) {
          await _moveFile(art, p.join(artDir.path, t.artFileName!));
        } else {
          track = Track.fromMap({...t.toMap(), 'art_file_name': null});
        }
      }
      await _db.insertTrack(track);
      idMap[t.id] = t.id;
      s.added++;
      // Mantener el indice por origen al dia para detectar duplicados dentro del mismo respaldo.
      _tracks = [..._tracks, track];
      if (track.sourceUrl != null) _bySource[sourceKey(track.sourceUrl!)] = track;
    }

    await refresh();
    for (final raw in (json['playlists'] as List? ?? const [])) {
      final m = raw as Map;
      final name = (m['name'] as String?)?.trim();
      if (name == null || name.isEmpty) continue;
      final ids = [
        for (final id in (m['track_ids'] as List? ?? const []))
          if (idMap[id] != null) idMap[id]!,
      ];
      final existing = playlistByName(name);
      final plId = existing?.id ?? await _db.createPlaylist(name);
      if (existing == null) {
        s.playlistsCreated++;
      } else {
        s.playlistsMerged++;
      }
      final current = existing == null ? <String>[] : [for (final t in await _db.playlistTracks(plId)) t.id];
      final set = ids.toSet();
      await _db.setPlaylistOrder(plId, [...ids, ...current.where((id) => !set.contains(id))]);
    }
    await refresh();
    return s;
  }

  Future<void> _moveFile(File src, String dest) async {
    try {
      await src.rename(dest); // misma particion: instantaneo
    } on FileSystemException {
      await src.copy(dest);
      await src.delete();
    }
  }

  // ------------------------------------------------------------- playlists

  Future<int> createPlaylist(String name) async {
    final id = await _db.createPlaylist(name);
    await refresh();
    return id;
  }

  Future<void> renamePlaylist(int id, String name) async {
    await _db.renamePlaylist(id, name);
    await refresh();
  }

  Future<void> deletePlaylist(int id) async {
    await _db.deletePlaylist(id);
    await refresh();
  }

  Future<List<Track>> playlistTracks(int id) => _db.playlistTracks(id);

  Future<void> addToPlaylist(int playlistId, List<String> trackIds) async {
    await _db.addToPlaylist(playlistId, trackIds);
    await refresh();
  }

  Future<void> setPlaylistOrder(int playlistId, List<String> trackIds) async {
    await _db.setPlaylistOrder(playlistId, trackIds);
    await refresh();
  }
}
