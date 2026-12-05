import 'package:flutter_test/flutter_test.dart';
import 'package:mimusica/data/title_cleaner.dart';

void main() {
  void expectClean(String title, String? artist, String eTitle, String? eArtist) {
    final r = cleanMeta(title, artist);
    expect(r.title, eTitle, reason: 'titulo de "$title"');
    expect(r.artist, eArtist, reason: 'artista de "$title"');
    // Idempotente.
    final again = cleanMeta(r.title, r.artist);
    expect(again.title, r.title);
    expect(again.artist, r.artist);
  }

  test('quita sufijos de relleno', () {
    expectClean('Locura y Pasión - VIDEO OFICIAL', 'Santa Feria', 'Locura y Pasión', 'Santa Feria');
  });

  test('quita grupos de relleno y conserva los demas', () {
    expectClean('La Banda de Lechuga (Canta Damian Perez) (video con Letra)', 'Que Locura Fue Enamorarme de Ti',
        'La Banda de Lechuga (Canta Damian Perez)', 'Que Locura Fue Enamorarme de Ti');
    expectClean('Song [Official Music Video]', 'X', 'Song', 'X');
    expectClean('Song (Lyrics)', 'X', 'Song', 'X');
  });

  test('separa "Artista - Cancion" cuando el artista esta en la lista de canales', () {
    expectClean('Los del Fuego - Jurabas Tu | Video con Letra', 'Cumbia Fantastico, Los del Fuego', 'Jurabas Tu',
        'Los del Fuego');
    expectClean('Leo Mattioli - Le Pido a Dios (Video Oficial CumbiaTube)',
        'CumbiaTube, CumbiaTube Santafesina, Leo Mattioli (Oficial)', 'Le Pido a Dios', 'Leo Mattioli');
    expectClean('Leo Mattioli - Llorarás Más de Diez Veces (en vivo en el Opera)',
        'Leo Mattioli (Oficial), CumbiaTube, CumbiaTube Santafesina', 'Llorarás Más de Diez Veces (en vivo en el Opera)',
        'Leo Mattioli');
  });

  test('si el artista es el canal, manda el titulo', () {
    final r = cleanMeta('Gilda - Fuiste (Video Oficial CumbiaTube)', 'CumbiaTube', artistIsChannel: true);
    expect(r.title, 'Fuiste');
    expect(r.artist, 'Gilda');
    // Sin guion, se queda el canal.
    final r2 = cleanMeta('La Cumbia de los Trapos', 'Yerba Brava', artistIsChannel: true);
    expect(r2.artist, 'Yerba Brava');
    // Sin la marca, el canal se respeta (puede ser el artista real).
    expect(cleanMeta('Gilda - Fuiste', 'CumbiaTube').artist, 'CumbiaTube');
  });

  test('sin artista, separa por el guion', () {
    expectClean('Gilda - Fuiste', null, 'Fuiste', 'Gilda');
  });

  test('no toca lo que no reconoce', () {
    for (final t in [
      'Previa y salida del telón | Los Acereros',
      'Paisaje | Versión Restaurada',
      'El Crack, Por FAMILIA MISERABLE',
      'SESSIONES CON PUBLICO #19 (SIN MIEDO : 1 "TIRO")',
      'CASAPARLANTE: SANTAFERIA',
    ]) {
      expectClean(t, 'Alguien', t, 'Alguien');
    }
  });

  test('limpia artistas', () {
    expect(cleanArtist('Shakira - Topic'), 'Shakira');
    expect(cleanArtist('ShakiraVEVO'), 'Shakira');
    expect(cleanArtist('Leo Mattioli (Oficial)'), 'Leo Mattioli');
  });

  test('si todo era relleno, conserva el original', () {
    expectClean('Video Oficial', 'X', 'Video Oficial', 'X');
  });
}
