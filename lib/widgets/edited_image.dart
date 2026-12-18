import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:pdfrx/pdfrx.dart';

import '../services/edit_params.dart';
import '../services/file_image.dart';
import '../services/library.dart';

/// Tahribatsız düzenlemeleri anında uygulayarak bir görüntü çizer.
class EditedImage extends StatefulWidget {
  final ImageProvider provider;
  final EditParams? edits;
  final BoxFit fit;
  final bool effects; // vinyet / yumuşak odak önizlemesi
  final FilterQuality quality;

  const EditedImage({
    super.key,
    required this.provider,
    this.edits,
    this.fit = BoxFit.contain,
    this.effects = false,
    this.quality = FilterQuality.medium,
  });

  @override
  State<EditedImage> createState() => _EditedImageState();
}

class _EditedImageState extends State<EditedImage> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Size? _size;
  bool _error = false;

  bool get _needsSize {
    final e = widget.edits;
    if (e == null) return false;
    return e.hasGeometry || (widget.effects && (e.vignette > 0 || e.softFocus > 0));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant EditedImage old) {
    super.didUpdateWidget(old);
    if (old.provider != widget.provider) {
      _size = null;
      _error = false;
      _resolve();
    }
  }

  void _resolve() {
    final s = widget.provider.resolve(createLocalImageConfiguration(context));
    if (_stream != null && _stream!.key == s.key) return;
    if (_listener != null) _stream?.removeListener(_listener!);
    _listener = ImageStreamListener((info, _) {
      final sz = Size(info.image.width.toDouble(), info.image.height.toDouble());
      info.dispose();
      if (mounted && sz != _size) setState(() => _size = sz);
    }, onError: (e, st) {
      if (mounted) setState(() => _error = true);
    });
    _stream = s..addListener(_listener!);
  }

  @override
  void dispose() {
    if (_listener != null) _stream?.removeListener(_listener!);
    super.dispose();
  }

  Widget _img(BoxFit fit) => Image(
        image: widget.provider,
        fit: fit,
        gaplessPlayback: true,
        filterQuality: widget.quality,
        errorBuilder: (_, __, ___) => const BrokenImage(),
      );

  @override
  Widget build(BuildContext context) {
    if (_error) return const BrokenImage();
    final e = widget.edits;
    Widget out;
    if (!_needsSize) {
      out = _img(widget.fit);
    } else if (_size == null) {
      return const SizedBox.expand();
    } else {
      final w0 = _size!.width, h0 = _size!.height;
      final odd = e!.quarterTurns.isOdd;
      final wr = odd ? h0 : w0, hr = odd ? w0 : h0;
      final cw = (e.cropR - e.cropL).clamp(0.01, 1.0).toDouble() * wr;
      final ch = (e.cropB - e.cropT).clamp(0.01, 1.0).toDouble() * hr;
      final s = e.straightenScale(cw, ch);
      final angle = e.straighten * math.pi / 180;
      Widget core = Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -e.cropL * wr,
            top: -e.cropT * hr,
            width: wr,
            height: hr,
            child: RotatedBox(quarterTurns: e.quarterTurns % 4, child: _img(BoxFit.fill)),
          ),
        ],
      );
      if (angle != 0) {
        core = Transform(
          alignment: Alignment.center,
          transform: Matrix4.rotationZ(angle)..multiply(Matrix4.diagonal3Values(s, s, 1)),
          child: core,
        );
      }
      final layers = <Widget>[Positioned.fill(child: core)];
      if (widget.effects && e.softFocus > 0) {
        layers.add(Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: (e.softFocus * 0.6).clamp(0.0, 1.0).toDouble(),
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: cw / 160, sigmaY: cw / 160),
                child: core,
              ),
            ),
          ),
        ));
      }
      if (widget.effects && e.vignette > 0) {
        layers.add(Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 0.85,
                  colors: [Colors.transparent, Colors.black.withOpacity(0.85 * e.vignette)],
                  stops: const [0.55, 1.0],
                ),
              ),
            ),
          ),
        ));
      }
      out = FittedBox(
        fit: widget.fit,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(width: cw, height: ch, child: ClipRect(child: Stack(children: layers))),
      );
    }
    if (e != null && e.hasColor) {
      out = ColorFiltered(colorFilter: ColorFilter.matrix(e.colorMatrix()), child: out);
    }
    return out;
  }
}

class BrokenImage extends StatelessWidget {
  const BrokenImage({super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Icon(Icons.broken_image_outlined, color: Theme.of(context).disabledColor, size: 32),
      );
}

/// Kütüphane ızgarasındaki küçük resim.
class MediaThumb extends StatelessWidget {
  final MediaItem item;
  final EditParams? edits;
  final double size;
  final BoxFit fit;

  const MediaThumb({super.key, required this.item, this.edits, this.size = 200, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    final px = (size * MediaQuery.of(context).devicePixelRatio).round().clamp(64, 1024).toInt();
    if (item.isAsset) {
      return FutureBuilder(
        future: LibraryService.assetThumb(item.id),
        builder: (context, snap) {
          final b = snap.data;
          if (b == null) {
            return Container(color: Theme.of(context).colorScheme.surfaceContainerHighest.withOpacity(0.4));
          }
          return EditedImage(
              provider: MemoryImage(b), edits: item.isImage ? edits : null, fit: fit, quality: FilterQuality.low);
        },
      );
    }
    if (item.isVideo) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.blueGrey.shade700, Colors.blueGrey.shade900],
          ),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.movie_outlined, color: Colors.white70, size: 34),
                const SizedBox(height: 4),
                Text(item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
        ),
      );
    }
    if (item.isPdf) return PdfThumb(path: item.id);
    return EditedImage(
      provider: mediaProvider(item.id, max: px),
      edits: edits,
      fit: fit,
      quality: FilterQuality.low,
    );
  }
}

/// PDF belgesinin ilk sayfasından küçük resim.
class PdfThumb extends StatelessWidget {
  final String path;
  const PdfThumb({super.key, required this.path});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: Stack(fit: StackFit.expand, children: [
        PdfDocumentViewBuilder.file(
          path,
          builder: (context, document) {
            if (document == null) {
              return const Center(child: Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 40));
            }
            return PdfPageView(document: document, pageNumber: 1);
          },
        ),
        Positioned(
          left: 6,
          top: 6,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: Colors.red.shade700, borderRadius: BorderRadius.circular(4)),
            child: const Text('PDF', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
          ),
        ),
      ]),
    );
  }
}
