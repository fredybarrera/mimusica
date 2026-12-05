import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/backend_client.dart';
import '../data/downloads.dart';
import '../models.dart';

/// Punto de entrada unico para un link (compartido o pegado).
/// Si parece una playlist, la lee, muestra un resumen y pide confirmacion.
Future<void> submitLink(BuildContext context, String url) async {
  final dm = context.read<DownloadManager>();
  if (!DownloadManager.looksLikePlaylist(url)) {
    unawaited(dm.add(url));
    return;
  }

  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 20),
          Expanded(child: Text('Leyendo playlist…')),
        ],
      ),
    ),
  ));

  PlaylistInfo? info;
  String? error;
  try {
    info = await dm.expand(url);
  } on TimeoutException {
    error = 'El servidor no respondió a tiempo';
  } catch (e) {
    error = e.toString();
  }
  navigator.pop();

  if (error != null) {
    messenger.showSnackBar(SnackBar(content: Text('No se pudo leer la playlist: $error')));
    return;
  }
  if (info == null || !info.isPlaylist) {
    // Era un video (p. ej. watch?v=...&list=...): se descarga solo ese.
    unawaited(dm.add(url));
    return;
  }
  if (info.entries.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('La playlist no tiene canciones disponibles')));
    return;
  }
  if (!context.mounted) return;

  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => _ConfirmPlaylistDialog(info: info!, existing: dm.countExisting(info)),
  );
  if (ok == true) {
    unawaited(dm.addPlaylist(info));
    messenger.showSnackBar(SnackBar(content: Text('Descargando "${info.title}"')));
  }
}

class _ConfirmPlaylistDialog extends StatelessWidget {
  const _ConfirmPlaylistDialog({required this.info, required this.existing});
  final PlaylistInfo info;
  final int existing;

  @override
  Widget build(BuildContext context) {
    final n = info.entries.length;
    final toDownload = n - existing;
    // AAC ~128 kbps = ~16 KB/s. Si no hay duracion, ~4 MB por cancion.
    final seconds = info.entries.fold<num>(0, (sum, e) => sum + (e.duration ?? 240));
    final mb = (seconds * 16 / 1024 * (toDownload / n)).round();
    final totalDuration = Duration(seconds: seconds.round());

    return AlertDialog(
      title: Text(info.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$n canciones · ${formatDuration(totalDuration)}'),
          const SizedBox(height: 8),
          if (existing > 0) Text('$existing ya están en tu biblioteca (no se vuelven a descargar).'),
          Text('Se descargarán $toDownload (~$mb MB).'),
          if (info.unavailable > 0) Text('${info.unavailable} no disponibles (privadas o eliminadas) se omitirán.'),
          if (info.truncated)
            Text('La playlist supera el límite de ${info.maxItems} canciones: se tomarán las primeras ${info.maxItems}.'),
          const SizedBox(height: 8),
          Text('Se agregarán, en el mismo orden, a la playlist "${info.title}" de MiMusica.'),
          const SizedBox(height: 8),
          Text(
            'Mantén la app abierta mientras descarga.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(toDownload > 0 ? 'Descargar $toDownload' : 'Crear playlist'),
        ),
      ],
    );
  }
}
