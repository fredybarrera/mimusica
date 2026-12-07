import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models.dart';

/// Acceso a SQLite: canciones, playlists y su orden.
class AppDatabase {
  AppDatabase._(this._db);
  final Database _db;

  static Future<AppDatabase> open() async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, 'mimusica.db'),
      version: 2,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE tracks (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            artist TEXT,
            album TEXT,
            duration_ms INTEGER,
            file_name TEXT NOT NULL,
            art_file_name TEXT,
            source_url TEXT,
            added_at INTEGER NOT NULL,
            loudness REAL
          )''');
        await db.execute('''
          CREATE TABLE playlists (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )''');
        await db.execute('''
          CREATE TABLE playlist_tracks (
            playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
            track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
            position INTEGER NOT NULL
          )''');
        await db.execute('CREATE INDEX idx_pt_playlist ON playlist_tracks(playlist_id, position)');
      },
      onUpgrade: (db, from, to) async {
        // v2: volumen medido para emparejar canciones.
        if (from < 2) await db.execute('ALTER TABLE tracks ADD COLUMN loudness REAL');
      },
    );
    return AppDatabase._(db);
  }

  // ---------------------------------------------------------------- canciones

  Future<List<Track>> allTracks() async {
    final rows = await _db.query('tracks', orderBy: 'added_at DESC');
    return rows.map(Track.fromMap).toList();
  }

  Future<void> insertTrack(Track t) => _db.insert('tracks', t.toMap());

  Future<void> updateTrack(Track t) => _db.update('tracks', t.toMap(), where: 'id = ?', whereArgs: [t.id]);

  Future<void> setLoudness(String id, double? lufs) =>
      _db.update('tracks', {'loudness': lufs}, where: 'id = ?', whereArgs: [id]);

  Future<void> deleteTrack(String id) => _db.delete('tracks', where: 'id = ?', whereArgs: [id]);

  // ---------------------------------------------------------------- playlists

  Future<List<Playlist>> playlists() async {
    final rows = await _db.rawQuery('''
      SELECT p.id, p.name, COUNT(pt.track_id) AS n
      FROM playlists p LEFT JOIN playlist_tracks pt ON pt.playlist_id = p.id
      GROUP BY p.id ORDER BY p.name COLLATE NOCASE''');
    return rows
        .map((r) => Playlist(id: r['id'] as int, name: r['name'] as String, trackCount: r['n'] as int))
        .toList();
  }

  Future<int> createPlaylist(String name) =>
      _db.insert('playlists', {'name': name, 'created_at': DateTime.now().millisecondsSinceEpoch});

  Future<void> renamePlaylist(int id, String name) =>
      _db.update('playlists', {'name': name}, where: 'id = ?', whereArgs: [id]);

  Future<void> deletePlaylist(int id) => _db.delete('playlists', where: 'id = ?', whereArgs: [id]);

  Future<List<Track>> playlistTracks(int playlistId) async {
    final rows = await _db.rawQuery('''
      SELECT t.* FROM playlist_tracks pt JOIN tracks t ON t.id = pt.track_id
      WHERE pt.playlist_id = ? ORDER BY pt.position''', [playlistId]);
    return rows.map(Track.fromMap).toList();
  }

  Future<void> addToPlaylist(int playlistId, List<String> trackIds) async {
    await _db.transaction((txn) async {
      final r = await txn.rawQuery(
          'SELECT COALESCE(MAX(position), -1) AS m FROM playlist_tracks WHERE playlist_id = ?', [playlistId]);
      var pos = (r.first['m'] as int) + 1;
      for (final id in trackIds) {
        await txn.insert('playlist_tracks', {'playlist_id': playlistId, 'track_id': id, 'position': pos++});
      }
    });
  }

  /// Reemplaza el contenido/orden completo de una playlist (para reordenar o quitar).
  Future<void> setPlaylistOrder(int playlistId, List<String> trackIds) async {
    await _db.transaction((txn) async {
      await txn.delete('playlist_tracks', where: 'playlist_id = ?', whereArgs: [playlistId]);
      for (var i = 0; i < trackIds.length; i++) {
        await txn.insert('playlist_tracks', {'playlist_id': playlistId, 'track_id': trackIds[i], 'position': i});
      }
    });
  }
}
