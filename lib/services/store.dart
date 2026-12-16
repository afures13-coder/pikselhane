import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'edit_params.dart';

class ItemMeta {
  bool favorite;
  String caption;
  Set<String> tags;
  EditParams? edits;
  bool hidden;

  ItemMeta({this.favorite = false, this.caption = '', Set<String>? tags, this.edits, this.hidden = false})
      : tags = tags ?? <String>{};

  bool get isEmpty =>
      !favorite && caption.isEmpty && tags.isEmpty && (edits == null || edits!.isIdentity) && !hidden;

  Map<String, dynamic> toJson() => {
        if (favorite) 'f': true,
        if (caption.isNotEmpty) 'c': caption,
        if (tags.isNotEmpty) 't': tags.toList(),
        if (edits != null && !edits!.isIdentity) 'e': edits!.toJson(),
        if (hidden) 'h': true,
      };

  factory ItemMeta.fromJson(Map<String, dynamic> j) => ItemMeta(
        favorite: j['f'] == true,
        caption: (j['c'] as String?) ?? '',
        tags: ((j['t'] as List?) ?? const []).map((e) => e.toString()).toSet(),
        edits: j['e'] == null ? null : EditParams.fromJson(Map<String, dynamic>.from(j['e'] as Map)),
        hidden: j['h'] == true,
      );
}

class Album {
  final String id;
  String name;
  List<String> items;

  Album({required this.id, required this.name, List<String>? items}) : items = items ?? <String>[];

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'items': items};

  factory Album.fromJson(Map<String, dynamic> j) => Album(
        id: j['id'] as String,
        name: j['name'] as String,
        items: ((j['items'] as List?) ?? const []).map((e) => e.toString()).toList(),
      );
}

class Settings {
  String viewerBg; // transparent | acrylic | black
  double dim; // 0..1 karartma
  bool dark;
  double thumbSize;
  int slideSeconds;
  bool kenBurns;
  String sortMode; // date | folder
  String exportDir;
  bool filmstrip;

  Settings({
    this.viewerBg = 'transparent',
    this.dim = 0.72,
    this.dark = true,
    this.thumbSize = 170,
    this.slideSeconds = 4,
    this.kenBurns = true,
    this.sortMode = 'date',
    this.exportDir = '',
    this.filmstrip = true,
  });

  Map<String, dynamic> toJson() => {
        'viewerBg': viewerBg,
        'dim': dim,
        'dark': dark,
        'thumbSize': thumbSize,
        'slideSeconds': slideSeconds,
        'kenBurns': kenBurns,
        'sortMode': sortMode,
        'exportDir': exportDir,
        'filmstrip': filmstrip,
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        viewerBg: (j['viewerBg'] as String?) ?? 'transparent',
        dim: (j['dim'] as num? ?? 0.72).toDouble(),
        dark: (j['dark'] as bool?) ?? true,
        thumbSize: (j['thumbSize'] as num? ?? 170).toDouble(),
        slideSeconds: (j['slideSeconds'] as num? ?? 4).toInt(),
        kenBurns: (j['kenBurns'] as bool?) ?? true,
        sortMode: (j['sortMode'] as String?) ?? 'date',
        exportDir: (j['exportDir'] as String?) ?? '',
        filmstrip: (j['filmstrip'] as bool?) ?? true,
      );
}

/// Basit JSON veritabanı (uygulama destek klasöründe pikselhane.json).
class Store {
  final File file;
  Map<String, ItemMeta> meta = {};
  List<Album> albums = [];
  List<String> folders = [];
  Settings settings = Settings();
  Timer? _timer;

  Store._(this.file);

  static Future<Store> load() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final s = Store._(File(p.join(dir.path, 'pikselhane.json')));
    try {
      if (await s.file.exists()) {
        final j = jsonDecode(await s.file.readAsString()) as Map<String, dynamic>;
        final m = (j['meta'] as Map?) ?? const {};
        m.forEach((k, v) {
          s.meta[k.toString()] = ItemMeta.fromJson(Map<String, dynamic>.from(v as Map));
        });
        s.albums = ((j['albums'] as List?) ?? const [])
            .map((e) => Album.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        s.folders = ((j['folders'] as List?) ?? const []).map((e) => e.toString()).toList();
        if (j['settings'] != null) {
          s.settings = Settings.fromJson(Map<String, dynamic>.from(j['settings'] as Map));
        }
      }
    } catch (_) {
      // Bozuk dosya: varsayılanlarla devam et.
    }
    return s;
  }

  ItemMeta metaOf(String id) => meta[id] ?? ItemMeta();

  ItemMeta edit(String id) => meta.putIfAbsent(id, () => ItemMeta());

  void save() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), _write);
  }

  Future<void> _write() async {
    meta.removeWhere((k, v) => v.isEmpty);
    final data = jsonEncode({
      'version': 1,
      'meta': meta.map((k, v) => MapEntry(k, v.toJson())),
      'albums': albums.map((a) => a.toJson()).toList(),
      'folders': folders,
      'settings': settings.toJson(),
    });
    try {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(data, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      try {
        await file.writeAsString(data, flush: true);
      } catch (_) {}
    }
  }

  void renameKey(String oldId, String newId) {
    final m = meta.remove(oldId);
    if (m != null) meta[newId] = m;
    for (final a in albums) {
      final i = a.items.indexOf(oldId);
      if (i >= 0) a.items[i] = newId;
    }
  }
}
