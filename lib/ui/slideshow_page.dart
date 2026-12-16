import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/library.dart';
import '../services/viewer_window.dart';
import '../util.dart';
import '../widgets/app_scope.dart';
import '../widgets/edited_image.dart';

/// Ken Burns efektli (yavaş yakınlaşma/kayma) slayt gösterisi.
class SlideshowPage extends StatefulWidget {
  final List<MediaItem> items;
  final int initial;
  const SlideshowPage({super.key, required this.items, this.initial = 0});

  @override
  State<SlideshowPage> createState() => _SlideshowPageState();
}

class _SlideshowPageState extends State<SlideshowPage> {
  late int index = widget.initial;
  Timer? _timer;
  bool _paused = false;
  bool _ui = false;
  Timer? _uiTimer;
  final _focus = FocusNode();
  final _rnd = math.Random();
  final Map<String, String?> _paths = {};
  late Alignment _from, _to;

  @override
  void initState() {
    super.initState();
    if (isDesktop) ViewerWindow.enter(AppScope.read(context).settings.viewerBg);
    _newMotion();
    _resolve(index);
    _resolve(index + 1);
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _uiTimer?.cancel();
    _focus.dispose();
    if (isDesktop) ViewerWindow.exit();
    super.dispose();
  }

  Future<void> _resolve(int i) async {
    if (widget.items.isEmpty) return;
    final m = widget.items[i % widget.items.length];
    if (_paths.containsKey(m.id)) return;
    _paths[m.id] = null;
    final p = await m.resolvePath();
    if (!mounted) return;
    setState(() => _paths[m.id] = p);
    if (p != null) {
      precacheImage(ResizeImage(FileImage(File(p)), width: 3000, height: 3000, policy: ResizeImagePolicy.fit), context);
    }
  }

  void _newMotion() {
    Alignment r() => Alignment(_rnd.nextDouble() * 2 - 1, _rnd.nextDouble() * 2 - 1);
    _from = r();
    _to = r();
  }

  void _schedule() {
    _timer?.cancel();
    if (_paused) return;
    final secs = AppScope.read(context).settings.slideSeconds;
    _timer = Timer(Duration(seconds: secs), () => _step(1));
  }

  void _step(int d) {
    if (widget.items.isEmpty) return;
    setState(() {
      index = (index + d) % widget.items.length;
      if (index < 0) index += widget.items.length;
      _newMotion();
    });
    _resolve(index + 1);
    _schedule();
  }

  void _showUi() {
    setState(() => _ui = true);
    _uiTimer?.cancel();
    _uiTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _ui = false);
    });
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _step(1);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _step(-1);
    } else if (k == LogicalKeyboardKey.space) {
      setState(() => _paused = !_paused);
      _schedule();
      _showUi();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final s = st.settings;
    final m = widget.items[index];
    final path = _paths[m.id];
    final bg = !isDesktop || s.viewerBg == 'black' ? Colors.black : Colors.black.withOpacity(math.max(s.dim, 0.85));

    Widget slide = path == null
        ? const SizedBox.expand()
        : EditedImage(
            key: ValueKey(m.id),
            provider: ResizeImage(FileImage(File(path)), width: 3000, height: 3000, policy: ResizeImagePolicy.fit),
            edits: st.edits(m),
            effects: true,
            quality: FilterQuality.high,
          );
    if (s.kenBurns && path != null) {
      slide = TweenAnimationBuilder<double>(
        key: ValueKey('kb${m.id}$index'),
        tween: Tween(begin: 0, end: 1),
        duration: Duration(seconds: s.slideSeconds + 1),
        builder: (ctx, t, child) => Transform.scale(
          scale: 1.0 + 0.12 * t,
          alignment: Alignment.lerp(_from, _to, t)!,
          child: child,
        ),
        child: slide,
      );
    }

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        onHover: (_) => _showUi(),
        child: GestureDetector(
          onTap: _showUi,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Container(
              color: bg,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRect(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 900),
                        child: KeyedSubtree(key: ValueKey('s$index'), child: Padding(padding: const EdgeInsets.all(24), child: slide)),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 24,
                    child: IgnorePointer(
                      ignoring: !_ui,
                      child: AnimatedOpacity(
                        opacity: _ui ? 1 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(30)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                  onPressed: () => _step(-1),
                                  icon: const Icon(Icons.skip_previous, color: Colors.white)),
                              IconButton(
                                onPressed: () {
                                  setState(() => _paused = !_paused);
                                  _schedule();
                                },
                                icon: Icon(_paused ? Icons.play_arrow : Icons.pause, color: Colors.white),
                              ),
                              IconButton(
                                  onPressed: () => _step(1), icon: const Icon(Icons.skip_next, color: Colors.white)),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Süreyi kısalt',
                                onPressed: () {
                                  st.updateSettings((x) => x.slideSeconds = math.max(1, x.slideSeconds - 1));
                                  _schedule();
                                },
                                icon: const Icon(Icons.remove, color: Colors.white),
                              ),
                              Text('${s.slideSeconds} sn', style: const TextStyle(color: Colors.white)),
                              IconButton(
                                tooltip: 'Süreyi uzat',
                                onPressed: () {
                                  st.updateSettings((x) => x.slideSeconds = math.min(30, x.slideSeconds + 1));
                                  _schedule();
                                },
                                icon: const Icon(Icons.add, color: Colors.white),
                              ),
                              const SizedBox(width: 8),
                              Text('${index + 1}/${widget.items.length}', style: const TextStyle(color: Colors.white70)),
                              IconButton(
                                onPressed: () => Navigator.of(context).maybePop(),
                                icon: const Icon(Icons.close, color: Colors.white),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
