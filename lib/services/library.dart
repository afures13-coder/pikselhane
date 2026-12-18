import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

enum MediaKind { image, video, pdf }

const imageExts = {'.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.tif', '.tiff'};
const docExts = {'.pdf'};
const videoExts = {'.mp4', '.mov', '.avi', '.mkv', '.wmv', '.m4v', '.3gp', '.webm'};

MediaKind? kindOfPath(String path) {
  final e = p.extension(path).toLowerCase();
  if (imageExts.contains(e)) return MediaKind.image;
  if (videoExts.contains(e)) return MediaKind.video;
  if (docExts.contains(e)) return MediaKind.pdf;
  return null;
}

class MediaItem {
  /// Masaüstünde dosya yolu, Android'de galeri varlık kimliği.
  final String id;
  final String name;
  final String folder; // tam klasör yolu (Android'de göreli yol)
  final MediaKind kind;
  final DateTime date;
  int size;
  String? _path;
  final bool isAsset;

  MediaItem({
    required this.id,
    required this.name,
    required this.folder,
    required this.kind,
    required this.date,
    this.size = 0,
    String? path,
    this.isAsset = false,
  }) : _path = path;

  bool get isVideo => kind == MediaKind.video;
  bool get isPdf => kind == MediaKind.pdf;
  bool get isImage => kind == MediaKind.image;
  bool get isTiff {
    final n = name.toLowerCase();
    return n.endsWith('.tif') || n.endsWith('.tiff');
  }
  String? get knownPath => _path;
  String get folderName {
    final f = folder.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final i = f.lastIndexOf('/');
    final n = i >= 0 ? f.substring(i + 1) : f;
    return n.isEmpty ? 'Galeri' : n;
  }

  /// Gerçek dosya yolunu getirir (Android'de gerekirse galeriden çözümler).
  Future<String?> resolvePath() async {
    if (_path != null) return _path;
    if (!isAsset) return id;
    final e = await AssetEntity.fromId(id);
    final f = await e?.file;
    _path = f?.path;
    if (_path != null && size == 0) {
      try {
        size = await File(_path!).length();
      } catch (_) {}
    }
    return _path;
  }
}

class LibraryService {
  /// Masaüstü: klasörleri özyinelemeli tarar.
  static Future<List<MediaItem>> scanFolders(
    List<String> folders, {
    void Function(int found)? onProgress,
  }) async {
    final out = <MediaItem>[];
    final seen = <String>{};
    for (final root in folders) {
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      final completer = Completer<void>();
      dir.list(recursive: true, followLinks: false).listen(
        (ent) {
          if (ent is! File) return;
          final path = ent.path;
          final base = p.basename(path);
          if (base.startsWith('.')) return;
          final k = kindOfPath(path);
          if (k == null || !seen.add(path)) return;
          try {
            final st = ent.statSync();
            out.add(MediaItem(
              id: path,
              name: base,
              folder: p.dirname(path),
              kind: k,
              date: st.modified,
              size: st.size,
              path: path,
            ));
            if (onProgress != null && out.length % 200 == 0) onProgress(out.length);
          } catch (_) {}
        },
        onError: (_) {},
        onDone: () => completer.complete(),
        cancelOnError: false,
      );
      await completer.future;
    }
    return out;
  }

  /// Android: cihaz galerisindeki tüm fotoğraf ve videolar.
  static Future<List<MediaItem>> scanAndroid() async {
    final ps = await PhotoManager.requestPermissionExtend();
    if (!ps.hasAccess) {
      throw Exception('Galeriye erişim izni verilmedi. Ayarlardan izin verip yenileyin.');
    }
    final paths = await PhotoManager.getAssetPathList(type: RequestType.common, onlyAll: true);
    if (paths.isEmpty) return [];
    final all = paths.first;
    final count = await all.assetCountAsync;
    final out = <MediaItem>[];
    const page = 500;
    for (var start = 0; start < count; start += page) {
      final end = (start + page) > count ? count : start + page;
      final list = await all.getAssetListRange(start: start, end: end);
      for (final a in list) {
        if (a.type != AssetType.image && a.type != AssetType.video) continue;
        final rel = a.relativePath ?? 'Galeri';
        out.add(MediaItem(
          id: a.id,
          name: a.title ?? a.id,
          folder: rel,
          kind: a.type == AssetType.video ? MediaKind.video : MediaKind.image,
          date: a.createDateTime,
          isAsset: true,
        ));
      }
    }
    return out;
  }

  static final Map<String, Future<Uint8List?>> _thumbCache = {};

  /// Android galeri küçük resmi (video dahil).
  static Future<Uint8List?> assetThumb(String id) {
    if (_thumbCache.length > 3000) _thumbCache.clear();
    return _thumbCache.putIfAbsent(id, () async {
      final e = await AssetEntity.fromId(id);
      return e?.thumbnailDataWithSize(const ThumbnailSize(360, 360));
    });
  }

  static Future<bool> deleteAssets(List<String> ids) async {
    final r = await PhotoManager.editor.deleteWithIds(ids);
    return r.isNotEmpty;
  }

  /// Windows "Resimler" klasörü.
  static String? defaultPicturesDir() {
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home == null) return null;
    final d = p.join(home, 'Pictures');
    return Directory(d).existsSync() ? d : null;
  }

  /// Kullanıcının seçtiği dosyalardan öğe listesi (Dosya Aç).
  static List<MediaItem> itemsFromPaths(List<String> paths) {
    final out = <MediaItem>[];
    for (final path in paths) {
      final k = kindOfPath(path);
      if (k == null) continue;
      final f = File(path);
      DateTime date = DateTime.now();
      int size = 0;
      try {
        final st = f.statSync();
        date = st.modified;
        size = st.size;
      } catch (_) {}
      out.add(MediaItem(
          id: path, name: p.basename(path), folder: p.dirname(path), kind: k, date: date, size: size, path: path));
    }
    return out;
  }

  /// Bir dosyanın bulunduğu klasördeki medya (Birlikte Aç ile açılınca).
  static List<MediaItem> siblingsOf(String file) {
    final dir = Directory(p.dirname(file));
    final out = <MediaItem>[];
    try {
      for (final ent in dir.listSync(followLinks: false)) {
        if (ent is! File) continue;
        final k = kindOfPath(ent.path);
        if (k == null) continue;
        final st = ent.statSync();
        out.add(MediaItem(
          id: ent.path,
          name: p.basename(ent.path),
          folder: dir.path,
          kind: k,
          date: st.modified,
          size: st.size,
          path: ent.path,
        ));
      }
    } catch (_) {}
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!out.any((m) => p.equals(m.id, file))) {
      final k = kindOfPath(file) ?? MediaKind.image;
      out.insert(
          0,
          MediaItem(
              id: file,
              name: p.basename(file),
              folder: dir.path,
              kind: k,
              date: DateTime.now(),
              path: file));
    }
    return out;
  }
}
