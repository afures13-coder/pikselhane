import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../services/library.dart';
import '../services/output.dart';
import '../widgets/app_scope.dart';
import '../widgets/edited_image.dart';

/// Picasa Kolaj benzeri: Izgara, Fotoğraf Yığını ve Mozaik düzenleri.
class CollagePage extends StatefulWidget {
  final List<MediaItem> items;
  const CollagePage({super.key, required this.items});

  @override
  State<CollagePage> createState() => _CollagePageState();
}

class _CollagePageState extends State<CollagePage> {
  final _key = GlobalKey();
  String _layout = 'grid';
  Color _bg = Colors.white;
  double _gap = 12;
  int _seed = 1;
  Size _canvas = const Size(1920, 1080);
  final Map<String, String?> _paths = {};
  bool _busy = false;

  static const _sizes = <String, Size>{
    'Yatay 16:9': Size(1920, 1080),
    'Kare': Size(1600, 1600),
    'Dikey (A4)': Size(1240, 1754),
    'Hikâye 9:16': Size(1080, 1920),
  };

  static const _colors = <Color>[
    Colors.white,
    Color(0xFFF5EFE0),
    Colors.black,
    Color(0xFF263238),
    Color(0xFF8D6E63),
    Color(0xFF1565C0),
  ];

  List<MediaItem> get _imgs => widget.items.where((m) => !m.isVideo).take(40).toList();

  @override
  void initState() {
    super.initState();
    for (final m in _imgs) {
      m.resolvePath().then((p) {
        if (mounted) setState(() => _paths[m.id] = p);
      });
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final boundary = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ratio = _canvas.width / boundary.size.width;
      final image = await boundary.toImage(pixelRatio: ratio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final out = await Output.save(data!.buffer.asUint8List(), 'kolaj_${Output.stamp()}.png',
          customDir: AppScope.read(context).settings.exportDir);
      if (mounted) toast(context, 'Kolaj kaydedildi: $out');
    } catch (e) {
      if (mounted) toast(context, 'Kolaj kaydedilemedi: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _photo(MediaItem m, {BoxFit fit = BoxFit.cover}) {
    final p = _paths[m.id];
    if (p == null) return Container(color: Colors.grey.shade300);
    return EditedImage(
      provider: ResizeImage(FileImage(File(p)), width: 1400, height: 1400, policy: ResizeImagePolicy.fit),
      edits: AppScope.read(context).edits(m),
      fit: fit,
      quality: FilterQuality.high,
    );
  }

  Widget _buildCollage(Size s) {
    final imgs = _imgs;
    switch (_layout) {
      case 'pile':
        return _pile(s, imgs);
      case 'mosaic':
        return _mosaic(s, imgs);
      default:
        return _grid(s, imgs);
    }
  }

  Widget _grid(Size s, List<MediaItem> imgs) {
    final n = imgs.length;
    final cols = math.max(1, (math.sqrt(n * s.width / s.height)).round());
    final rows = (n / cols).ceil();
    final cw = (s.width - _gap * (cols + 1)) / cols;
    final ch = (s.height - _gap * (rows + 1)) / rows;
    return Stack(children: [
      for (var i = 0; i < n; i++)
        Positioned(
          left: _gap + (i % cols) * (cw + _gap),
          top: _gap + (i ~/ cols) * (ch + _gap),
          width: cw,
          height: ch,
          child: ClipRect(child: _photo(imgs[i])),
        ),
    ]);
  }

  Widget _mosaic(Size s, List<MediaItem> imgs) {
    // Alanı özyinelemeli olarak ikiye bölerek dengeli bir mozaik oluşturur.
    final rects = <Rect>[];
    final rnd = math.Random(_seed);
    void split(Rect r, int count) {
      if (count <= 1) {
        rects.add(r);
        return;
      }
      final a = (count / 2).floor();
      final ratio = a / count * (0.85 + rnd.nextDouble() * 0.3);
      if (r.width >= r.height) {
        final w = r.width * ratio;
        split(Rect.fromLTWH(r.left, r.top, w, r.height), a);
        split(Rect.fromLTWH(r.left + w, r.top, r.width - w, r.height), count - a);
      } else {
        final h = r.height * ratio;
        split(Rect.fromLTWH(r.left, r.top, r.width, h), a);
        split(Rect.fromLTWH(r.left, r.top + h, r.width, r.height - h), count - a);
      }
    }

    split(Rect.fromLTWH(0, 0, s.width, s.height), imgs.length);
    return Stack(children: [
      for (var i = 0; i < imgs.length; i++)
        Positioned.fromRect(
          rect: rects[i].deflate(_gap / 2),
          child: ClipRect(child: _photo(imgs[i])),
        ),
    ]);
  }

  Widget _pile(Size s, List<MediaItem> imgs) {
    final rnd = math.Random(_seed);
    final base = math.min(s.width, s.height) * (imgs.length <= 4 ? 0.5 : (imgs.length <= 10 ? 0.38 : 0.28));
    return Stack(clipBehavior: Clip.hardEdge, children: [
      for (var i = 0; i < imgs.length; i++)
        Positioned(
          left: rnd.nextDouble() * (s.width - base * 1.2),
          top: rnd.nextDouble() * (s.height - base),
          width: base * 1.2,
          height: base,
          child: Transform.rotate(
            angle: (rnd.nextDouble() - 0.5) * 0.6,
            child: Container(
              padding: EdgeInsets.fromLTRB(base * 0.04, base * 0.04, base * 0.04, base * 0.14),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 14, offset: const Offset(3, 5))],
              ),
              child: ClipRect(child: _photo(imgs[i])),
            ),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final controls = ListView(padding: const EdgeInsets.all(16), children: [
      Text('Düzen', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'grid', label: Text('Izgara'), icon: Icon(Icons.grid_view)),
          ButtonSegment(value: 'mosaic', label: Text('Mozaik'), icon: Icon(Icons.dashboard)),
          ButtonSegment(value: 'pile', label: Text('Yığın'), icon: Icon(Icons.filter)),
        ],
        selected: {_layout},
        onSelectionChanged: (v) => setState(() => _layout = v.first),
      ),
      const SizedBox(height: 16),
      Text('Boyut', style: Theme.of(context).textTheme.titleMedium),
      Wrap(spacing: 8, children: [
        for (final e in _sizes.entries)
          ChoiceChip(label: Text(e.key), selected: _canvas == e.value, onSelected: (_) => setState(() => _canvas = e.value)),
      ]),
      const SizedBox(height: 16),
      Text('Arka plan', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(spacing: 10, children: [
        for (final c in _colors)
          GestureDetector(
            onTap: () => setState(() => _bg = c),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(color: _bg == c ? Theme.of(context).colorScheme.primary : Colors.grey, width: _bg == c ? 3 : 1),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 16),
      Text('Boşluk: ${_gap.round()} px'),
      Slider(value: _gap, min: 0, max: 40, onChanged: (v) => setState(() => _gap = v)),
      if (_layout != 'grid')
        OutlinedButton.icon(
          onPressed: () => setState(() => _seed++),
          icon: const Icon(Icons.shuffle),
          label: const Text('Karıştır'),
        ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _busy ? null : _save,
        icon: const Icon(Icons.save),
        label: const Text('Kolajı kaydet'),
      ),
      const SizedBox(height: 8),
      Text('${_imgs.length} fotoğraf kullanılıyor (en fazla 40).', style: Theme.of(context).textTheme.bodySmall),
    ]);

    // Kolaj sabit mantıksal boyutta çizilir, ekrana sığdırılır.
    const logicalW = 960.0;
    final logical = Size(logicalW, logicalW * _canvas.height / _canvas.width);
    final preview = Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: FittedBox(
          child: RepaintBoundary(
            key: _key,
            child: Container(
              width: logical.width,
              height: logical.height,
              color: _bg,
              child: _buildCollage(logical),
            ),
          ),
        ),
      ),
    );

    final wide = MediaQuery.of(context).size.width > 820;
    return Scaffold(
      appBar: AppBar(title: const Text('Kolaj Oluştur')),
      body: Stack(children: [
        wide
            ? Row(children: [SizedBox(width: 320, child: controls), Expanded(child: preview)])
            : Column(children: [Expanded(child: preview), SizedBox(height: 280, child: controls)]),
        if (_busy) const LinearProgressIndicator(),
      ]),
    );
  }
}
