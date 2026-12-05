import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../models.dart';
import 'widgets.dart';

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MusicHandler>();
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down), onPressed: () => Navigator.pop(context)),
        actions: [
          _SleepTimerButton(handler: handler),
          IconButton(
            tooltip: 'Cola',
            icon: const Icon(Icons.queue_music),
            onPressed: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => _QueueSheet(handler: handler),
            ),
          ),
        ],
      ),
      // SafeArea: en Android 15+ la app se dibuja bajo la barra de navegacion (edge-to-edge);
      // sin esto los controles quedan tapados por los botones del sistema.
      body: SafeArea(
        top: false,
        child: StreamBuilder<MediaItem?>(
        stream: handler.mediaItem,
        builder: (context, snap) {
          final item = snap.data;
          if (item == null) return const Center(child: Text('Nada en reproducción'));
          return LayoutBuilder(builder: (context, box) {
            final artSize = math.max(80.0, math.min(box.maxWidth - 64, box.maxHeight * 0.45));
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  const Spacer(),
                  ArtThumb(path: artPathOf(item), size: artSize),
                  const Spacer(),
                  Text(item.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text(item.artist ?? '', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 16),
                  _SeekBar(handler: handler),
                  _Controls(handler: handler),
                  const SizedBox(height: 16),
                ],
              ),
            );
          });
        },
        ),
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.handler});
  final MusicHandler handler;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration?>(
      stream: widget.handler.durationStream,
      builder: (context, d) {
        final total = d.data ?? Duration.zero;
        return StreamBuilder<Duration>(
          stream: widget.handler.positionStream,
          builder: (context, p) {
            final pos = p.data ?? Duration.zero;
            final max = total.inMilliseconds.toDouble();
            final value = (_dragging ?? pos.inMilliseconds.toDouble()).clamp(0.0, max > 0 ? max : 1.0);
            return Column(
              children: [
                Slider(
                  max: max > 0 ? max : 1.0,
                  value: value,
                  onChanged: max > 0 ? (v) => setState(() => _dragging = v) : null,
                  onChangeEnd: (v) {
                    widget.handler.seek(Duration(milliseconds: v.round()));
                    setState(() => _dragging = null);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(formatDuration(Duration(milliseconds: value.round()))),
                      Text(formatDuration(total)),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.handler});
  final MusicHandler handler;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return StreamBuilder<PlaybackState>(
      stream: handler.playbackState,
      builder: (context, snap) {
        final s = snap.data;
        final playing = s?.playing ?? false;
        final shuffle = s?.shuffleMode == AudioServiceShuffleMode.all;
        final repeat = s?.repeatMode ?? AudioServiceRepeatMode.none;
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              tooltip: 'Aleatorio',
              iconSize: 28,
              icon: Icon(Icons.shuffle, color: shuffle ? accent : null),
              onPressed: handler.toggleShuffle,
            ),
            IconButton(iconSize: 44, icon: const Icon(Icons.skip_previous_rounded), onPressed: handler.skipToPrevious),
            IconButton.filled(
              iconSize: 56,
              icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
              onPressed: playing ? handler.pause : handler.play,
            ),
            IconButton(iconSize: 44, icon: const Icon(Icons.skip_next_rounded), onPressed: handler.skipToNext),
            IconButton(
              tooltip: 'Repetir',
              iconSize: 28,
              icon: Icon(
                repeat == AudioServiceRepeatMode.one ? Icons.repeat_one : Icons.repeat,
                color: repeat == AudioServiceRepeatMode.none ? null : accent,
              ),
              onPressed: handler.cycleRepeat,
            ),
          ],
        );
      },
    );
  }
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet({required this.handler});
  final MusicHandler handler;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: StreamBuilder<List<MediaItem>>(
        stream: handler.queue,
        builder: (context, snap) {
          final q = snap.data ?? const [];
          final current = handler.playbackState.value.queueIndex;
          return ReorderableListView.builder(
            buildDefaultDragHandles: false,
            // La ultima cancion de la cola no debe quedar bajo la barra de navegacion.
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 8),
            itemCount: q.length,
            onReorderItem: (from, to) => handler.moveQueueItem(from, to),
            header: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Cola de reproducción (${q.length})', style: Theme.of(context).textTheme.titleMedium),
            ),
            itemBuilder: (_, i) => ListTile(
              key: ValueKey('q-$i-${q[i].id}'),
              selected: i == current,
              leading: ArtThumb(path: artPathOf(q[i]), size: 40),
              title: Text(q[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(q[i].artist ?? '', maxLines: 1),
              onTap: () => handler.skipToQueueItem(i),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (i != current)
                    IconButton(icon: const Icon(Icons.close), onPressed: () => handler.removeQueueItemAt(i)),
                  ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SleepTimerButton extends StatelessWidget {
  const _SleepTimerButton({required this.handler});
  final MusicHandler handler;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DateTime?>(
      valueListenable: handler.sleepAt,
      builder: (context, at, _) => PopupMenuButton<int>(
        tooltip: 'Temporizador',
        icon: Icon(Icons.bedtime_outlined, color: at != null ? Theme.of(context).colorScheme.primary : null),
        onSelected: (m) => handler.setSleepTimer(m == 0 ? null : Duration(minutes: m)),
        itemBuilder: (_) => [
          if (at != null) const PopupMenuItem(value: 0, child: Text('Cancelar temporizador')),
          for (final m in [15, 30, 45, 60, 90]) PopupMenuItem(value: m, child: Text('Pausar en $m min')),
        ],
      ),
    );
  }
}
