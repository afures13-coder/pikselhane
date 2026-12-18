import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/edit_params.dart';
import '../services/file_image.dart';
import '../services/image_ops.dart';
import '../services/library.dart';
import '../services/output.dart';
import '../util.dart';
import '../widgets/app_scope.dart';
import '../widgets/edited_image.dart';

/// Picasa tarzı düzenleyici: Temel Düzeltmeler, Ayarlamalar ve Efektler.
class EditorPage extends StatefulWidget {
  final MediaItem item;
  const EditorPage({super.key, required this.item});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  late EditParams e;
  final List<Map<String, dynamic>> _undo = [];
  String? _path;
  ImageProvider? _provider;
  Size? _size;
  bool _busy = false;
  bool _original = false;
  bool _crop = false;
  Rect _cropRect = const Rect.fromLTRB(0, 0, 1, 1);
  double? _aspect; // genişlik/yükseklik (piksel)
  int _drag = -1; // 0..3 köşeler, 4 taşıma

  @override
  void initState() {
    super.initState();
    e = AppScope.read(context).edits(widget.item)?.copy() ?? EditParams();
    _load();
  }

  Future<void> _load() async {
    final path = await widget.item.resolvePath();
    if (!mounted || path == null) return;
    final prov = mediaProvider(path, max: 2400);
    final stream = prov.resolve(ImageConfiguration.empty);
    late ImageStreamListener l;
    l = ImageStreamListener((info, _) {
      final s = Size(info.image.width.toDouble(), info.image.height.toDouble());
      info.dispose();
      stream.removeListener(l);
      if (mounted) setState(() => _size = s);
    }, onError: (_, __) => stream.removeListener(l));
    stream.addListener(l);
    setState(() {
      _path = path;
      _provider = prov;
    });
  }

  void _push() {
    _undo.add(e.toJson());
    if (_undo.length > 60) _undo.removeAt(0);
  }

  void _set(void Function(EditParams x) f, {bool snapshot = true}) {
    if (snapshot) _push();
    setState(() => f(e));
  }

  Future<void> _auto({bool lucky = false}) async {
    if (_path == null) return;
    setState(() => _busy = true);
    try {
      _push();
      final r = await autoAdjust(_path!, e, lucky: lucky);
      if (mounted) setState(() => e = r);
    } catch (err) {
      if (mounted) toast(context, 'Otomatik düzeltme başarısız: $err');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _save() {
    AppScope.read(context).setEdits(widget.item, e);
    Navigator.of(context).pop();
    toast(context, 'Kaydedildi. Orijinal dosya korunuyor.');
  }

  Future<void> _exportCopy() async {
    if (_path == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await renderEdited(_path!, e);
      final name = '${p.basenameWithoutExtension(widget.item.name)}_duzenlenmis.jpg';
      final out = await Output.save(bytes, name, customDir: isDesktop ? p.dirname(_path!) : '');
      if (mounted) toast(context, 'Kopya kaydedildi: $out');
    } catch (err) {
      if (mounted) toast(context, 'Kaydedilemedi: $err');
    }
    if (mounted) setState(() => _busy = false);
  }

  // ---- Kırpma ----

  Size get _rotSize {
    final s = _size ?? const Size(1, 1);
    return e.quarterTurns.isOdd ? Size(s.height, s.width) : s;
  }

  void _startCrop() {
    setState(() {
      _crop = true;
      _cropRect = Rect.fromLTRB(e.cropL, e.cropT, e.cropR, e.cropB);
      _aspect = null;
    });
  }

  void _applyAspect(double? a) {
    setState(() {
      _aspect = a;
      if (a == null) return;
      final rs = _rotSize;
      // Normalize oran: (w*W)/(h*H) = a  =>  w/h = a*H/W
      final k = a * rs.height / rs.width;
      double w = 1, h = 1 / k;
      if (h > 1) {
        h = 1;
        w = k;
      }
      w *= 0.9;
      h *= 0.9;
      _cropRect = Rect.fromLTWH((1 - w) / 2, (1 - h) / 2, w, h);
    });
  }

  void _commitCrop() {
    _set((x) {
      x.cropL = _cropRect.left;
      x.cropT = _cropRect.top;
      x.cropR = _cropRect.right;
      x.cropB = _cropRect.bottom;
    });
    setState(() => _crop = false);
  }

  Rect _displayRect(Size box) {
    final rs = _rotSize;
    final scale = math.min(box.width / rs.width, box.height / rs.height);
    final w = rs.width * scale, h = rs.height * scale;
    return Rect.fromLTWH((box.width - w) / 2, (box.height - h) / 2, w, h);
  }

  void _panStart(Offset pos, Rect disp) {
    final r = Rect.fromLTRB(
      disp.left + _cropRect.left * disp.width,
      disp.top + _cropRect.top * disp.height,
      disp.left + _cropRect.right * disp.width,
      disp.top + _cropRect.bottom * disp.height,
    );
    final corners = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
    _drag = -1;
    for (var i = 0; i < 4; i++) {
      if ((corners[i] - pos).distance < 28) {
        _drag = i;
        return;
      }
    }
    if (r.contains(pos)) _drag = 4;
  }

  void _panUpdate(Offset delta, Rect disp) {
    if (_drag < 0) return;
    final dx = delta.dx / disp.width, dy = delta.dy / disp.height;
    var l = _cropRect.left, t = _cropRect.top, r = _cropRect.right, b = _cropRect.bottom;
    const minS = 0.05;
    if (_drag == 4) {
      final w = r - l, h = b - t;
      l = (l + dx).clamp(0.0, 1.0 - w).toDouble();
      t = (t + dy).clamp(0.0, 1.0 - h).toDouble();
      r = l + w;
      b = t + h;
    } else {
      if (_drag == 0 || _drag == 3) l = (l + dx).clamp(0.0, r - minS).toDouble();
      if (_drag == 1 || _drag == 2) r = (r + dx).clamp(l + minS, 1.0).toDouble();
      if (_drag == 0 || _drag == 1) t = (t + dy).clamp(0.0, b - minS).toDouble();
      if (_drag == 2 || _drag == 3) b = (b + dy).clamp(t + minS, 1.0).toDouble();
      if (_aspect != null) {
        final rs = _rotSize;
        final k = _aspect! * rs.height / rs.width; // normalize w/h
        final w = r - l;
        var h = w / k;
        if (_drag == 0 || _drag == 1) {
          t = b - h;
          if (t < 0) {
            t = 0;
            h = b;
            final nw = h * k;
            if (_drag == 0) l = r - nw; else r = l + nw;
          }
        } else {
          b = t + h;
          if (b > 1) {
            b = 1;
            h = 1 - t;
            final nw = h * k;
            if (_drag == 3) l = r - nw; else r = l + nw;
          }
        }
      }
    }
    setState(() => _cropRect = Rect.fromLTRB(l, t, r, b));
  }

  // ---- Arayüz ----

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 820;
    final preview = _buildPreview();
    final panel = _crop ? _cropPanel() : _tabs();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.item.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Geri al',
            onPressed: _undo.isEmpty
                ? null
                : () => setState(() => e = EditParams.fromJson(_undo.removeLast())),
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Tümünü sıfırla',
            onPressed: () => _set((x) => e = EditParams()),
            icon: const Icon(Icons.restart_alt),
          ),
          GestureDetector(
            onTapDown: (_) => setState(() => _original = true),
            onTapUp: (_) => setState(() => _original = false),
            onTapCancel: () => setState(() => _original = false),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Tooltip(message: 'Basılı tutun: orijinali göster', child: Icon(Icons.compare)),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _exportCopy,
            icon: const Icon(Icons.save_alt),
            label: const Text('Kopya kaydet'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check), label: const Text('Uygula')),
          const SizedBox(width: 12),
        ],
      ),
      body: Stack(
        children: [
          wide
              ? Row(children: [
                  SizedBox(width: 330, child: Material(elevation: 1, child: panel)),
                  Expanded(child: preview),
                ])
              : Column(children: [
                  Expanded(child: preview),
                  SizedBox(height: 300, child: Material(elevation: 4, child: panel)),
                ]),
          if (_busy) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator()),
        ],
      ),
    );
  }

  Widget _buildPreview() {
    final prov = _provider;
    if (prov == null) return const Center(child: CircularProgressIndicator());
    final bg = Container(color: const Color(0xFF1B1B1F));
    if (_crop) {
      final cropView = e.copy()
        ..cropL = 0
        ..cropT = 0
        ..cropR = 1
        ..cropB = 1
        ..straighten = 0
        ..vignette = 0
        ..softFocus = 0;
      return Stack(children: [
        Positioned.fill(child: bg),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: LayoutBuilder(builder: (ctx, c) {
              final box = Size(c.maxWidth, c.maxHeight);
              final disp = _displayRect(box);
              return GestureDetector(
                onPanStart: (d) => _panStart(d.localPosition, disp),
                onPanUpdate: (d) => _panUpdate(d.delta, disp),
                onPanEnd: (_) => _drag = -1,
                child: Stack(children: [
                  Positioned.fromRect(rect: disp, child: EditedImage(provider: prov, edits: cropView, fit: BoxFit.fill)),
                  Positioned.fill(child: CustomPaint(painter: _CropPainter(disp, _cropRect))),
                ]),
              );
            }),
          ),
        ),
      ]);
    }
    return Stack(children: [
      Positioned.fill(child: bg),
      Positioned.fill(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: InteractiveViewer(
            maxScale: 10,
            child: Center(
              child: EditedImage(provider: prov, edits: _original ? null : e, effects: true, quality: FilterQuality.high),
            ),
          ),
        ),
      ),
      if (_original)
        const Positioned(
          top: 12,
          left: 12,
          child: Chip(label: Text('Orijinal')),
        ),
    ]);
  }

  Widget _cropPanel() {
    final presets = <String, double?>{
      'Serbest': null,
      '1:1': 1,
      '4:3': 4 / 3,
      '3:4': 3 / 4,
      '3:2': 3 / 2,
      '16:9': 16 / 9,
      '9:16': 9 / 16,
      'Orijinal': _rotSize.width / _rotSize.height,
    };
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Kırp', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      const Text('Köşeleri sürükleyerek boyutlandırın, içini sürükleyerek taşıyın.'),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final en in presets.entries)
          ChoiceChip(
            label: Text(en.key),
            selected: _aspect == en.value,
            onSelected: (_) => _applyAspect(en.value),
          ),
      ]),
      const SizedBox(height: 20),
      Row(children: [
        Expanded(
          child: OutlinedButton(onPressed: () => setState(() => _crop = false), child: const Text('İptal')),
        ),
        const SizedBox(width: 12),
        Expanded(child: FilledButton(onPressed: _commitCrop, child: const Text('Kırpmayı uygula'))),
      ]),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () => setState(() => _cropRect = const Rect.fromLTRB(0, 0, 1, 1)),
        child: const Text('Kırpmayı kaldır'),
      ),
    ]);
  }

  Widget _tabs() {
    return DefaultTabController(
      length: 3,
      child: Column(children: [
        const TabBar(tabs: [
          Tab(icon: Icon(Icons.build_outlined), text: 'Temel'),
          Tab(icon: Icon(Icons.tune), text: 'Ayarlar'),
          Tab(icon: Icon(Icons.auto_awesome), text: 'Efektler'),
        ]),
        Expanded(
          child: TabBarView(children: [
            _basicTab(),
            _adjustTab(),
            _effectsTab(),
          ]),
        ),
      ]),
    );
  }

  Widget _bigButton(IconData icon, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14)),
          onPressed: _busy ? null : onTap,
          icon: Icon(icon),
          label: Text(label),
        ),
      );

  Widget _basicTab() => ListView(padding: const EdgeInsets.all(16), children: [
        _bigButton(Icons.crop, 'Kırp', _startCrop),
        _bigButton(Icons.auto_fix_high, 'Kendinden Emin Düzelt', () => _auto(lucky: true)),
        _bigButton(Icons.contrast, 'Otomatik Kontrast', () => _auto()),
        Row(children: [
          Expanded(child: _bigButton(Icons.rotate_left, 'Sola', () => _set((x) {
                x.quarterTurns = (x.quarterTurns + 3) % 4;
                x.cropL = 0;
                x.cropT = 0;
                x.cropR = 1;
                x.cropB = 1;
              }))),
          const SizedBox(width: 8),
          Expanded(child: _bigButton(Icons.rotate_right, 'Sağa', () => _set((x) {
                x.quarterTurns = (x.quarterTurns + 1) % 4;
                x.cropL = 0;
                x.cropT = 0;
                x.cropR = 1;
                x.cropB = 1;
              }))),
        ]),
        _slider('Düzelt (eğiklik)', e.straighten, -15, 15, (v) => e.straighten = v, suffix: '°'),
        _slider('Dolgu Işığı', e.fillLight, 0, 1, (v) => e.fillLight = v),
      ]);

  Widget _adjustTab() => ListView(padding: const EdgeInsets.all(16), children: [
        _slider('Parlaklık', e.brightness, -1, 1, (v) => e.brightness = v),
        _slider('Kontrast', e.contrast, -1, 1, (v) => e.contrast = v),
        _slider('Doygunluk', e.saturation, -1, 1, (v) => e.saturation = v),
        _slider('Renk Sıcaklığı', e.warmth, -1, 1, (v) => e.warmth = v),
        const Divider(height: 28),
        _slider('Vinyet', e.vignette, 0, 1, (v) => e.vignette = v),
        _slider('Yumuşak Odak', e.softFocus, 0, 1, (v) => e.softFocus = v),
        _slider('Keskinleştir (dışa aktarımda)', e.sharpen, 0, 1, (v) => e.sharpen = v),
      ]);

  Widget _effectsTab() {
    final prov = _provider;
    return ListView(padding: const EdgeInsets.all(12), children: [
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.82,
        children: [
          for (final f in filterNames.entries)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _set((x) {
                x.filter = f.key;
                if (x.filterStrength == 0) x.filterStrength = 1;
              }),
              child: Column(children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: e.filter == f.key ? Theme.of(context).colorScheme.primary : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: prov == null
                        ? const SizedBox()
                        : EditedImage(
                            provider: ResizeImage(prov is ResizeImage ? prov.imageProvider : prov,
                                width: 200, height: 200, policy: ResizeImagePolicy.fit),
                            edits: EditParams(filter: f.key),
                            fit: BoxFit.cover,
                            quality: FilterQuality.low,
                          ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(f.value, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
              ]),
            ),
        ],
      ),
      if (e.filter != 'none')
        _slider('Efekt yoğunluğu', e.filterStrength, 0, 1, (v) => e.filterStrength = v),
    ]);
  }

  Widget _slider(String label, double value, double min, double max, void Function(double) apply,
      {String suffix = ''}) {
    final shown = suffix == '°' ? value.toStringAsFixed(1) : (value * 100).round().toString();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label)),
          Text('$shown$suffix', style: Theme.of(context).textTheme.bodySmall),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Sıfırla',
            iconSize: 18,
            onPressed: () => _set((x) => apply(min < 0 ? 0.0 : (label == 'Efekt yoğunluğu' ? 1.0 : 0.0))),
            icon: const Icon(Icons.refresh),
          ),
        ]),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChangeStart: (_) => _push(),
          onChanged: (v) => setState(() => apply(v)),
        ),
      ]),
    );
  }
}

class _CropPainter extends CustomPainter {
  final Rect disp;
  final Rect crop;
  _CropPainter(this.disp, this.crop);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(
      disp.left + crop.left * disp.width,
      disp.top + crop.top * disp.height,
      disp.left + crop.right * disp.width,
      disp.top + crop.bottom * disp.height,
    );
    final shade = Paint()..color = const Color(0xAA000000);
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(disp)
      ..addRect(r);
    canvas.drawPath(path, shade);
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(r, line);
    final thin = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = r.left + r.width * i / 3;
      final y = r.top + r.height * i / 3;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), thin);
      canvas.drawLine(Offset(r.left, y), Offset(r.right, y), thin);
    }
    final h = Paint()..color = Colors.white;
    for (final c in [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]) {
      canvas.drawCircle(c, 7, h);
    }
  }

  @override
  bool shouldRepaint(covariant _CropPainter old) => old.disp != disp || old.crop != crop;
}
