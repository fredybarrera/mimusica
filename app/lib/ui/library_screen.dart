import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../audio/audio_handler.dart';
import '../data/library.dart';
import '../models.dart';
import 'widgets.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  LibrarySort _sort = LibrarySort.recent;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final handler = context.read<MusicHandler>();
    final tracks = lib.sorted(_sort, query: _query);

    return Scaffold(
      appBar: AppBar(
        title: Text('Biblioteca (${lib.tracks.length})'),
        actions: [
          IconButton(
            tooltip: 'Aleatorio',
            icon: const Icon(Icons.shuffle),
            onPressed: tracks.isEmpty ? null : () => handler.playTracks(tracks, shuffle: true),
          ),
          PopupMenuButton<LibrarySort>(
            tooltip: 'Ordenar',
            icon: const Icon(Icons.sort),
            initialValue: _sort,
            onSelected: (s) => setState(() => _sort = s),
            itemBuilder: (_) => const [
              PopupMenuItem(value: LibrarySort.recent, child: Text('Recientes primero')),
              PopupMenuItem(value: LibrarySort.title, child: Text('Título (A-Z)')),
              PopupMenuItem(value: LibrarySort.artist, child: Text('Artista (A-Z)')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.file_upload_outlined),
        label: const Text('Importar'),
        onPressed: () async {
          final n = await lib.importFromDevice();
          if (context.mounted && n > 0) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n canciones importadas')));
          }
        },
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar canción, artista o álbum',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: tracks.isEmpty
                ? _EmptyLibrary(searching: _query.isNotEmpty)
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: tracks.length,
                    itemBuilder: (_, i) => TrackTile(
                      track: tracks[i],
                      onTap: () => handler.playTracks(tracks, startIndex: i),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary({required this.searching});
  final bool searching;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          searching
              ? 'Sin resultados'
              : 'Tu biblioteca está vacía.\n\nImporta archivos del teléfono, o comparte un link '
                  'desde YouTube hacia MiMusica (o pégalo en la pestaña Agregar).',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
