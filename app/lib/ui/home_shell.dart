import 'dart:async';

import 'package:flutter/material.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../data/downloads.dart';
import 'add_link_screen.dart';
import 'library_screen.dart';
import 'link_flow.dart';
import 'playlists_screen.dart';
import 'settings_screen.dart';
import 'widgets.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _addTab = 2;
  int _tab = 0;
  StreamSubscription<List<SharedMediaFile>>? _shareSub;

  @override
  void initState() {
    super.initState();
    // "Compartir -> MiMusica" desde YouTube u otra app, con la app abierta...
    _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen(_onShared);
    // ...o cuando la app se abre a partir de un "Compartir".
    ReceiveSharingIntent.instance.getInitialMedia().then((files) {
      // Esperar al primer frame: el flujo de playlist muestra dialogos.
      WidgetsBinding.instance.addPostFrameCallback((_) => _onShared(files));
      ReceiveSharingIntent.instance.reset();
    });
  }

  void _onShared(List<SharedMediaFile> files) {
    if (!mounted) return;
    for (final f in files) {
      final url = DownloadManager.extractUrl(f.path);
      if (url == null) continue;
      setState(() => _tab = _addTab);
      submitLink(context, url);
    }
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: const [LibraryScreen(), PlaylistsScreen(), AddLinkScreen(), SettingsScreen()],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music), label: 'Biblioteca'),
              NavigationDestination(icon: Icon(Icons.queue_music_outlined), selectedIcon: Icon(Icons.queue_music), label: 'Playlists'),
              NavigationDestination(icon: Icon(Icons.add_link), label: 'Agregar'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Ajustes'),
            ],
          ),
        ],
      ),
    );
  }
}
