import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../data/library.dart';
import '../models.dart';
import 'widgets.dart';

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    return Scaffold(
      appBar: AppBar(title: const Text('Playlists')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.playlist_add),
        label: const Text('Nueva'),
        onPressed: () async {
          final name = await askText(context, title: 'Nueva playlist');
          if (name != null && name.isNotEmpty) await lib.createPlaylist(name);
        },
      ),
      body: lib.playlists.isEmpty
          ? const Center(child: Text('Aún no tienes playlists'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: lib.playlists.length,
              itemBuilder: (_, i) {
                final pl = lib.playlists[i];
                return ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.queue_music)),
                  title: Text(pl.name),
                  subtitle: Text('${pl.trackCount} canciones'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => PlaylistDetailScreen(playlistId: pl.id)),
                  ),
                );
              },
            ),
    );
  }
}

class PlaylistDetailScreen extends StatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});
  final int playlistId;

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  List<Track>? _tracks;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await context.read<LibraryService>().playlistTracks(widget.playlistId);
    if (mounted) setState(() => _tracks = t);
  }

  Future<void> _save() =>
      context.read<LibraryService>().setPlaylistOrder(widget.playlistId, _tracks!.map((t) => t.id).toList());

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final handler = context.read<MusicHandler>();
    final playlist = lib.playlists.where((p) => p.id == widget.playlistId).firstOrNull;
    final tracks = _tracks;
    if (playlist == null) return const Scaffold();

    return Scaffold(
      appBar: AppBar(
        title: Text(playlist.name),
        actions: [
          IconButton(tooltip: 'Agregar canciones', icon: const Icon(Icons.add), onPressed: _pickTracks),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'rename') {
                final name = await askText(context, title: 'Renombrar', initial: playlist.name);
                if (name != null && name.isNotEmpty) await lib.renamePlaylist(playlist.id, name);
              } else if (v == 'delete') {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Eliminar playlist'),
                    content: Text('Se eliminará "${playlist.name}". Las canciones siguen en tu biblioteca.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Eliminar')),
                    ],
                  ),
                );
                if (ok != true) return;
                await lib.deletePlaylist(playlist.id);
                if (context.mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('Renombrar')),
              PopupMenuItem(value: 'delete', child: Text('Eliminar playlist')),
            ],
          ),
        ],
      ),
      // Mini reproductor tambien aqui (antes no se veia que estaba sonando). SafeArea: deja
      // libre la barra de navegacion de Android, que en Android 15+ se dibuja sobre la app.
      bottomNavigationBar: const SafeArea(top: false, child: MiniPlayer()),
      body: tracks == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Reproducir'),
                          onPressed: tracks.isEmpty ? null : () => handler.playTracks(tracks),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.shuffle),
                          label: const Text('Aleatorio'),
                          onPressed: tracks.isEmpty ? null : () => handler.playTracks(tracks, shuffle: true),
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Arrastra para reordenar · desliza para quitar', style: TextStyle(fontSize: 12)),
                ),
                Expanded(
                  child: ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: tracks.length,
                    onReorderItem: (from, to) {
                      setState(() {
                        tracks.insert(to, tracks.removeAt(from));
                      });
                      _save();
                    },
                    itemBuilder: (_, i) {
                      final t = tracks[i];
                      return Dismissible(
                        key: ValueKey('${t.id}-$i'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          color: Colors.red.shade900,
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 24),
                          child: const Icon(Icons.remove_circle_outline),
                        ),
                        onDismissed: (_) {
                          setState(() => tracks.removeAt(i));
                          _save();
                        },
                        child: TrackTile(
                          track: t,
                          showMenu: false,
                          onTap: () => handler.playTracks(tracks, startIndex: i),
                          trailingExtra: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _pickTracks() async {
    final lib = context.read<LibraryService>();
    final all = lib.sorted(LibrarySort.title);
    final selected = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: const Text('Agregar canciones'),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: ListView.builder(
              itemCount: all.length,
              itemBuilder: (_, i) => CheckboxListTile(
                value: selected.contains(all[i].id),
                title: Text(all[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(all[i].artistOrUnknown, maxLines: 1),
                onChanged: (v) => setLocal(() => v == true ? selected.add(all[i].id) : selected.remove(all[i].id)),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('Agregar (${selected.length})')),
          ],
        ),
      ),
    );
    if (ok == true && selected.isNotEmpty) {
      // Respeta el orden de la lista mostrada.
      await lib.addToPlaylist(widget.playlistId, all.where((t) => selected.contains(t.id)).map((t) => t.id).toList());
      await _load();
    }
  }
}
