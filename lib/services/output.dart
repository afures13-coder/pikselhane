import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

import '../util.dart';
import 'library.dart';

/// Dışa aktarılan dosyaların gideceği yer.
class Output {
  static Future<String> desktopDir(String custom) async {
    if (custom.isNotEmpty) {
      await Directory(custom).create(recursive: true);
      return custom;
    }
    final pics = LibraryService.defaultPicturesDir() ??
        Platform.environment['USERPROFILE'] ??
        Directory.current.path;
    final d = p.join(pics, 'Pikselhane');
    await Directory(d).create(recursive: true);
    return d;
  }

  static String uniqueName(String dir, String name) {
    var candidate = p.join(dir, name);
    final base = p.basenameWithoutExtension(name);
    final ext = p.extension(name);
    var i = 2;
    while (File(candidate).existsSync()) {
      candidate = p.join(dir, '$base ($i)$ext');
      i++;
    }
    return candidate;
  }

  /// Masaüstünde klasöre, Android'de galeriye (Pictures/Pikselhane) kaydeder.
  static Future<String> save(Uint8List bytes, String filename, {String customDir = ''}) async {
    if (isDesktop) {
      final dir = await desktopDir(customDir);
      final path = uniqueName(dir, filename);
      await File(path).writeAsBytes(bytes, flush: true);
      return path;
    }
    await PhotoManager.editor.saveImage(bytes, filename: filename, relativePath: 'Pictures/Pikselhane');
    return 'Galeri › Pictures/Pikselhane/$filename';
  }

  static String stamp() {
    final n = DateTime.now();
    return '${n.year}${two(n.month)}${two(n.day)}_${two(n.hour)}${two(n.minute)}${two(n.second)}';
  }
}
