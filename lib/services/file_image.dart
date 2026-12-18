import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import 'image_ops.dart';

/// Flutter'ın kendi çözemediği biçimler (TIFF) Dart tarafında çözülür.
bool needsDartDecode(String path) {
  final e = p.extension(path).toLowerCase();
  return e == '.tif' || e == '.tiff';
}

/// Her biçim için uygun görüntü sağlayıcı (en uzun kenar [max] ile sınırlı).
ImageProvider mediaProvider(String path, {int max = 4096}) {
  if (needsDartDecode(path)) return DartDecodedImage(path, maxSide: max);
  return ResizeImage(FileImage(File(path)), width: max, height: max, policy: ResizeImagePolicy.fit);
}

/// TIFF gibi dosyaları arka planda çözüp gösterilebilir hale getiren sağlayıcı.
@immutable
class DartDecodedImage extends ImageProvider<DartDecodedImage> {
  final String path;
  final int maxSide;
  const DartDecodedImage(this.path, {this.maxSide = 2048});

  @override
  Future<DartDecodedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<DartDecodedImage>(this);

  @override
  ImageStreamCompleter loadImage(DartDecodedImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1.0,
      debugLabel: path,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await decodeForDisplay(path, maxSide);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is DartDecodedImage && other.path == path && other.maxSide == maxSide;

  @override
  int get hashCode => Object.hash(path, maxSide);
}
