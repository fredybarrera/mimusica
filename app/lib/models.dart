import 'dart:math';

/// Una cancion guardada en el telefono.
///
/// [fileName] y [artFileName] son nombres RELATIVOS a las carpetas de la app
/// (no rutas absolutas): en iOS la ruta del contenedor cambia entre
/// actualizaciones, asi que guardar rutas absolutas romperia la biblioteca.
class Track {
  final String id;
  final String title;
  final String? artist;
  final String? album;
  final int? durationMs;
  final String fileName;
  final String? artFileName;
  final String? sourceUrl;
  final int addedAt;

  const Track({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.durationMs,
    required this.fileName,
    this.artFileName,
    this.sourceUrl,
    required this.addedAt,
  });

  Duration? get duration => durationMs == null ? null : Duration(milliseconds: durationMs!);

  String get artistOrUnknown => (artist == null || artist!.isEmpty) ? 'Artista desconocido' : artist!;

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'duration_ms': durationMs,
        'file_name': fileName,
        'art_file_name': artFileName,
        'source_url': sourceUrl,
        'added_at': addedAt,
      };

  factory Track.fromMap(Map<String, Object?> m) => Track(
        id: m['id'] as String,
        title: m['title'] as String,
        artist: m['artist'] as String?,
        album: m['album'] as String?,
        durationMs: m['duration_ms'] as int?,
        fileName: m['file_name'] as String,
        artFileName: m['art_file_name'] as String?,
        sourceUrl: m['source_url'] as String?,
        addedAt: m['added_at'] as int,
      );

  Track copyWith({String? title, String? artist, String? album}) => Track(
        id: id,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        durationMs: durationMs,
        fileName: fileName,
        artFileName: artFileName,
        sourceUrl: sourceUrl,
        addedAt: addedAt,
      );
}

class Playlist {
  final int id;
  final String name;
  final int trackCount;

  const Playlist({required this.id, required this.name, this.trackCount = 0});
}

enum LibrarySort { recent, title, artist }

final _rng = Random();

String newId() {
  final now = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final rnd = _rng.nextInt(1 << 32).toRadixString(36).padLeft(7, '0');
  return '$now$rnd';
}

final _ytId = RegExp(r'(?:youtube\.com/(?:watch\?(?:[^#]*&)?v=|shorts/|live/|embed/)|youtu\.be/)([A-Za-z0-9_-]{11})');

/// Identificador estable del origen de una cancion, para detectar duplicados:
/// el mismo video de YouTube compartido con distintos formatos de link da la misma clave.
String sourceKey(String url) {
  final m = _ytId.firstMatch(url);
  return m != null ? 'yt:${m.group(1)}' : url.trim();
}

String formatDuration(Duration? d) {
  if (d == null) return '--:--';
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}
