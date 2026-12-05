import 'package:flutter_test/flutter_test.dart';
import 'package:mimusica/data/downloads.dart';
import 'package:mimusica/models.dart';

void main() {
  test('formatDuration', () {
    expect(formatDuration(const Duration(seconds: 65)), '1:05');
    expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(formatDuration(null), '--:--');
  });

  test('extractUrl toma el link de un texto compartido', () {
    expect(
      DownloadManager.extractUrl('Mira esto https://youtu.be/abc123?si=xyz genial'),
      'https://youtu.be/abc123?si=xyz',
    );
    expect(DownloadManager.extractUrl('sin link'), isNull);
  });

  test('Track ida y vuelta por la base de datos', () {
    const t = Track(id: 'a', title: 'T', artist: 'A', fileName: 'a.m4a', addedAt: 1, durationMs: 1000);
    final back = Track.fromMap(t.toMap());
    expect(back.title, 'T');
    expect(back.duration, const Duration(seconds: 1));
  });

  test('sourceKey reconoce el mismo video en distintos formatos de link', () {
    const k = 'yt:dQw4w9WgXcQ';
    expect(sourceKey('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), k);
    expect(sourceKey('https://youtu.be/dQw4w9WgXcQ?si=abc'), k);
    expect(sourceKey('https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RD1'), k);
    expect(sourceKey('https://www.youtube.com/watch?list=PL1&v=dQw4w9WgXcQ'), k);
    expect(sourceKey('https://youtube.com/shorts/dQw4w9WgXcQ'), k);
    expect(sourceKey('https://soundcloud.com/a/b'), 'https://soundcloud.com/a/b');
  });

  test('looksLikePlaylist', () {
    expect(DownloadManager.looksLikePlaylist('https://youtube.com/playlist?list=PL1'), isTrue);
    expect(DownloadManager.looksLikePlaylist('https://youtube.com/watch?v=a&list=PL1'), isTrue);
    expect(DownloadManager.looksLikePlaylist('https://youtu.be/abc'), isFalse);
    expect(DownloadManager.looksLikePlaylist('https://soundcloud.com/x/sets/y'), isTrue);
  });

  test('newId genera ids distintos', () {
    final ids = {for (var i = 0; i < 1000; i++) newId()};
    expect(ids.length, 1000);
  });
}
