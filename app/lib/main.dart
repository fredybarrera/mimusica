import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'audio/audio_handler.dart';
import 'data/backup.dart';
import 'data/downloads.dart';
import 'data/library.dart';
import 'data/settings.dart';
import 'ui/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = await Settings.load();
  final library = await LibraryService.init();
  final handler = await initAudio(library, settings);
  final downloads = DownloadManager(settings, library);
  final backup = BackupService(library, settings);

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: library),
      ChangeNotifierProvider.value(value: downloads),
      ChangeNotifierProvider.value(value: backup),
      Provider<MusicHandler>.value(value: handler),
    ],
    child: const MiMusicaApp(),
  ));
}

class MiMusicaApp extends StatelessWidget {
  const MiMusicaApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Tema oscuro con controles grandes: pensado para usar en el auto.
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFFFA000), brightness: Brightness.dark);
    return MaterialApp(
      title: 'MiMusica',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        listTileTheme: const ListTileThemeData(minVerticalPadding: 10),
      ),
      home: const HomeShell(),
    );
  }
}
