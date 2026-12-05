import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/library.dart';
import '../models.dart';

/// Inicia el servicio de audio del sistema. A traves de el, la reproduccion:
///  - sigue con la pantalla bloqueada (servicio en primer plano en Android),
///  - muestra controles en la notificacion y la pantalla de bloqueo,
///  - responde a los controles del volante (Bluetooth / Android Auto),
///  - expone la biblioteca a Android Auto (y, a futuro, CarPlay).
Future<MusicHandler> initAudio(LibraryService library) async {
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  return AudioService.init(
    builder: () => MusicHandler(library),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.mimusica.audio',
      androidNotificationChannelName: 'Reproducción',
      androidNotificationIcon: 'drawable/ic_stat_music',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
    ),
  );
}

/// Abstraccion del reproductor (PlayerService). Toda la UI habla con esta clase;
/// el motor (just_audio) queda encapsulado y se puede reemplazar sin tocar pantallas.
class MusicHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  MusicHandler(this._library) {
    _player.playbackEventStream.listen((_) => _broadcastState(), onError: (Object e, StackTrace st) {
      debugPrint('Error de reproduccion: $e');
    });
    _player.playingStream.listen((_) => _broadcastState());
    _player.shuffleModeEnabledStream.listen((_) => _broadcastState());
    _player.loopModeStream.listen((_) => _broadcastState());
    _player.currentIndexStream.listen((index) {
      final q = queue.value;
      if (index != null && index < q.length) mediaItem.add(q[index]);
    });
  }

  final LibraryService _library;
  final AudioPlayer _player = AudioPlayer();
  final _rng = Random();

  // Prefijos de IDs para la navegacion de Android Auto.
  static const _rootSongs = 'lib';
  static const _rootPlaylists = 'pls';
  static const _shuffleAll = 'act:shuffle';

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  bool get isShuffle => _player.shuffleModeEnabled;
  LoopMode get loopMode => _player.loopMode;

  // ------------------------------------------------------------------ conversion

  MediaItem toMediaItem(Track t) {
    final art = _library.artPath(t);
    return MediaItem(
      id: t.id,
      title: t.title,
      artist: t.artistOrUnknown,
      album: t.album,
      duration: t.duration,
      artUri: art == null ? null : Uri.file(art),
      playable: true,
      extras: {'path': _library.audioPath(t)},
    );
  }

  AudioSource _source(MediaItem m) => AudioSource.file(m.extras!['path'] as String, tag: m);

  // ------------------------------------------------------------------ API para la UI

  /// Reemplaza la cola y empieza a reproducir.
  Future<void> playTracks(List<Track> tracks, {int startIndex = 0, bool shuffle = false}) async {
    if (tracks.isEmpty) return;
    final items = tracks.map(toMediaItem).toList();
    final start = shuffle ? _rng.nextInt(items.length) : startIndex.clamp(0, items.length - 1);
    queue.add(items);
    mediaItem.add(items[start]);
    await _player.setAudioSources(items.map(_source).toList(), initialIndex: start);
    await _player.setShuffleModeEnabled(shuffle);
    if (shuffle) await _player.shuffle();
    unawaited(_player.play());
  }

  /// Inserta una cancion para que suene a continuacion.
  Future<void> playNext(Track t) async {
    if (queue.value.isEmpty) return playTracks([t]);
    final item = toMediaItem(t);
    final index = (_player.currentIndex ?? -1) + 1;
    await _player.insertAudioSource(index, _source(item));
    queue.add(List.of(queue.value)..insert(index, item));
  }

  Future<void> enqueue(Track t) async {
    if (queue.value.isEmpty) return playTracks([t]);
    await addQueueItem(toMediaItem(t));
  }

  Future<void> moveQueueItem(int from, int to) async {
    await _player.moveAudioSource(from, to);
    final q = List.of(queue.value);
    q.insert(to, q.removeAt(from));
    queue.add(q);
  }

  Future<void> toggleShuffle() =>
      setShuffleMode(isShuffle ? AudioServiceShuffleMode.none : AudioServiceShuffleMode.all);

  Future<void> cycleRepeat() => setRepeatMode(switch (_player.loopMode) {
        LoopMode.off => AudioServiceRepeatMode.all,
        LoopMode.all => AudioServiceRepeatMode.one,
        LoopMode.one => AudioServiceRepeatMode.none,
      });

  // --- temporizador para dormir / apagar
  Timer? _sleepTimer;
  final sleepAt = ValueNotifier<DateTime?>(null);

  void setSleepTimer(Duration? d) {
    _sleepTimer?.cancel();
    sleepAt.value = d == null ? null : DateTime.now().add(d);
    if (d != null) {
      _sleepTimer = Timer(d, () {
        pause();
        sleepAt.value = null;
      });
    }
  }

  // ------------------------------------------------------------------ controles del sistema

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  /// Al quitar la app de "Recientes" (o "Cerrar todo") se detiene la musica y se quita la
  /// notificacion. Sin esto, el servicio de audio seguia sonando en segundo plano.
  @override
  Future<void> onTaskRemoved() => stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.seekToNext();

  @override
  Future<void> skipToPrevious() async {
    // Comportamiento estandar: si ya avanzo >3 s, vuelve al inicio de la cancion.
    if (_player.position > const Duration(seconds: 3) || !_player.hasPrevious) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    await _player.seek(Duration.zero, index: index);
    if (!_player.playing) unawaited(_player.play());
  }

  @override
  Future<void> addQueueItem(MediaItem mediaItem) async {
    await _player.addAudioSource(_source(mediaItem));
    queue.add([...queue.value, mediaItem]);
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    await _player.removeAudioSourceAt(index);
    queue.add(List.of(queue.value)..removeAt(index));
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode != AudioServiceShuffleMode.none;
    if (enabled) await _player.shuffle();
    await _player.setShuffleModeEnabled(enabled);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) => _player.setLoopMode(switch (repeatMode) {
        AudioServiceRepeatMode.none => LoopMode.off,
        AudioServiceRepeatMode.one => LoopMode.one,
        AudioServiceRepeatMode.all || AudioServiceRepeatMode.group => LoopMode.all,
      });

  // ------------------------------------------------------------------ Android Auto

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    switch (parentMediaId) {
      case AudioService.browsableRootId:
        return [
          MediaItem(id: _shuffleAll, title: 'Aleatorio: toda la música', playable: true),
          MediaItem(id: _rootPlaylists, title: 'Playlists', playable: false),
          MediaItem(id: _rootSongs, title: 'Canciones', playable: false),
        ];
      case AudioService.recentRootId:
        final current = mediaItem.value;
        return current == null ? const [] : [current];
      case _rootPlaylists:
        return _library.playlists
            .map((pl) => MediaItem(
                  id: 'pl:${pl.id}',
                  title: pl.name,
                  displaySubtitle: '${pl.trackCount} canciones',
                  playable: false,
                ))
            .toList();
      case _rootSongs:
        final tracks = _library.sorted(LibrarySort.title);
        return [
          for (var i = 0; i < tracks.length; i++)
            toMediaItem(tracks[i]).copyWith(id: 'lib:$i:${tracks[i].id}'),
        ];
    }
    if (parentMediaId.startsWith('pl:')) {
      final plId = int.parse(parentMediaId.substring(3));
      final tracks = await _library.playlistTracks(plId);
      return [
        for (var i = 0; i < tracks.length; i++) toMediaItem(tracks[i]).copyWith(id: 'plt:$plId:$i'),
      ];
    }
    return const [];
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    if (mediaId == _shuffleAll) {
      return playTracks(_library.tracks, shuffle: true);
    }
    final parts = mediaId.split(':');
    if (parts.first == 'lib' && parts.length >= 3) {
      final tracks = _library.sorted(LibrarySort.title);
      final idx = tracks.indexWhere((t) => t.id == parts[2]);
      return playTracks(tracks, startIndex: idx < 0 ? 0 : idx);
    }
    if (parts.first == 'plt' && parts.length == 3) {
      final tracks = await _library.playlistTracks(int.parse(parts[1]));
      return playTracks(tracks, startIndex: int.parse(parts[2]));
    }
    final single = _library.byId(mediaId);
    if (single != null) return playTracks([single]);
  }

  /// Busqueda por voz: "Ok Google, pon `cancion/artista/playlist` en MiMusica".
  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return playTracks(_library.tracks, shuffle: true);
    for (final pl in _library.playlists) {
      if (pl.name.toLowerCase() == q) return playTracks(await _library.playlistTracks(pl.id));
    }
    final hits = _library.sorted(LibrarySort.artist, query: q);
    if (hits.isNotEmpty) return playTracks(hits);
  }

  @override
  Future<List<MediaItem>> search(String query, [Map<String, dynamic>? extras]) async =>
      _library.sorted(LibrarySort.title, query: query).take(50).map(toMediaItem).toList();

  // ------------------------------------------------------------------ estado -> sistema

  void _broadcastState() {
    final playing = _player.playing;
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.setShuffleMode,
        MediaAction.setRepeatMode,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _player.currentIndex,
      shuffleMode: _player.shuffleModeEnabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
      repeatMode: switch (_player.loopMode) {
        LoopMode.off => AudioServiceRepeatMode.none,
        LoopMode.one => AudioServiceRepeatMode.one,
        LoopMode.all => AudioServiceRepeatMode.all,
      },
    ));
  }
}
