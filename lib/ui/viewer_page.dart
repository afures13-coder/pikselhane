import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:exif/exif.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:video_player/video_player.dart';

import '../services/file_image.dart';
import '../services/image_ops.dart';
import '../services/library.dart';
import '../services/viewer_window.dart';
import '../services/win_shell.dart';
import '../state.dart';
import '../util.dart';
import '../widgets/app_scope.dart';
import '../widgets/edited_image.dart';
import 'editor_page.dart';
import 'slideshow_page.dart';

/// Picasa Fotoğraf Görüntüleyici benzeri tam ekran, şeffaf arka planlı görüntüleyici.
class ViewerPage extends StatefulWidget {
  final List<MediaItem> items;
  final int initial;
  final bool standalone;
  final VoidCallback? onOpenLibrary;

  const ViewerPage({super.key, required this.items, this.initial = 0, this.standalone = false, this.onOpenLibrary});

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  late final List<MediaItem> items = List.of(widget.items);
  late final PageController _pc = PageController(initialPage: widget.initial);
  late int index = widget.initial.clamp(0, items.isEmpty ? 0 : items.length - 1).toInt();
  final _focus = FocusNode();
  final _strip = ScrollController();
  bool _ui = true;
  bool _info = false;
  bool _closing = false;
  bool _zoomed = false;
  int _pointers = 0;

  bool get _lockPaging => _zoomed || _pointers >= 2 || (items.isNotEmpty && current.isPdf);

  @override
  void initState() {
    super.initState();
    if (isDesktop && !widget.standalone) {
      ViewerWindow.enter(AppScope.read(context).settings.viewerBg);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollStrip());
  }

  @override
  void dispose() {
    if (isDesktop && !widget.standalone) ViewerWindow.exit();
    _pc.dispose();
    _focus.dispose();
    _strip.dispose();
    super.dispose();
  }

  MediaItem get current => items[index];

  void _close() {
    if (_closing) return;
    _closing = true;
    if (widget.standalone) {
      ViewerWindow.close();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _go(int i) {
    if (items.isEmpty) return;
    final n = i.clamp(0, items.length - 1).toInt();
    if (n == index) return;
    if (isDesktop) {
      _pc.jumpToPage(n);
    } else {
      _pc.animateToPage(n, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  void _scrollStrip() {
    if (!_strip.hasClients) return;
    const w = 70.0;
    final target = (index * w) - (_strip.position.viewportDimension / 2) + w / 2;
    _strip.animateTo(target.clamp(0.0, _strip.position.maxScrollExtent).toDouble(),
        duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    final st = AppScope.read(context);
    if (k == LogicalKeyboardKey.escape) {
      if (_info) {
        setState(() => _info = false);
      } else {
        _close();
      }
    } else if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.pageDown) {
      _go(index + 1);
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.pageUp) {
      _go(index - 1);
    } else if (k == LogicalKeyboardKey.home) {
      _go(0);
    } else if (k == LogicalKeyboardKey.end) {
      _go(items.length - 1);
    } else if (k == LogicalKeyboardKey.keyS) {
      st.toggleFavorite(current);
    } else if (k == LogicalKeyboardKey.keyR) {
      st.rotate([current], 1);
    } else if (k == LogicalKeyboardKey.keyL) {
      st.rotate([current], -1);
    } else if (k == LogicalKeyboardKey.keyI) {
      setState(() => _info = !_info);
    } else if (k == LogicalKeyboardKey.keyE) {
      _edit();
    } else if (k == LogicalKeyboardKey.f5) {
      _slideshow();
    } else if (k == LogicalKeyboardKey.delete) {
      _delete();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _edit() async {
    if (!current.isImage) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorPage(item: current)));
    _focus.requestFocus();
  }

  Future<void> _slideshow() async {
    final imgs = items.where((m) => m.isImage).toList();
    if (imgs.isEmpty) return;
    final start = imgs.indexOf(current);
    await Navigator.of(context).push(instantRoute(SlideshowPage(items: imgs, initial: start < 0 ? 0 : start)));
    _focus.requestFocus();
  }

  Future<void> _delete() async {
    final st = AppScope.read(context);
    final m = current;
    final ok = await confirm(
      context,
      'Silinsin mi?',
      isDesktop
          ? '"${m.name}" Geri Dönüşüm Kutusu\'na taşınacak.'
          : '"${m.name}" cihazdan silinecek.',
      ok: 'Sil',
      danger: true,
    );
    if (!ok || !mounted) return;
    bool done;
    if (widget.standalone) {
      done = WinShell.recycle(m.id);
    } else {
      done = await st.deleteItems([m]) > 0;
    }
    if (!mounted) return;
    if (!done) {
      toast(context, 'Silinemedi.');
      return;
    }
    setState(() {
      items.removeAt(index);
      if (index >= items.length) index = items.length - 1;
    });
    if (items.isEmpty) _close();
  }

  Future<void> _wallpaper() async {
    final st = AppScope.read(context);
    final m = current;
    final path = await m.resolvePath();
    if (path == null) return;
    var target = path;
    final e = st.edits(m);
    if (e != null || m.isTiff) {
      final bytes = await renderEdited(path, e);
      final dir = await Directory.systemTemp.createTemp('pikselhane');
      target = '${dir.path}${Platform.pathSeparator}arka_plan.jpg';
      await File(target).writeAsBytes(bytes);
    }
    final ok = WinShell.setWallpaper(target);
    if (mounted) toast(context, ok ? 'Masaüstü arka planı ayarlandı.' : 'Arka plan ayarlanamadı.');
  }

  Color _bgColor(AppState st) {
    if (!isDesktop) return Colors.black;
    switch (st.settings.viewerBg) {
      case 'black':
        return Colors.black;
      case 'acrylic':
        return Colors.black.withOpacity(st.settings.dim * 0.55);
      default:
        return Colors.black.withOpacity(st.settings.dim);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    if (items.isEmpty) return const Scaffold(backgroundColor: Colors.transparent);
    final m = current;
    final mt = st.meta(m);
    final wide = MediaQuery.of(context).size.width > 700;

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            // Arka plan: şeffaf masaüstü (Windows) ya da bulanık görüntü (Android).
            Positioned.fill(
              child: isDesktop
                  ? AnimatedContainer(duration: const Duration(milliseconds: 250), color: _bgColor(st))
                  : _BlurBackdrop(item: m),
            ),
            // Fotoğraflar
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _focus.requestFocus();
                  isDesktop ? _close() : setState(() => _ui = !_ui);
                },
                child: Listener(
                  onPointerDown: (_) => setState(() => _pointers++),
                  onPointerUp: (_) => setState(() => _pointers = (_pointers - 1).clamp(0, 10).toInt()),
                  onPointerCancel: (_) => setState(() => _pointers = (_pointers - 1).clamp(0, 10).toInt()),
                  child: PageView.builder(
                  controller: _pc,
                  physics: _lockPaging ? const NeverScrollableScrollPhysics() : null,
                  itemCount: items.length,
                  onPageChanged: (i) {
                    setState(() {
                      index = i;
                      _zoomed = false;
                    });
                    _scrollStrip();
                  },
                  itemBuilder: (ctx, i) {
                    final it = items[i];
                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                          wide ? 40 : 0, wide ? 56 : 0, (wide ? 40 : 0) + (_info ? 300 : 0), wide ? 150 : 0),
                      child: it.isVideo
                          ? _VideoView(item: it, active: i == index)
                          : it.isPdf
                              ? _PdfView(item: it)
                              : _PhotoView(
                                  item: it,
                                  onTap: () {
                                    _focus.requestFocus();
                                    setState(() => _ui = !_ui);
                                  },
                                  onZoom: (z) {
                                    if (i == index && z != _zoomed) setState(() => _zoomed = z);
                                  },
                                ),
                    );
                  },
                ),
                ),
              ),
            ),
            // Üst bar
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _fade(_TopBar(
                title: m.name,
                subtitle: '${index + 1} / ${items.length}   ·   ${fmtDateTime(m.date)}',
                onClose: _close,
                standalone: widget.standalone,
                onOpenLibrary: widget.onOpenLibrary,
              )),
            ),
            // Alt bölüm: açıklama, film şeridi, araç çubuğu
            Positioned(
              left: 0,
              right: _info ? 300 : 0,
              bottom: 0,
              child: _fade(Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!widget.standalone)
                    _CaptionField(
                      key: ValueKey(m.id),
                      initial: mt.caption,
                      onSubmit: (v) => st.setCaption(m, v),
                      onDone: () => _focus.requestFocus(),
                    ),
                  if (wide && st.settings.filmstrip && items.length > 1)
                    SizedBox(
                      height: 62,
                      child: ListView.builder(
                        controller: _strip,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: items.length,
                        itemExtent: 70,
                        itemBuilder: (ctx, i) => GestureDetector(
                          onTap: () => _go(i),
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                            decoration: BoxDecoration(
                              border: Border.all(
                                  color: i == index ? Colors.white : Colors.white24, width: i == index ? 2 : 1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Opacity(
                              opacity: i == index ? 1 : 0.65,
                              child: MediaThumb(item: items[i], edits: st.edits(items[i]), size: 64),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  _Toolbar(children: [
                    _tb(Icons.chevron_left, 'Önceki (←)', () => _go(index - 1)),
                    _tb(Icons.chevron_right, 'Sonraki (→)', () => _go(index + 1)),
                    const _Sep(),
                    if (m.isImage) ...[
                      _tb(Icons.rotate_left, 'Sola döndür (L)', () => st.rotate([m], -1)),
                      _tb(Icons.rotate_right, 'Sağa döndür (R)', () => st.rotate([m], 1)),
                    ],
                    if (!widget.standalone)
                      _tb(mt.favorite ? Icons.star : Icons.star_border, 'Yıldızla (S)', () => st.toggleFavorite(m),
                          color: mt.favorite ? Colors.amber : null),
                    if (m.isImage && !widget.standalone) _tb(Icons.auto_fix_high, 'Düzenle (E)', _edit),
                    if (!m.isPdf) _tb(Icons.slideshow, 'Slayt gösterisi (F5)', _slideshow),
                    const _Sep(),
                    _tb(Icons.info_outline, 'Bilgi (I)', () => setState(() => _info = !_info),
                        color: _info ? Colors.lightBlueAccent : null),
                    if (WinShell.supported && m.isImage) _tb(Icons.wallpaper, 'Masaüstü arka planı yap', _wallpaper),
                    if (WinShell.supported) _tb(Icons.folder_open, 'Klasörde göster', () => WinShell.showInExplorer(m.id)),
                    _tb(Icons.delete_outline, 'Sil (Del)', _delete),
                  ]),
                  const SizedBox(height: 14),
                ],
              )),
            ),
            if (_info)
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: 300,
                child: _InfoPanel(key: ValueKey('info${m.id}'), item: m, onClose: () => setState(() => _info = false)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _fade(Widget child) => IgnorePointer(
        ignoring: !_ui,
        child: AnimatedOpacity(opacity: _ui ? 1 : 0, duration: const Duration(milliseconds: 200), child: child),
      );

  Widget _tb(IconData icon, String tip, VoidCallback onTap, {Color? color}) => IconButton(
        tooltip: tip,
        onPressed: onTap,
        icon: Icon(icon, color: color ?? Colors.white),
      );
}

class _Sep extends StatelessWidget {
  const _Sep();
  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 24, margin: const EdgeInsets.symmetric(horizontal: 4), color: Colors.white24);
}

class _Toolbar extends StatelessWidget {
  final List<Widget> children;
  const _Toolbar({required this.children});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(30),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.45),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white12),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final String title, subtitle;
  final VoidCallback onClose;
  final bool standalone;
  final VoidCallback? onOpenLibrary;
  const _TopBar(
      {required this.title, required this.subtitle, required this.onClose, required this.standalone, this.onOpenLibrary});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 8, 8, 8),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x99000000), Color(0x00000000)],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
          ),
          if (standalone && onOpenLibrary != null)
            TextButton.icon(
              onPressed: onOpenLibrary,
              icon: const Icon(Icons.photo_library_outlined, color: Colors.white),
              label: const Text('Pikselhane\'de aç', style: TextStyle(color: Colors.white)),
            ),
          IconButton(
            tooltip: 'Kapat (Esc)',
            onPressed: onClose,
            icon: const Icon(Icons.close, color: Colors.white, size: 28),
          ),
        ],
      ),
    );
  }
}

class _CaptionField extends StatefulWidget {
  final String initial;
  final ValueChanged<String> onSubmit;
  final VoidCallback onDone;
  const _CaptionField({super.key, required this.initial, required this.onSubmit, required this.onDone});

  @override
  State<_CaptionField> createState() => _CaptionFieldState();
}

class _CaptionFieldState extends State<_CaptionField> {
  late final TextEditingController c = TextEditingController(text: widget.initial);
  final f = FocusNode();

  @override
  void initState() {
    super.initState();
    f.addListener(() {
      if (!f.hasFocus && c.text != widget.initial) widget.onSubmit(c.text);
    });
  }

  @override
  void dispose() {
    c.dispose();
    f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 520,
      child: TextField(
        controller: c,
        focusNode: f,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 15, shadows: [Shadow(blurRadius: 4)]),
        cursorColor: Colors.white,
        decoration: const InputDecoration(
          border: InputBorder.none,
          hintText: 'Açıklama eklemek için tıklayın',
          hintStyle: TextStyle(color: Colors.white54, fontStyle: FontStyle.italic),
          isDense: true,
        ),
        onSubmitted: (v) {
          widget.onSubmit(v);
          widget.onDone();
        },
      ),
    );
  }
}

class _BlurBackdrop extends StatelessWidget {
  final MediaItem item;
  const _BlurBackdrop({required this.item});

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
        child: MediaThumb(item: item, size: 120),
      ),
      Container(color: Colors.black.withOpacity(0.55)),
    ]);
  }
}

class _PhotoView extends StatefulWidget {
  final MediaItem item;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoom;
  const _PhotoView({required this.item, required this.onTap, required this.onZoom});

  @override
  State<_PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<_PhotoView> {
  final _tc = TransformationController();
  late final Future<String?> _path = widget.item.resolvePath();
  TapDownDetails? _dt;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      final z = _tc.value.getMaxScaleOnAxis() > 1.02;
      if (z != _zoomed) {
        setState(() => _zoomed = z);
        widget.onZoom(z);
      }
    });
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    if (_tc.value.getMaxScaleOnAxis() > 1.05) {
      _tc.value = Matrix4.identity();
    } else {
      final p = _dt?.localPosition ?? Offset.zero;
      _tc.value = Matrix4.identity()
        ..translate(-p.dx * 1.5, -p.dy * 1.5)
        ..scale(2.5);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    return FutureBuilder<String?>(
      future: _path,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator(color: Colors.white54));
        }
        final path = snap.data;
        if (path == null) return const BrokenImage();
        return InteractiveViewer(
          transformationController: _tc,
          minScale: 1,
          maxScale: 12,
          // Yakınlaştırılmamışken tek parmak kaydırma sayfa değiştirir;
          // iki parmakla sıkıştırma her zaman yakınlaştırır.
          panEnabled: _zoomed || isDesktop,
          child: Center(
            child: GestureDetector(
              onTap: widget.onTap,
              onDoubleTapDown: (d) => _dt = d,
              onDoubleTap: _toggleZoom,
              child: Container(
                decoration: const BoxDecoration(boxShadow: [
                  BoxShadow(color: Color(0x88000000), blurRadius: 30, spreadRadius: 2),
                ]),
                child: EditedImage(
                  provider: mediaProvider(path, max: widget.item.isTiff ? 3000 : 4096),
                  edits: st.edits(widget.item),
                  effects: true,
                  quality: FilterQuality.high,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VideoView extends StatefulWidget {
  final MediaItem item;
  final bool active;
  const _VideoView({required this.item, required this.active});

  @override
  State<_VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<_VideoView> {
  VideoPlayerController? _c;
  String? _err;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant _VideoView old) {
    super.didUpdateWidget(old);
    if (widget.active && _c == null) _start();
    if (!widget.active && _c != null) _stop();
  }

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    try {
      final path = await widget.item.resolvePath();
      if (path == null) throw Exception('Dosya bulunamadı');
      final c = VideoPlayerController.file(File(path));
      await c.initialize();
      if (!mounted || !widget.active) {
        await c.dispose();
        return;
      }
      setState(() => _c = c);
      await c.play();
    } catch (e) {
      if (mounted) setState(() => _err = 'Video oynatılamadı: $e');
    } finally {
      _starting = false;
    }
  }

  void _stop() {
    final c = _c;
    _c = null;
    c?.pause();
    c?.dispose();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_err != null) {
      return Center(child: Text(_err!, style: const TextStyle(color: Colors.white70)));
    }
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white54));
    }
    return Center(
      child: GestureDetector(
        onTap: () => c.value.isPlaying ? c.pause() : c.play(),
        child: AspectRatio(
          aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio,
          child: Stack(
            children: [
              Positioned.fill(child: VideoPlayer(c)),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: c,
                  builder: (ctx, v, _) => Container(
                    color: Colors.black45,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(children: [
                      IconButton(
                        icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white),
                        onPressed: () => v.isPlaying ? c.pause() : c.play(),
                      ),
                      Text(fmtDuration(v.position), style: const TextStyle(color: Colors.white, fontSize: 12)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: VideoProgressIndicator(
                          c,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(
                              playedColor: Colors.lightBlueAccent,
                              bufferedColor: Colors.white24,
                              backgroundColor: Colors.white10),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(fmtDuration(v.duration), style: const TextStyle(color: Colors.white, fontSize: 12)),
                      IconButton(
                        icon: Icon(v.volume > 0 ? Icons.volume_up : Icons.volume_off, color: Colors.white),
                        onPressed: () => c.setVolume(v.volume > 0 ? 0 : 1),
                      ),
                    ]),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoPanel extends StatefulWidget {
  final MediaItem item;
  final VoidCallback onClose;
  const _InfoPanel({super.key, required this.item, required this.onClose});

  @override
  State<_InfoPanel> createState() => _InfoPanelState();
}

class _InfoPanelState extends State<_InfoPanel> {
  Map<String, String>? _exif;
  String? _path;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final path = await widget.item.resolvePath();
    final out = <String, String>{};
    if (path != null && widget.item.isImage) {
      try {
        final raf = await File(path).open();
        final len = await raf.length();
        final bytes = await raf.read(len < 512 * 1024 ? len : 512 * 1024);
        await raf.close();
        final data = await readExifFromBytes(bytes);
        const keys = {
          'Image Make': 'Üretici',
          'Image Model': 'Kamera',
          'EXIF LensModel': 'Lens',
          'EXIF DateTimeOriginal': 'Çekim tarihi',
          'EXIF ExposureTime': 'Pozlama',
          'EXIF FNumber': 'Diyafram',
          'EXIF ISOSpeedRatings': 'ISO',
          'EXIF FocalLength': 'Odak uzaklığı',
          'EXIF Flash': 'Flaş',
          'EXIF ExifImageWidth': 'Genişlik',
          'EXIF ExifImageLength': 'Yükseklik',
          'GPS GPSLatitude': 'Enlem',
          'GPS GPSLongitude': 'Boylam',
          'Image Software': 'Yazılım',
        };
        keys.forEach((k, label) {
          final v = data[k];
          if (v != null) out[label] = v.printable;
        });
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _exif = out;
        _path = path;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.item;
    final st = AppScope.of(context);
    final mt = st.meta(m);
    final rows = <MapEntry<String, String>>[
      MapEntry('Dosya', m.name),
      MapEntry('Klasör', m.folder),
      MapEntry('Boyut', fmtSize(m.size)),
      MapEntry('Tarih', fmtDateTime(m.date)),
      MapEntry('Tür', m.isVideo ? 'Video' : (m.isPdf ? 'PDF belgesi' : (m.isTiff ? 'Fotoğraf (TIFF)' : 'Fotoğraf'))),
      if (mt.tags.isNotEmpty) MapEntry('Etiketler', mt.tags.join(', ')),
      if (st.edits(m) != null) const MapEntry('Düzenleme', 'Var (orijinal korunuyor)'),
      ...?_exif?.entries,
    ];
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          color: Colors.black.withOpacity(0.6),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const SizedBox(width: 16),
                  const Expanded(
                      child: Text('Bilgiler',
                          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600))),
                  IconButton(onPressed: widget.onClose, icon: const Icon(Icons.close, color: Colors.white70)),
                ]),
                const Divider(color: Colors.white12, height: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (m.isImage && _path != null) _Histogram(path: _path!),
                      for (final r in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.key, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                              SelectableText(r.value, style: const TextStyle(color: Colors.white, fontSize: 13)),
                            ],
                          ),
                        ),
                      if (_exif == null) const LinearProgressIndicator(),
                      if (_path != null)
                        TextButton.icon(
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _path!));
                            toast(context, 'Dosya yolu kopyalandı');
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Dosya yolunu kopyala'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PdfView extends StatelessWidget {
  final MediaItem item;
  const _PdfView({required this.item});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: item.resolvePath(),
      builder: (context, snap) {
        final path = snap.data;
        if (path == null) {
          return const Center(child: CircularProgressIndicator(color: Colors.white54));
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: PdfViewer.file(
            path,
            params: const PdfViewerParams(backgroundColor: Color(0x66000000)),
          ),
        );
      },
    );
  }
}

/// Picasa'daki gibi histogram (RGB + parlaklık).
class _Histogram extends StatefulWidget {
  final String path;
  const _Histogram({required this.path});
  @override
  State<_Histogram> createState() => _HistogramState();
}

class _HistogramState extends State<_Histogram> {
  late final Future<List<List<int>>> _f = computeHistogram(widget.path);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Histogram', style: TextStyle(color: Colors.white54, fontSize: 11)),
        const SizedBox(height: 6),
        SizedBox(
          height: 90,
          child: FutureBuilder<List<List<int>>>(
            future: _f,
            builder: (ctx, snap) => snap.hasData
                ? CustomPaint(size: Size.infinite, painter: _HistPainter(snap.data!))
                : const Center(child: LinearProgressIndicator()),
          ),
        ),
      ]),
    );
  }
}

class _HistPainter extends CustomPainter {
  final List<List<int>> h;
  _HistPainter(this.h);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x22FFFFFF));
    var maxV = 1;
    for (var c = 0; c < 3; c++) {
      for (var i = 2; i < 254; i++) {
        if (h[c][i] > maxV) maxV = h[c][i];
      }
    }
    const colors = [Color(0x99FF5252), Color(0x9969F0AE), Color(0x99448AFF)];
    for (var c = 0; c < 3; c++) {
      final path = Path()..moveTo(0, size.height);
      for (var i = 0; i < 256; i++) {
        final x = i / 255 * size.width;
        final y = size.height - (h[c][i] / maxV).clamp(0.0, 1.0).toDouble() * size.height;
        path.lineTo(x, y);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()
        ..color = colors[c]
        ..blendMode = BlendMode.plus);
    }
  }

  @override
  bool shouldRepaint(covariant _HistPainter old) => old.h != h;
}
