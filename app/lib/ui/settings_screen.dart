import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/backend_client.dart';
import '../data/backup.dart';
import '../data/library.dart';
import '../data/settings.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url;
  late final TextEditingController _key;
  bool _showKey = false;
  bool _testing = false;
  String? _result;
  Future<int>? _storage;

  @override
  void initState() {
    super.initState();
    final s = context.read<Settings>();
    _url = TextEditingController(text: s.backendUrl);
    _key = TextEditingController(text: s.apiKey);
    _storage = context.read<LibraryService>().storageBytes();
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest() async {
    await context.read<Settings>().save(backendUrl: _url.text, apiKey: _key.text);
    setState(() {
      _testing = true;
      _result = null;
    });
    try {
      final v = await BackendClient(_url.text.trim(), _key.text.trim()).ping();
      _result = 'Conectado. yt-dlp $v';
    } catch (e) {
      _result = 'Error: $e';
    }
    if (mounted) setState(() => _testing = false);
  }

  /// Muestra que titulos cambiarian ("Video Oficial", artista en el titulo...) y los aplica.
  Future<void> _cleanTitles(LibraryService lib) async {
    final changes = lib.pendingTitleCleanups();
    final messenger = ScaffoldMessenger.of(context);
    if (changes.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Los títulos ya están limpios')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Limpiar ${changes.length} ${changes.length == 1 ? 'canción' : 'canciones'}'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: changes.length,
            separatorBuilder: (_, __) => const Divider(height: 16),
            itemBuilder: (_, i) {
              final ch = changes[i];
              final muted = Theme.of(c).textTheme.bodySmall?.copyWith(decoration: TextDecoration.lineThrough);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${ch.before.title} · ${ch.before.artistOrUnknown}', style: muted),
                  const SizedBox(height: 2),
                  Text('${ch.after.title} · ${ch.after.artistOrUnknown}',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Aplicar')),
        ],
      ),
    );
    if (ok != true) return;
    await lib.updateTracks(changes.map((ch) => ch.after));
    messenger.showSnackBar(SnackBar(content: Text('${changes.length} títulos actualizados')));
  }

  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryService>();
    final settings = context.watch<Settings>();
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Extracción de audio', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          SegmentedButton<ExtractionMode>(
            segments: const [
              ButtonSegment(value: ExtractionMode.auto, label: Text('Automático')),
              ButtonSegment(value: ExtractionMode.device, label: Text('Teléfono')),
              ButtonSegment(value: ExtractionMode.server, label: Text('Servidor')),
            ],
            selected: {settings.extractionMode},
            showSelectedIcon: false,
            onSelectionChanged: (s) => settings.setExtractionMode(s.first),
          ),
          const SizedBox(height: 8),
          Text(
            switch (settings.extractionMode) {
              ExtractionMode.auto =>
                'El teléfono extrae el audio por sí solo. Si falla, se intenta con el servidor del PC (si está configurado).',
              ExtractionMode.device => 'Solo el teléfono: no necesita el PC encendido.',
              ExtractionMode.server => 'Solo el servidor del PC (yt-dlp). El PC debe estar encendido.',
            },
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          Text('Servidor del PC (opcional)', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'URL del backend',
              hintText: 'https://mimusica-api.xxxx.eastus.azurecontainerapps.io',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            obscureText: !_showKey,
            decoration: InputDecoration(
              labelText: 'API key',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: _testing
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.wifi_tethering),
            label: const Text('Guardar y probar conexión'),
            onPressed: _testing ? null : _saveAndTest,
          ),
          if (_result != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_result!)),
          const Divider(height: 40),
          Text('Reproducción', style: Theme.of(context).textTheme.titleMedium),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Volumen parejo'),
            subtitle: Text(
              'Iguala el volumen entre canciones (unas vienen más fuertes que otras), sin modificar los archivos.'
              '${settings.normalizeVolume && lib.loudnessPending > 0 ? '\nMidiendo canciones… faltan ${lib.loudnessPending}.' : ''}',
            ),
            value: settings.normalizeVolume,
            onChanged: settings.setNormalizeVolume,
          ),
          const Divider(height: 40),
          Text('Almacenamiento', style: Theme.of(context).textTheme.titleMedium),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.sd_storage_outlined),
            title: Text('${lib.tracks.length} canciones'),
            subtitle: FutureBuilder<int>(
              future: _storage,
              builder: (_, s) => Text(s.hasData ? '${(s.data! / (1024 * 1024)).toStringAsFixed(1)} MB usados' : '...'),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _storage = lib.storageBytes()),
            ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.auto_fix_high),
            label: const Text('Limpiar títulos'),
            onPressed: () => _cleanTitles(lib),
          ),
          const Divider(height: 40),
          const _BackupSection(),
          const Divider(height: 40),
          const Text(
            'La música se guarda dentro de la app y se reproduce sin conexión. '
            'Internet solo se usa para obtener audio desde links.',
          ),
        ],
      ),
    );
  }
}

class _BackupSection extends StatelessWidget {
  const _BackupSection();

  @override
  Widget build(BuildContext context) {
    final backup = context.watch<BackupService>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Respaldo', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Guarda tu música, playlists y ajustes en un archivo .zip, en Google Drive o en una carpeta '
          'del teléfono. Si reinstalas la app o cambias de teléfono, restáuralo desde aquí.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (backup.busy) ...[
          Text(backup.busyLabel!),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: backup.progress),
          const SizedBox(height: 4),
          Text(
            backup.bytesTotal > 0
                ? '${formatBytes(backup.bytesDone)} de ${formatBytes(backup.bytesTotal)} · mantén la app abierta'
                : '${formatBytes(backup.bytesDone)} · mantén la app abierta',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ] else
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Exportar'),
                  onPressed: () => _export(context),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.settings_backup_restore),
                  label: const Text('Restaurar'),
                  onPressed: () => _restore(context),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _export(BuildContext context) async {
    final backup = context.read<BackupService>();
    final lib = context.read<LibraryService>();
    final messenger = ScaffoldMessenger.of(context);
    final size = await lib.storageBytes();
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Exportar respaldo'),
        content: Text(
          '${lib.tracks.length} canciones y ${lib.playlists.length} playlists (~${formatBytes(size)}).\n\n'
          'En la siguiente pantalla elige dónde guardarlo: Google Drive, Descargas, una tarjeta SD…\n\n'
          'El respaldo incluye la URL y la API key del servidor.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Elegir destino')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final saved = await backup.export();
      if (saved) messenger.showSnackBar(const SnackBar(content: Text('Respaldo guardado')));
    } on PlatformException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo crear el respaldo: ${e.message}')));
    }
  }

  Future<void> _restore(BuildContext context) async {
    final backup = context.read<BackupService>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restaurar respaldo'),
        content: const Text(
          'Se agregarán las canciones y playlists del respaldo a tu biblioteca. '
          'No se borra nada y las canciones que ya tienes no se duplican.\n\n'
          'Necesitas espacio libre similar al tamaño del respaldo.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Elegir archivo')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final s = await backup.restore();
      if (s == null || !context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Respaldo restaurado'),
          content: Text([
            '${s.added} canciones agregadas',
            if (s.existing > 0) '${s.existing} ya estaban en tu biblioteca',
            if (s.missing > 0) '${s.missing} no se pudieron recuperar',
            '${s.playlistsCreated} playlists creadas',
            if (s.playlistsMerged > 0) '${s.playlistsMerged} playlists actualizadas',
          ].join('\n')),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Listo'))],
        ),
      );
    } on PlatformException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo restaurar: ${e.message}')));
    } on FormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}
