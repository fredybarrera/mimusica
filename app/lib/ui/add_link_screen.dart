import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/downloads.dart';
import 'link_flow.dart';

class AddLinkScreen extends StatefulWidget {
  const AddLinkScreen({super.key});

  @override
  State<AddLinkScreen> createState() => _AddLinkScreenState();
}

class _AddLinkScreenState extends State<AddLinkScreen> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) _ctrl.text = data!.text!.trim();
  }

  void _submit() {
    final url = DownloadManager.extractUrl(_ctrl.text);
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pega un link válido (https://...)')));
      return;
    }
    _ctrl.clear();
    FocusScope.of(context).unfocus();
    submitLink(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final dm = context.watch<DownloadManager>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Agregar desde un link'),
        actions: [
          if (dm.tasks.any((t) => t.finished) || dm.batches.any((b) => b.finished))
            TextButton(onPressed: dm.clearFinished, child: const Text('Limpiar')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _ctrl,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: 'Link de un video, audio o playlist',
              hintText: 'https://www.youtube.com/watch?v=...',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(tooltip: 'Pegar', icon: const Icon(Icons.content_paste), onPressed: _paste),
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.download),
            label: const Text('Obtener audio'),
            onPressed: _submit,
          ),
          const SizedBox(height: 8),
          Text(
            'Tip: en YouTube toca Compartir → MiMusica (funciona con videos y playlists). '
            'El audio se extrae en el teléfono; el servidor del PC es opcional (Ajustes).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          for (final b in dm.batches)
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: ListTile(
                leading: Icon(b.finished ? Icons.playlist_add_check : Icons.queue_music),
                title: Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: b.total == 0 ? 1 : b.processed / b.total),
                    const SizedBox(height: 6),
                    Text([
                      '${b.processed} de ${b.total}',
                      if (b.existing > 0) '${b.existing} ya estaban',
                      if (b.failed > 0) '${b.failed} con error',
                    ].join(' · ')),
                  ],
                ),
              ),
            ),
          for (final t in dm.tasks)
            Card(
              child: ListTile(
                leading: switch (t.state) {
                  DownloadState.done => const Icon(Icons.check_circle, color: Colors.green),
                  DownloadState.existing => const Icon(Icons.library_music, color: Colors.grey),
                  DownloadState.error => const Icon(Icons.error, color: Colors.redAccent),
                  _ => const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                },
                title: Text(t.title ?? t.url, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(t.label),
              ),
            ),
        ],
      ),
    );
  }
}
