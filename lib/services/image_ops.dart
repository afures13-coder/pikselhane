import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'edit_params.dart';

/// Düzenlemeleri tam çözünürlükte uygulayıp JPEG üretir (arka plan iş parçacığında).
Future<Uint8List> renderEdited(String path, EditParams? e, {int? maxSide, int quality = 92, bool png = false}) {
  final j = e?.toJson();
  return Isolate.run(() => _render(path, j, maxSide, quality, png));
}

/// TIFF vb. dosyaları ekranda gösterilebilir JPEG/PNG'ye çevirir.
Future<Uint8List> decodeForDisplay(String path, int maxSide) {
  return Isolate.run(() {
    final bytes = File(path).readAsBytesSync();
    var im = img.decodeImage(bytes);
    if (im == null) throw Exception('Görüntü çözülemedi: $path');
    if (math.max(im.width, im.height) > maxSide) {
      im = im.width >= im.height
          ? img.copyResize(im, width: maxSide, interpolation: img.Interpolation.average)
          : img.copyResize(im, height: maxSide, interpolation: img.Interpolation.average);
    }
    if (im.hasAlpha) return Uint8List.fromList(img.encodePng(im, level: 1));
    if (im.format != img.Format.uint8 || im.hasPalette) {
      im = im.convert(format: img.Format.uint8, numChannels: 3);
    }
    return Uint8List.fromList(img.encodeJpg(im, quality: 92));
  });
}

/// Histogram: [kırmızı, yeşil, mavi, parlaklık] her biri 256 kutu.
Future<List<List<int>>> computeHistogram(String path) {
  return Isolate.run(() {
    final bytes = File(path).readAsBytesSync();
    var im = img.decodeImage(bytes);
    final out = List.generate(4, (_) => List<int>.filled(256, 0));
    if (im == null) return out;
    im = img.copyResize(im, width: math.min(im.width, 400));
    if (im.format != img.Format.uint8 || im.hasPalette) {
      im = im.convert(format: img.Format.uint8, numChannels: 3);
    }
    for (final px in im) {
      final r = px.r.toInt().clamp(0, 255).toInt();
      final g = px.g.toInt().clamp(0, 255).toInt();
      final b = px.b.toInt().clamp(0, 255).toInt();
      out[0][r]++;
      out[1][g]++;
      out[2][b]++;
      out[3][(0.2126 * r + 0.7152 * g + 0.0722 * b).round().clamp(0, 255).toInt()]++;
    }
    return out;
  });
}

Uint8List _render(String path, Map<String, dynamic>? j, int? maxSide, int quality, bool png) {
  final bytes = File(path).readAsBytesSync();
  var im = img.decodeImage(bytes);
  if (im == null) throw Exception('Görüntü çözülemedi: $path');
  im = img.bakeOrientation(im);
  if (j != null) im = applyEdits(im, EditParams.fromJson(j));
  if (maxSide != null && math.max(im.width, im.height) > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(im, height: maxSide, interpolation: img.Interpolation.average);
  }
  if (png) return Uint8List.fromList(img.encodePng(im, level: 6));
  if (im.format != img.Format.uint8 || im.hasPalette) {
    im = im.convert(format: img.Format.uint8, numChannels: 3);
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: quality));
}

int _c(double v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

double _smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0).toDouble();
  return t * t * (3 - 2 * t);
}

img.Image applyEdits(img.Image src, EditParams e) {
  var im = src;
  if (im.hasPalette || im.format != img.Format.uint8) {
    im = im.convert(format: img.Format.uint8, numChannels: 4);
  }
  final qt = e.quarterTurns % 4;
  if (qt != 0) im = img.copyRotate(im, angle: 90 * qt);

  if (e.hasCrop) {
    final x = (e.cropL * im.width).round();
    final y = (e.cropT * im.height).round();
    final w = math.max(1, ((e.cropR - e.cropL) * im.width).round());
    final h = math.max(1, ((e.cropB - e.cropT) * im.height).round());
    im = img.copyCrop(im, x: x, y: y, width: w, height: h);
  }

  if (e.straighten.abs() > 0.01) {
    final w = im.width, h = im.height;
    final s = e.straightenScale(w.toDouble(), h.toDouble());
    final r = img.copyRotate(im, angle: e.straighten, interpolation: img.Interpolation.linear);
    final cw = (w / s).floor(), ch = (h / s).floor();
    im = img.copyCrop(r,
        x: ((r.width - cw) / 2).round(), y: ((r.height - ch) / 2).round(), width: cw, height: ch);
  }

  if (e.softFocus > 0) {
    final k = e.softFocus * 0.6;
    final blurred = img.gaussianBlur(im.clone(), radius: math.max(2, (math.min(im.width, im.height) / 120).round()));
    for (final p in im) {
      final q = blurred.getPixel(p.x, p.y);
      p.r = _c(p.r * (1 - k) + q.r * k);
      p.g = _c(p.g * (1 - k) + q.g * k);
      p.b = _c(p.b * (1 - k) + q.b * k);
    }
  }

  if (e.hasColor || e.vignette > 0) {
    final m = e.colorMatrix();
    final useM = e.hasColor;
    final cx = im.width / 2, cy = im.height / 2;
    for (final p in im) {
      double r = p.r.toDouble(), g = p.g.toDouble(), b = p.b.toDouble();
      final a = p.a.toDouble();
      if (useM) {
        final nr = m[0] * r + m[1] * g + m[2] * b + m[3] * a + m[4];
        final ng = m[5] * r + m[6] * g + m[7] * b + m[8] * a + m[9];
        final nb = m[10] * r + m[11] * g + m[12] * b + m[13] * a + m[14];
        r = nr;
        g = ng;
        b = nb;
      }
      if (e.vignette > 0) {
        final dx = (p.x - cx) / cx, dy = (p.y - cy) / cy;
        final d = math.sqrt(dx * dx + dy * dy) / 1.4142;
        final f = 1 - e.vignette * 0.85 * _smooth(0.45, 1.0, d);
        r *= f;
        g *= f;
        b *= f;
      }
      p.r = _c(r);
      p.g = _c(g);
      p.b = _c(b);
    }
  }

  if (e.sharpen > 0) {
    im = img.convolution(im, filter: [0, -1, 0, -1, 5, -1, 0, -1, 0], amount: e.sharpen);
  }
  return im;
}

/// Otomatik Kontrast / "Kendinden Emin Düzelt" (Picasa'nın I'm Feeling Lucky'si).
Future<EditParams> autoAdjust(String path, EditParams base, {bool lucky = false}) async {
  final j = base.toJson();
  final r = await Isolate.run(() {
    final bytes = File(path).readAsBytesSync();
    var im = img.decodeImage(bytes);
    if (im == null) return j;
    im = img.copyResize(im, width: 256);
    final hist = List<int>.filled(256, 0);
    var sum = 0.0;
    var n = 0;
    double satSum = 0;
    for (final p in im) {
      final l = (0.2126 * p.r + 0.7152 * p.g + 0.0722 * p.b).round().clamp(0, 255).toInt();
      hist[l]++;
      sum += l;
      n++;
      final mx = math.max(p.r, math.max(p.g, p.b)).toDouble();
      final mn = math.min(p.r, math.min(p.g, p.b)).toDouble();
      satSum += mx == 0 ? 0 : (mx - mn) / mx;
    }
    var acc = 0, lo = 0, hi = 255;
    final cut = (n * 0.005).round();
    for (var i = 0; i < 256; i++) {
      acc += hist[i];
      if (acc > cut) {
        lo = i;
        break;
      }
    }
    acc = 0;
    for (var i = 255; i >= 0; i--) {
      acc += hist[i];
      if (acc > cut) {
        hi = i;
        break;
      }
    }
    if (hi - lo < 20) {
      lo = 0;
      hi = 255;
    }
    final out = Map<String, dynamic>.from(j);
    out['lo'] = lo / 255.0;
    out['hi'] = hi / 255.0;
    if (lucky) {
      final mean = sum / math.max(1, n);
      final stretched = (mean - lo) / math.max(1, hi - lo);
      out['br'] = ((0.48 - stretched) * 0.6).clamp(-0.25, 0.25).toDouble();
      final avgSat = satSum / math.max(1, n);
      out['sa'] = avgSat < 0.35 ? 0.2 : 0.08;
      out['fl'] = stretched < 0.35 ? 0.25 : 0.0;
    }
    return out;
  });
  return EditParams.fromJson(r);
}

/// Kopya bulucu: boyut + baş/son 64 KB özetine göre birebir aynı dosyalar.
Future<List<List<String>>> findDuplicatePaths(List<String> paths) {
  return Isolate.run(() {
    final bySize = <int, List<String>>{};
    for (final pth in paths) {
      try {
        final s = File(pth).lengthSync();
        if (s == 0) continue;
        bySize.putIfAbsent(s, () => []).add(pth);
      } catch (_) {}
    }
    final groups = <List<String>>[];
    for (final entry in bySize.entries) {
      if (entry.value.length < 2) continue;
      final byHash = <String, List<String>>{};
      for (final pth in entry.value) {
        try {
          final h = _quickHash(pth, entry.key);
          byHash.putIfAbsent(h, () => []).add(pth);
        } catch (_) {}
      }
      for (final g in byHash.values) {
        if (g.length > 1) groups.add(g);
      }
    }
    groups.sort((a, b) => b.length.compareTo(a.length));
    return groups;
  });
}

String _quickHash(String path, int size) {
  final raf = File(path).openSync();
  try {
    const chunk = 65536;
    final head = raf.readSync(math.min(chunk, size));
    List<int> tail = const [];
    if (size > chunk * 2) {
      raf.setPositionSync(size - chunk);
      tail = raf.readSync(chunk);
    }
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final b in head) {
      h1 = ((h1 ^ b) * 0x01000193) & 0xffffffff;
    }
    for (final b in tail) {
      h2 = ((h2 ^ b) * 0x01000193) & 0xffffffff;
    }
    return '$size-$h1-$h2';
  } finally {
    raf.closeSync();
  }
}
