import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'services/library.dart';
import 'services/store.dart';
import 'services/viewer_window.dart';
import 'state.dart';
import 'ui/home_page.dart';
import 'ui/viewer_page.dart';
import 'util.dart';
import 'widgets/app_scope.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 400 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 2000;

  // "Birlikte Aç" / sürükle-bırak ile verilen dosya.
  String? openFile;
  for (final a in args) {
    if (kindOfPath(a) != null && File(a).existsSync()) {
      openFile = a;
      break;
    }
  }

  final store = await Store.load();
  final state = AppState(store);

  if (ViewerWindow.supported) {
    await ViewerWindow.init();
    if (openFile != null) {
      await ViewerWindow.startStandalone(store.settings.viewerBg);
    } else {
      await ViewerWindow.startNormal();
    }
  }

  runApp(PikselhaneApp(state: state, openFile: openFile));
}

class PikselhaneApp extends StatefulWidget {
  final AppState state;
  final String? openFile;
  const PikselhaneApp({super.key, required this.state, this.openFile});

  @override
  State<PikselhaneApp> createState() => _PikselhaneAppState();
}

class _PikselhaneAppState extends State<PikselhaneApp> {
  late String? _standalone = widget.openFile;

  @override
  void initState() {
    super.initState();
    if (_standalone == null) widget.state.rescan();
  }

  ThemeData _theme(Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2F80ED), brightness: b);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      visualDensity: isDesktop ? VisualDensity.compact : VisualDensity.standard,
      tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 500)),
    );
  }

  Future<void> _openLibrary() async {
    final file = _standalone;
    await ViewerWindow.leaveStandalone();
    setState(() => _standalone = null);
    if (file != null) {
      await widget.state.addFolder(p.dirname(file));
    } else {
      await widget.state.rescan();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) {
          final s = widget.state.settings;
          final standalone = _standalone;
          return MaterialApp(
            title: 'Pikselhane',
            debugShowCheckedModeBanner: false,
            theme: _theme(Brightness.light),
            darkTheme: _theme(Brightness.dark),
            themeMode: s.dark ? ThemeMode.dark : ThemeMode.light,
            home: standalone != null
                ? _StandaloneViewer(file: standalone, onOpenLibrary: _openLibrary)
                : const HomePage(),
          );
        },
      ),
    );
  }
}

/// Windows'ta bir resme çift tıklayınca açılan Picasa tarzı şeffaf görüntüleyici.
class _StandaloneViewer extends StatefulWidget {
  final String file;
  final VoidCallback onOpenLibrary;
  const _StandaloneViewer({required this.file, required this.onOpenLibrary});

  @override
  State<_StandaloneViewer> createState() => _StandaloneViewerState();
}

class _StandaloneViewerState extends State<_StandaloneViewer> {
  late final List<MediaItem> items = LibraryService.siblingsOf(widget.file);

  @override
  Widget build(BuildContext context) {
    var i = items.indexWhere((m) => p.equals(m.id, widget.file));
    if (i < 0) i = 0;
    return ViewerPage(items: items, initial: i, standalone: true, onOpenLibrary: widget.onOpenLibrary);
  }
}
