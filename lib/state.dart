import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'services/edit_params.dart';
import 'services/library.dart';
import 'services/store.dart';
import 'services/win_shell.dart';
import 'util.dart';

enum Section { all, favorites, videos, documents, memories, recent, edited, folder, album, tag }

class MediaGroup {
  final String title;
  final String? subtitle;
  final String? folderPath;
  final List<MediaItem> items;
  MediaGroup(this.title, this.items, {this.subtitle, this.folderPath});
}

class AppState extends ChangeNotifier {
  final Store store;
  AppState(this.store);

  List<MediaItem> items = [];
  bool loading = false;
  int scanned = 0;
  String? error;
  Section section = Section.all;
  String? sectionArg;
  String query = '';
  final Set<String> selection = {};

  List<MediaItem>? _visibleCache;
  Map<String, MediaItem>? _byId;

  Settings get settings => store.settings;
  ItemMeta meta(MediaItem m) => store.metaOf(m.id);
  EditParams? edits(MediaItem m) => store.meta[m.id]?.edits;

  @override
  void notifyListeners() {
    _visibleCache = null;
    super.notifyListeners();
  }

  void changed() {
    store.save();
    notifyListeners();
  }

  Map<String, MediaItem> get byId => _byId ??= {for (final m in items) m.id: m};

  Future<void> rescan() async {
    loading = true;
    error = null;
    scanned = 0;
    notifyListeners();
    try {
      List<MediaItem> list;
      if (isDesktop) {
        list = await LibraryService.scanFolders(store.folders, onProgress: (n) {
          scanned = n;
          notifyListeners();
        });
      } else {
        list = await LibraryService.scanAndroid();
      }
      list.sort((a, b) => b.date.compareTo(a.date));
      items = list;
      _byId = null;
      selection.removeWhere((id) => !byId.containsKey(id));
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    }
    loading = false;
    notifyListeners();
  }

  Future<void> addFolder(String path) async {
    if (store.folders.any((f) => p.equals(f, path))) return;
    // Zaten eklenmiş bir klasörün alt klasörüyse ekleme.
    if (store.folders.any((f) => p.isWithin(f, path))) return;
    store.folders.removeWhere((f) => p.isWithin(path, f));
    store.folders.add(path);
    store.save();
    await rescan();
  }

  Future<void> removeFolder(String path) async {
    store.folders.removeWhere((f) => p.equals(f, path));
    store.save();
    await rescan();
  }

  Future<void> addDropped(List<String> paths) async {
    final dirs = <String>{};
    for (final x in paths) {
      if (FileSystemEntity.isDirectorySync(x)) {
        dirs.add(x);
      } else if (kindOfPath(x) != null) {
        dirs.add(p.dirname(x));
      }
    }
    for (final d in dirs) {
      if (!store.folders.any((f) => p.equals(f, d) || p.isWithin(f, d))) {
        store.folders.removeWhere((f) => p.isWithin(d, f));
        store.folders.add(d);
      }
    }
    store.save();
    await rescan();
  }

  void setSection(Section s, [String? arg]) {
    section = s;
    sectionArg = arg;
    notifyListeners();
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  // ---- Görünür öğeler ----

  List<MediaItem> get visible => _visibleCache ??= _computeVisible();

  List<MediaItem> _computeVisible() {
    Iterable<MediaItem> it = items.where((m) => !(store.meta[m.id]?.hidden ?? false));
    final now = DateTime.now();
    switch (section) {
      case Section.all:
        break;
      case Section.favorites:
        it = it.where((m) => store.meta[m.id]?.favorite ?? false);
        break;
      case Section.videos:
        it = it.where((m) => m.isVideo);
        break;
      case Section.documents:
        it = it.where((m) => m.isPdf);
        break;
      case Section.memories:
        it = it.where((m) => m.date.month == now.month && m.date.day == now.day && m.date.year < now.year);
        break;
      case Section.recent:
        final lim = now.subtract(const Duration(days: 30));
        it = it.where((m) => m.date.isAfter(lim));
        break;
      case Section.edited:
        it = it.where((m) => !(store.meta[m.id]?.edits?.isIdentity ?? true));
        break;
      case Section.folder:
        it = it.where((m) => m.folder == sectionArg);
        break;
      case Section.album:
        final a = albumById(sectionArg);
        if (a == null) return [];
        final ids = a.items.toSet();
        it = it.where((m) => ids.contains(m.id));
        break;
      case Section.tag:
        it = it.where((m) => store.meta[m.id]?.tags.contains(sectionArg) ?? false);
        break;
    }
    final q = lowerTr(query.trim());
    if (q.isNotEmpty) {
      final albumHits = store.albums.where((a) => lowerTr(a.name).contains(q)).expand((a) => a.items).toSet();
      it = it.where((m) {
        if (lowerTr(m.name).contains(q) || lowerTr(m.folder).contains(q)) return true;
        final mt = store.meta[m.id];
        if (mt != null) {
          if (lowerTr(mt.caption).contains(q)) return true;
          if (mt.tags.any((t) => lowerTr(t).contains(q))) return true;
        }
        if (albumHits.contains(m.id)) return true;
        if (fmtMonth(m.date).toLowerCase().contains(q)) return true;
        return false;
      });
    }
    return it.toList();
  }

  List<MediaGroup> groups(List<MediaItem> list) {
    if (settings.sortMode == 'folder') {
      final map = <String, List<MediaItem>>{};
      for (final m in list) {
        map.putIfAbsent(m.folder, () => []).add(m);
      }
      final gs = map.entries
          .map((e) => MediaGroup(e.value.first.folderName, e.value,
              subtitle: '${fmtDate(e.value.first.date)} · ${e.value.length} öğe', folderPath: e.key))
          .toList();
      gs.sort((a, b) => b.items.first.date.compareTo(a.items.first.date));
      return gs;
    }
    final buckets = <List<MediaItem>>[];
    String? key;
    for (final m in list) {
      final k = '${m.date.year}-${m.date.month}';
      if (k != key) {
        key = k;
        buckets.add(<MediaItem>[]);
      }
      buckets.last.add(m);
    }
    return buckets
        .map((b) => MediaGroup(fmtMonth(b.first.date), b, subtitle: '${b.length} öğe'))
        .toList();
  }

  List<MediaItem> get memories {
    final now = DateTime.now();
    return items
        .where((m) =>
            m.isImage && m.date.month == now.month && m.date.day == now.day && m.date.year < now.year)
        .toList();
  }

  Map<String, int> get folderCounts {
    final map = <String, int>{};
    for (final m in items) {
      map[m.folder] = (map[m.folder] ?? 0) + 1;
    }
    return map;
  }

  List<String> get allTags {
    final s = <String>{};
    for (final mt in store.meta.values) {
      s.addAll(mt.tags);
    }
    final l = s.toList()..sort();
    return l;
  }

  int countWhere(bool Function(MediaItem) f) => items.where(f).length;

  // ---- Seçim (Fotoğraf Tepsisi) ----

  bool isSelected(MediaItem m) => selection.contains(m.id);

  void toggleSelect(MediaItem m) {
    if (!selection.remove(m.id)) selection.add(m.id);
    notifyListeners();
  }

  void selectOnly(MediaItem m) {
    selection
      ..clear()
      ..add(m.id);
    notifyListeners();
  }

  void selectAll(List<MediaItem> list) {
    selection.addAll(list.map((e) => e.id));
    notifyListeners();
  }

  void clearSelection() {
    selection.clear();
    notifyListeners();
  }

  List<MediaItem> get selectedItems =>
      selection.map((id) => byId[id]).whereType<MediaItem>().toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  // ---- Meta işlemleri ----

  void toggleFavorite(MediaItem m) {
    final mt = store.edit(m.id);
    mt.favorite = !mt.favorite;
    changed();
  }

  void setFavorite(Iterable<MediaItem> list, bool v) {
    for (final m in list) {
      store.edit(m.id).favorite = v;
    }
    changed();
  }

  void setCaption(MediaItem m, String c) {
    store.edit(m.id).caption = c.trim();
    changed();
  }

  void addTag(Iterable<MediaItem> list, String tag) {
    final t = tag.trim();
    if (t.isEmpty) return;
    for (final m in list) {
      store.edit(m.id).tags.add(t);
    }
    changed();
  }

  void removeTag(MediaItem m, String tag) {
    store.edit(m.id).tags.remove(tag);
    changed();
  }

  void setEdits(MediaItem m, EditParams? e) {
    store.edit(m.id).edits = (e == null || e.isIdentity) ? null : e.copy();
    changed();
  }

  void rotate(Iterable<MediaItem> list, int dir) {
    for (final m in list) {
      if (!m.isImage) continue;
      final mt = store.edit(m.id);
      final e = mt.edits?.copy() ?? EditParams();
      e.quarterTurns = (e.quarterTurns + dir) % 4;
      if (e.quarterTurns < 0) e.quarterTurns += 4;
      // Döndürmede kırpma görüntüye göre geçersizleşir; sıfırla.
      e.cropL = 0;
      e.cropT = 0;
      e.cropR = 1;
      e.cropB = 1;
      mt.edits = e.isIdentity ? null : e;
    }
    changed();
  }

  void hide(Iterable<MediaItem> list) {
    for (final m in list) {
      store.edit(m.id).hidden = true;
      selection.remove(m.id);
    }
    changed();
  }

  int get hiddenCount => store.meta.values.where((m) => m.hidden).length;

  void unhideAll() {
    for (final m in store.meta.values) {
      m.hidden = false;
    }
    changed();
  }

  /// Masaüstünde Geri Dönüşüm Kutusu'na, Android'de sistem onayıyla siler.
  Future<int> deleteItems(List<MediaItem> list) async {
    var n = 0;
    if (isDesktop) {
      for (final m in list) {
        final ok = WinShell.supported ? WinShell.recycle(m.id) : false;
        if (ok) {
          n++;
          _forget(m);
        }
      }
    } else {
      final ok = await LibraryService.deleteAssets(list.map((e) => e.id).toList());
      if (ok) {
        for (final m in list) {
          _forget(m);
        }
        n = list.length;
      }
    }
    changed();
    return n;
  }

  void _forget(MediaItem m) {
    items.remove(m);
    _byId = null;
    selection.remove(m.id);
    store.meta.remove(m.id);
    for (final a in store.albums) {
      a.items.remove(m.id);
    }
  }

  // ---- Albümler ----

  Album? albumById(String? id) {
    for (final a in store.albums) {
      if (a.id == id) return a;
    }
    return null;
  }

  Album createAlbum(String name) {
    final a = Album(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name.trim());
    store.albums.add(a);
    changed();
    return a;
  }

  void addToAlbum(Album a, Iterable<MediaItem> list) {
    for (final m in list) {
      if (!a.items.contains(m.id)) a.items.add(m.id);
    }
    changed();
  }

  void removeFromAlbum(Album a, Iterable<MediaItem> list) {
    for (final m in list) {
      a.items.remove(m.id);
    }
    changed();
  }

  void renameAlbum(Album a, String name) {
    a.name = name.trim();
    changed();
  }

  void deleteAlbum(Album a) {
    store.albums.remove(a);
    if (section == Section.album && sectionArg == a.id) section = Section.all;
    changed();
  }

  // ---- Ayarlar ----

  void updateSettings(void Function(Settings s) f) {
    f(settings);
    changed();
  }
}
