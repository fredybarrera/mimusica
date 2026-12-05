/// Limpieza de titulos y artistas que vienen de videos de YouTube.
///
/// - Quita relleno: "(Video Oficial)", "[Lyrics]", "- VIDEO OFICIAL", "| Video con Letra"...
/// - "Artista - Cancion": si "Artista" es el artista (o uno de la lista de canales), lo saca del
///   titulo. Sin artista conocido, tambien separa.
/// - Artista: "Leo Mattioli (Oficial)" -> "Leo Mattioli"; "X - Topic" -> "X"; "XVEVO" -> "X".
///
/// Es idempotente: limpiar un titulo ya limpio no lo cambia. No toca lo que no reconoce
/// (p. ej. "(En vivo)", "(Canta ...)", "| Versión Restaurada").
library;

typedef CleanMeta = ({String title, String? artist});

// Grupo entre parentesis/corchetes que contiene una palabra de "relleno de video".
final _noiseGroup = RegExp(
  r'\s*[\(\[][^\)\]]*\b(?:v[ií]deo|videoclip|official|oficial|lyrics?|letra|audio|visuali[sz]er|hd|4k)\b[^\)\]]*[\)\]]',
  caseSensitive: false,
  unicode: true,
);

// Sufijo tras " - " o " | " formado SOLO por palabras de relleno ("- VIDEO OFICIAL").
final _noiseSuffix = RegExp(
  r'\s+[-|–—]\s*(?:(?:v[ií]deo|videoclip|clip|oficial|official|music|musical|audio|con|letra|lyrics?|hd|hq|4k|visuali[sz]er)[\s/&]*)+$',
  caseSensitive: false,
  unicode: true,
);

final _dashSplit = RegExp(r'\s+[-–—]\s+');

final _artistNoise = [
  RegExp(r'\s*[\(\[](?:oficial|official)[\)\]]', caseSensitive: false),
  RegExp(r'\s+-\s+topic$', caseSensitive: false),
  RegExp(r'\s*vevo$', caseSensitive: false),
  RegExp(r'\s+(?:oficial|official)$', caseSensitive: false),
];

String _collapse(String s) => s.replaceAll(RegExp(r'\s{2,}'), ' ').trim();

String _stripNoise(String title) {
  var t = title;
  String prev;
  do {
    prev = t;
    t = t.replaceAll(_noiseGroup, '').replaceAll(_noiseSuffix, '');
  } while (t != prev);
  return _collapse(t);
}

String cleanArtist(String artist) {
  var a = artist;
  for (final r in _artistNoise) {
    a = a.replaceAll(r, '');
  }
  return _collapse(a);
}

/// [artistIsChannel]: el artista es solo el nombre del canal que subio el video (p. ej. al
/// extraer en el telefono). Entonces "Artista - Cancion" en el titulo manda sobre el canal.
CleanMeta cleanMeta(String title, String? artist, {bool artistIsChannel = false}) {
  var t = _stripNoise(title);
  if (t.isEmpty) t = _collapse(title);

  final candidates = (artist ?? '')
      .split(',')
      .map(cleanArtist)
      .where((a) => a.isNotEmpty)
      .toList();
  var a = candidates.length == 1 ? candidates.first : (artist == null ? null : _collapse(artist));
  if (a != null && a.isEmpty) a = null;

  final m = _dashSplit.firstMatch(t);
  if (m != null) {
    final left = t.substring(0, m.start).trim();
    final right = t.substring(m.end).trim();
    if (left.isNotEmpty && right.isNotEmpty) {
      final match = candidates.where((c) => c.toLowerCase() == left.toLowerCase()).firstOrNull;
      if (match != null) {
        a = match;
        t = right;
      } else if (a == null || artistIsChannel) {
        a = left;
        t = right;
      }
    }
  }
  return (title: t, artist: a);
}
