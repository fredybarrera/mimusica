import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../data/library.dart';
import '../models.dart';
import 'player_screen.dart';

/// Caratula cuadrada con icono de respaldo.
class ArtThumb extends StatelessWidget {
  const ArtThumb({super.key, this.path, this.size = 48});
  final String? path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      width: size,
      height: size,
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.music_note, size: size * 0.5, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size > 100 ? 16 : 6),
      child: path == null
          ? fallback
          : Image.file(
              File(path!),
              width: size,
              height: size,
              fit: BoxFit.cover,
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
              errorBuilder: (_, __, ___) => fallback,
            ),
    );
  }
}

/// Barras verticales que suben y bajan mientras suena la cancion; quietas en pausa.
class EqualizerBars extends StatefulWidget {
  const EqualizerBars({super.key, required this.playing, required this.color, this.size = 22});
  final bool playing;
  final Color color;
  final double size;

  @override
  State<EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<EqualizerBars> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  // Cada barra oscila con su propia velocidad y fase, para que no se muevan al unisono.
  static const _speeds = [3.0, 5.0, 4.0, 6.0];
  static const _phases = [0.0, 1.7, 3.1, 0.9];
  static const _paused = [0.35, 0.6, 0.45, 0.3];

  @override
  void initState() {
    super.initState();
    if (widget.playing) _c.repeat();
  }

  @override
  void didUpdateWidget(EqualizerBars old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final barW = s / 6;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 4; i++)
              Container(
                width: barW,
                height: s *
                    (widget.playing
                        ? 0.25 + 0.75 * (0.5 + 0.5 * math.sin(_c.value * 2 * math.pi * _speeds[i] + _phases[i])).abs()
                        : _paused[i]),
                decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(barW / 2)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ruta local de la caratula (el artUri es content:// para Android Auto).
String? artPathOf(MediaItem? item) => item?.extras?['art'] as String?;

/// Barra inferior con la cancion actual. Tocarla abre el reproductor completo.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MusicHandler>();
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      builder: (context, snap) {
        final item = snap.data;
        if (item == null) return const SizedBox.shrink();
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlayerScreen())),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  ArtThumb(path: artPathOf(item), size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      // min: fuera de la barra inferior (detalle de playlist) la columna se
                      // estiraba a toda la pantalla.
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(item.artist ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  StreamBuilder<PlaybackState>(
                    stream: handler.playbackState,
                    builder: (context, s) {
                      final playing = s.data?.playing ?? false;
                      return IconButton(
                        iconSize: 36,
                        icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                        onPressed: playing ? handler.pause : handler.play,
                      );
                    },
                  ),
                  IconButton(iconSize: 32, icon: const Icon(Icons.skip_next_rounded), onPressed: handler.skipToNext),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Fila de cancion reutilizable con menu de acciones.
class TrackTile extends StatelessWidget {
  const TrackTile({super.key, required this.track, required this.onTap, this.trailingExtra, this.showMenu = true});
  final Track track;
  final VoidCallback onTap;
  final Widget? trailingExtra;
  final bool showMenu;

  @override
  Widget build(BuildContext context) {
    final lib = context.read<LibraryService>();
    final handler = context.read<MusicHandler>();
    // Resalta la cancion que esta sonando (o en pausa): texto en color de acento y un icono
    // sobre la caratula. El id del MediaItem es el id de la cancion.
    return StreamBuilder<MediaItem?>(
      stream: handler.mediaItem,
      builder: (context, snap) {
        final current = snap.data?.id == track.id;
        return ListTile(
          selected: current,
          leading: current
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    ArtThumb(path: lib.artPath(track)),
                    Container(
                      width: 48,
                      height: 48,
                      decoration:
                          BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                    ),
                    StreamBuilder<PlaybackState>(
                      stream: handler.playbackState,
                      builder: (context, s) => EqualizerBars(
                        playing: s.data?.playing ?? false,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                )
              : ArtThumb(path: lib.artPath(track)),
          title: Text(track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: current ? const TextStyle(fontWeight: FontWeight.w600) : null),
          subtitle: Text('${track.artistOrUnknown} · ${formatDuration(track.duration)}',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: onTap,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showMenu) TrackMenu(track: track),
              if (trailingExtra != null) trailingExtra!,
            ],
          ),
        );
      },
    );
  }
}

class TrackMenu extends StatelessWidget {
  const TrackMenu({super.key, required this.track});
  final Track track;

  @override
  Widget build(BuildContext context) {
    final handler = context.read<MusicHandler>();
    return PopupMenuButton<String>(
      onSelected: (v) async {
        switch (v) {
          case 'next':
            await handler.playNext(track);
            if (context.mounted) _toast(context, 'Sonará a continuación');
          case 'queue':
            await handler.enqueue(track);
            if (context.mounted) _toast(context, 'Agregada a la cola');
          case 'playlist':
            await showAddToPlaylistDialog(context, [track.id]);
          case 'edit':
            await showEditTrackDialog(context, track);
          case 'delete':
            await _confirmDelete(context);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'next', child: Text('Reproducir a continuación')),
        PopupMenuItem(value: 'queue', child: Text('Agregar a la cola')),
        PopupMenuItem(value: 'playlist', child: Text('Agregar a playlist…')),
        PopupMenuItem(value: 'edit', child: Text('Editar datos')),
        PopupMenuItem(value: 'delete', child: Text('Eliminar del teléfono')),
      ],
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminar canción'),
        content: Text('Se borrará "${track.title}" del teléfono y de todas las playlists.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (ok == true && context.mounted) await context.read<LibraryService>().deleteTrack(track);
  }
}

void _toast(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));

Future<String?> askText(BuildContext context, {required String title, String initial = '', String label = 'Nombre'}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (v) => Navigator.pop(c, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Guardar')),
      ],
    ),
  );
}

Future<void> showAddToPlaylistDialog(BuildContext context, List<String> trackIds) async {
  final lib = context.read<LibraryService>();
  final choice = await showDialog<int>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Agregar a playlist'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, -1),
          child: const ListTile(leading: Icon(Icons.add), title: Text('Nueva playlist…')),
        ),
        for (final pl in lib.playlists)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, pl.id),
            child: ListTile(title: Text(pl.name), subtitle: Text('${pl.trackCount} canciones')),
          ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  var playlistId = choice;
  if (choice == -1) {
    final name = await askText(context, title: 'Nueva playlist');
    if (name == null || name.isEmpty) return;
    playlistId = await lib.createPlaylist(name);
  }
  await lib.addToPlaylist(playlistId, trackIds);
  if (context.mounted) _toast(context, 'Agregada a la playlist');
}

Future<void> showEditTrackDialog(BuildContext context, Track track) async {
  final title = TextEditingController(text: track.title);
  final artist = TextEditingController(text: track.artist ?? '');
  final album = TextEditingController(text: track.album ?? '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Editar datos'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Título')),
          TextField(controller: artist, decoration: const InputDecoration(labelText: 'Artista')),
          TextField(controller: album, decoration: const InputDecoration(labelText: 'Álbum')),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              switch (track.loudness) {
                null => 'Volumen: midiendo…',
                final l when l > 0 => 'Volumen: no se pudo medir',
                final l => 'Volumen: ${l.toStringAsFixed(1)} LUFS · ajuste '
                    '${track.gainDb >= 0 ? '+' : ''}${track.gainDb.toStringAsFixed(1)} dB',
              },
              style: Theme.of(c).textTheme.bodySmall,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Guardar')),
      ],
    ),
  );
  if (ok != true || !context.mounted || title.text.trim().isEmpty) return;
  await context.read<LibraryService>().updateTrack(
        track.copyWith(title: title.text.trim(), artist: artist.text.trim(), album: album.text.trim()),
      );
}
