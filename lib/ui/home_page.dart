import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/library.dart';
import '../services/win_shell.dart';
import '../state.dart';
import '../util.dart';
import '../widgets/app_scope.dart';
import '../widgets/edited_image.dart';
import 'collage_page.dart';
import 'compare_page.dart';
import 'editor_page.dart';
import 'slideshow_page.dart';
import 'tools.dart';
import 'viewer_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _search = TextEditingController();
  bool _dragging = false;
  int? _anchor;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(List<MediaItem> list, int i) {
    final page = ViewerPage(items: list, initial: i);
    Navigator.of(context).push(isDesktop ? instantRoute(page) : MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _openFiles() async {
    final items = await pickMediaFiles();
    if (items.isEmpty || !mounted) return;
    _open(items, 0);
  }

  void _slideshow(List<MediaItem> list) {
    final imgs = list.where((m) => m.isImage).toList();
    if (imgs.isEmpty) {
      toast(context, 'Slayt gösterisi için fotoğraf yok.');
      return;
    }
    Navigator.of(context).push(instantRoute(SlideshowPage(items: imgs)));
  }

  void _onTileTap(AppState st, List<MediaItem> list, int i) {
    final m = list[i];
    if (isDesktop) {
      final kb = HardwareKeyboard.instance;
      if (kb.isShiftPressed && _anchor != null && _anchor! < list.length) {
        final a = _anchor!, b = i;
        st.selectAll(list.sublist(a < b ? a : b, (a < b ? b : a) + 1));
        return;
      }
      if (kb.isControlPressed || kb.isMetaPressed) {
        st.toggleSelect(m);
      } else {
        st.selectOnly(m);
      }
      _anchor = i;
    } else {
      if (st.selection.isNotEmpty) {
        st.toggleSelect(m);
      } else {
        _open(list, i);
      }
    }
  }

  Future<void> _contextMenu(AppState st, List<MediaItem> list, int i, Offset pos) async {
    final m = list[i];
    if (!st.isSelected(m)) st.selectOnly(m);
    final targets = st.selectedItems;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final r = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(pos & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        const PopupMenuItem(value: 'open', child: Text('Aç')),
        if (m.isImage) const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
        PopupMenuItem(value: 'fav', child: Text(st.meta(m).favorite ? 'Yıldızı kaldır' : 'Yıldızla')),
        const PopupMenuItem(value: 'album', child: Text('Albüme ekle…')),
        const PopupMenuItem(value: 'tag', child: Text('Etiket ekle…')),
        const PopupMenuItem(value: 'rl', child: Text('Sola döndür')),
        const PopupMenuItem(value: 'rr', child: Text('Sağa döndür')),
        if (WinShell.supported) const PopupMenuItem(value: 'explorer', child: Text('Klasörde göster')),
        if (WinShell.supported && m.isImage) const PopupMenuItem(value: 'wall', child: Text('Masaüstü arka planı yap')),
        const PopupMenuItem(value: 'hide', child: Text('Kütüphaneden gizle')),
        const PopupMenuItem(value: 'delete', child: Text('Sil…')),
      ],
    );
    if (!mounted || r == null) return;
    switch (r) {
      case 'open':
        _open(list, i);
        break;
      case 'edit':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorPage(item: m)));
        break;
      case 'fav':
        st.setFavorite(targets, !st.meta(m).favorite);
        break;
      case 'album':
        await addToAlbumFlow(context, targets);
        break;
      case 'tag':
        await addTagFlow(context, targets);
        break;
      case 'rl':
        st.rotate(targets, -1);
        break;
      case 'rr':
        st.rotate(targets, 1);
        break;
      case 'explorer':
        await WinShell.showInExplorer(m.id);
        break;
      case 'wall':
        final ok = WinShell.setWallpaper(m.id);
        if (mounted) toast(context, ok ? 'Masaüstü arka planı ayarlandı.' : 'Ayarlanamadı.');
        break;
      case 'hide':
        st.hide(targets);
        if (mounted) toast(context, '${targets.length} öğe gizlendi (Ayarlar’dan geri alınabilir).');
        break;
      case 'delete':
        await _delete(st, targets);
        break;
    }
  }

  Future<void> _delete(AppState st, List<MediaItem> list) async {
    final ok = await confirm(
      context,
      '${list.length} öğe silinsin mi?',
      isDesktop ? 'Dosyalar Geri Dönüşüm Kutusu\'na taşınacak.' : 'Dosyalar cihazdan silinecek.',
      ok: 'Sil',
      danger: true,
    );
    if (!ok) return;
    final n = await st.deleteItems(list);
    if (mounted) toast(context, '$n öğe silindi.');
  }

  String _sectionTitle(AppState st) {
    switch (st.section) {
      case Section.all:
        return 'Tüm Fotoğraflar';
      case Section.favorites:
        return 'Yıldızlılar';
      case Section.videos:
        return 'Videolar';
      case Section.documents:
        return 'PDF Belgeleri';
      case Section.memories:
        return 'Bu Gün Geçmişte';
      case Section.recent:
        return 'Son 30 Gün';
      case Section.edited:
        return 'Düzenlenenler';
      case Section.folder:
        final f = st.sectionArg ?? '';
        final i = f.replaceAll('\\', '/').lastIndexOf('/');
        return i >= 0 ? f.substring(i + 1) : f;
      case Section.album:
        return st.albumById(st.sectionArg)?.name ?? 'Albüm';
      case Section.tag:
        return '#${st.sectionArg}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final wide = MediaQuery.of(context).size.width > 900;
    final content = Column(children: [
      if (wide) _toolbar(st),
      Expanded(child: _content(st)),
      if (st.selection.isNotEmpty) _tray(st),
    ]);

    Widget body = wide
        ? Row(children: [
            SizedBox(width: 260, child: _Sidebar(onNavigate: () {})),
            const VerticalDivider(width: 1),
            Expanded(child: content),
          ])
        : content;

    if (isDesktop) {
      body = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (d) {
          setState(() => _dragging = false);
          st.addDropped(d.files.map((f) => f.path).toList());
        },
        child: Stack(children: [
          Positioned.fill(child: body),
          if (_dragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Theme.of(context).colorScheme.primary.withOpacity(0.15),
                  child: Center(
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('Klasörü kütüphaneye eklemek için bırakın',
                            style: Theme.of(context).textTheme.titleLarge),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
    }

    body = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () => st.selectAll(st.visible),
        const SingleActivator(LogicalKeyboardKey.keyO, control: true): _openFiles,
        const SingleActivator(LogicalKeyboardKey.escape): st.clearSelection,
        const SingleActivator(LogicalKeyboardKey.delete): () {
          if (st.selection.isNotEmpty) _delete(st, st.selectedItems);
        },
        const SingleActivator(LogicalKeyboardKey.f5): () => _slideshow(st.visible),
      },
      child: Focus(autofocus: true, child: body),
    );

    return Scaffold(
      appBar: wide
          ? null
          : AppBar(
              title: st.selection.isNotEmpty ? Text('${st.selection.length} seçili') : _searchField(st, compact: true),
              actions: [
                if (st.selection.isNotEmpty)
                  IconButton(onPressed: st.clearSelection, icon: const Icon(Icons.close))
                else ...[
                  IconButton(
                    tooltip: 'Slayt gösterisi',
                    onPressed: () => _slideshow(st.visible),
                    icon: const Icon(Icons.slideshow),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'open') _openFiles();
                      if (v == 'sort') st.updateSettings((s) => s.sortMode = s.sortMode == 'date' ? 'folder' : 'date');
                      if (v == 'settings') showSettings(context);
                      if (v == 'refresh') st.rescan();
                      if (v == 'dups') {
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DuplicatesPage()));
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'open', child: Text('Dosya aç (fotoğraf, TIFF, PDF, video)')),
                      PopupMenuItem(
                          value: 'sort',
                          child: Text(st.settings.sortMode == 'date' ? 'Klasöre göre grupla' : 'Tarihe göre grupla')),
                      const PopupMenuItem(value: 'dups', child: Text('Kopya bulucu')),
                      const PopupMenuItem(value: 'refresh', child: Text('Yenile')),
                      const PopupMenuItem(value: 'settings', child: Text('Ayarlar')),
                    ],
                  ),
                ],
              ],
            ),
      drawer: wide ? null : Drawer(child: SafeArea(child: _Sidebar(onNavigate: () => Navigator.pop(context)))),
      body: body,
    );
  }

  Widget _searchField(AppState st, {bool compact = false}) {
    return SizedBox(
      height: 40,
      child: TextField(
        controller: _search,
        onChanged: st.setQuery,
        decoration: InputDecoration(
          hintText: 'Ara: ad, klasör, etiket, açıklama, ay…',
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: st.query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, size: 18),
                  onPressed: () {
                    _search.clear();
                    st.setQuery('');
                  },
                ),
          filled: true,
          isDense: true,
          contentPadding: EdgeInsets.zero,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
        ),
      ),
    );
  }

  Widget _toolbar(AppState st) {
    final s = st.settings;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(children: [
        Expanded(child: _searchField(st)),
        const SizedBox(width: 12),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'date', label: Text('Tarih'), icon: Icon(Icons.calendar_month, size: 18)),
            ButtonSegment(value: 'folder', label: Text('Klasör'), icon: Icon(Icons.folder_outlined, size: 18)),
          ],
          selected: {s.sortMode},
          onSelectionChanged: (v) => st.updateSettings((x) => x.sortMode = v.first),
        ),
        const SizedBox(width: 8),
        const Icon(Icons.photo_size_select_small, size: 18),
        SizedBox(
          width: 120,
          child: Slider(
            value: s.thumbSize,
            min: 90,
            max: 320,
            onChanged: (v) => st.updateSettings((x) => x.thumbSize = v),
          ),
        ),
        IconButton(
          tooltip: 'Slayt gösterisi',
          onPressed: () => _slideshow(st.visible),
          icon: const Icon(Icons.play_circle_outline),
        ),
        IconButton(
            tooltip: 'Dosya aç (Ctrl+O): fotoğraf, TIFF, PDF, video',
            onPressed: _openFiles,
            icon: const Icon(Icons.file_open_outlined)),
        IconButton(tooltip: 'Yenile', onPressed: st.rescan, icon: const Icon(Icons.refresh)),
        IconButton(
          tooltip: s.dark ? 'Açık tema' : 'Koyu tema',
          onPressed: () => st.updateSettings((x) => x.dark = !x.dark),
          icon: Icon(s.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
        ),
        IconButton(tooltip: 'Ayarlar', onPressed: () => showSettings(context), icon: const Icon(Icons.settings_outlined)),
      ]),
    );
  }

  Widget _content(AppState st) {
    final theme = Theme.of(context);
    if (st.loading && st.items.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(st.scanned > 0 ? 'Taranıyor… ${st.scanned} öğe bulundu' : 'Kütüphane taranıyor…'),
        ]),
      );
    }
    if (st.error != null && st.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 8),
            Text(st.error!, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: st.rescan, child: const Text('Tekrar dene')),
          ]),
        ),
      );
    }
    if (isDesktop && st.store.folders.isEmpty) return _welcome(st);

    final list = st.visible;
    final groups = st.groups(list);
    final size = st.settings.thumbSize;
    final showMemories = st.section == Section.all && st.query.isEmpty && st.memories.isNotEmpty;

    final slivers = <Widget>[
      if (st.loading) const SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 2)),
      if (showMemories) SliverToBoxAdapter(child: _memories(st)),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            Expanded(
              child: Text(_sectionTitle(st), style: theme.textTheme.headlineSmall, overflow: TextOverflow.ellipsis),
            ),
            Text('${list.length} öğe', style: theme.textTheme.bodyMedium),
            const SizedBox(width: 8),
            if (list.isNotEmpty)
              TextButton(onPressed: () => st.selectAll(list), child: const Text('Tümünü seç')),
            if (st.section == Section.album) ...[
              IconButton(
                tooltip: 'Albümü yeniden adlandır',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final a = st.albumById(st.sectionArg);
                  if (a == null) return;
                  final n = await askText(context, 'Albümü yeniden adlandır', initial: a.name);
                  if (n != null && n.trim().isNotEmpty) st.renameAlbum(a, n);
                },
              ),
              IconButton(
                tooltip: 'Albümü sil',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final a = st.albumById(st.sectionArg);
                  if (a == null) return;
                  final ok = await confirm(context, 'Albüm silinsin mi?',
                      '"${a.name}" albümü silinecek. Fotoğraflarınız silinmez.', ok: 'Sil', danger: true);
                  if (ok) st.deleteAlbum(a);
                },
              ),
            ],
          ]),
        ),
      ),
      if (list.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Text(st.query.isNotEmpty ? 'Aramanızla eşleşen öğe yok.' : 'Burada henüz bir şey yok.',
                style: theme.textTheme.bodyLarge),
          ),
        ),
    ];

    for (final g in groups) {
      slivers.add(SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
          child: Row(children: [
            Icon(g.folderPath != null ? Icons.folder : Icons.calendar_today, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(g.title,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 10),
            if (g.subtitle != null) Text(g.subtitle!, style: theme.textTheme.bodySmall),
            const Spacer(),
            IconButton(
              tooltip: 'Bu grubu slayt olarak oynat',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.play_arrow, size: 20),
              onPressed: () => _slideshow(g.items),
            ),
            IconButton(
              tooltip: 'Grubu seç',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.select_all, size: 20),
              onPressed: () => st.selectAll(g.items),
            ),
            if (g.folderPath != null && WinShell.supported)
              IconButton(
                tooltip: 'Klasörü aç',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.open_in_new, size: 18),
                onPressed: () => WinShell.showInExplorer(g.items.first.id),
              ),
          ]),
        ),
      ));
      slivers.add(SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: size,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
          ),
          delegate: SliverChildBuilderDelegate(
            (ctx, j) {
              final m = g.items[j];
              return _Tile(
                item: m,
                size: size,
                onTap: () => _onTileTap(st, list, list.indexOf(m)),
                onDoubleTap: isDesktop ? () => _open(list, list.indexOf(m)) : null,
                onLongPress: () => st.toggleSelect(m),
                onSecondary: isDesktop ? (pos) => _contextMenu(st, list, list.indexOf(m), pos) : null,
              );
            },
            childCount: g.items.length,
          ),
        ),
      ));
    }
    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 40)));

    return Scrollbar(child: CustomScrollView(slivers: slivers));
  }

  Widget _welcome(AppState st) {
    final pics = LibraryService.defaultPicturesDir();
    final t = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.photo_library_outlined, size: 80, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text('Pikselhane\'ye hoş geldiniz', style: t.headlineMedium),
            const SizedBox(height: 8),
            const Text(
              'Fotoğraflarınızın bulunduğu klasörleri ekleyin. Pikselhane onları tarar, tarihe ve klasöre göre düzenler. '
              'Dosyalarınız asla taşınmaz ya da değiştirilmez.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (pics != null)
              FilledButton.icon(
                onPressed: () => st.addFolder(pics),
                icon: const Icon(Icons.image_outlined),
                label: const Text('"Resimler" klasörümü ekle'),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => pickAndAddFolder(context),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Başka bir klasör seç…'),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _openFiles,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Tek bir dosya aç (fotoğraf, TIFF, PDF)'),
            ),
            const SizedBox(height: 16),
            Text('İpucu: Bir klasörü bu pencereye sürükleyip bırakabilirsiniz.', style: t.bodySmall),
          ]),
        ),
      ),
    );
  }

  Widget _memories(AppState st) {
    final mem = st.memories;
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(colors: [
          theme.colorScheme.primaryContainer,
          theme.colorScheme.tertiaryContainer,
        ]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.auto_awesome),
          const SizedBox(width: 8),
          Expanded(child: Text('Bu gün geçmişte · ${fmtDate(DateTime.now()).split(' ').take(2).join(' ')}',
              style: theme.textTheme.titleMedium)),
          TextButton(onPressed: () => _slideshow(mem), child: const Text('Anıları oynat')),
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 130,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: mem.length,
            itemBuilder: (ctx, i) => GestureDetector(
              onTap: () => _open(mem, i),
              child: Container(
                width: 130,
                margin: const EdgeInsets.only(right: 8),
                child: Stack(fit: StackFit.expand, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: MediaThumb(item: mem[i], edits: st.edits(mem[i]), size: 130),
                  ),
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                      child: Text(yearsAgo(mem[i].date), style: const TextStyle(color: Colors.white, fontSize: 11)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _tray(AppState st) {
    final sel = st.selectedItems;
    final theme = Theme.of(context);
    Widget act(IconData i, String label, VoidCallback f) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: TextButton.icon(onPressed: f, icon: Icon(i, size: 20), label: Text(label)),
        );
    return Material(
      elevation: 8,
      color: theme.colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            Tooltip(
              message: 'Fotoğraf Tepsisi',
              child: SizedBox(
                width: 160,
                height: 48,
                child: Stack(children: [
                  for (var i = 0; i < sel.length && i < 5; i++)
                    Positioned(
                      left: i * 22.0,
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 2),
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: MediaThumb(item: sel[i], edits: st.edits(sel[i]), size: 48),
                      ),
                    ),
                ]),
              ),
            ),
            Text('${sel.length} seçili', style: theme.textTheme.titleSmall),
            const SizedBox(width: 8),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Row(children: [
                  act(Icons.slideshow, 'Slayt', () => _slideshow(sel)),
                  act(Icons.star_outline, 'Yıldızla', () => st.setFavorite(sel, !sel.every((m) => st.meta(m).favorite))),
                  act(Icons.photo_album_outlined, 'Albüme ekle', () => addToAlbumFlow(context, sel)),
                  act(Icons.sell_outlined, 'Etiketle', () => addTagFlow(context, sel)),
                  act(Icons.dashboard_customize_outlined, 'Kolaj', () {
                    if (sel.where((m) => m.isImage).length < 2) {
                      toast(context, 'Kolaj için en az 2 fotoğraf seçin.');
                      return;
                    }
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CollagePage(items: sel)));
                  }),
                  if (sel.length == 2 && sel.every((m) => m.isImage))
                    act(Icons.compare, 'Karşılaştır', () {
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ComparePage(a: sel[0], b: sel[1])));
                    }),
                  act(Icons.picture_as_pdf_outlined, 'PDF yap', () => showMakePdfDialog(context, sel)),
                  act(Icons.ios_share, 'Dışa aktar', () => showExportDialog(context, sel)),
                  act(Icons.rotate_right, 'Döndür', () => st.rotate(sel, 1)),
                  if (st.section == Section.album)
                    act(Icons.remove_circle_outline, 'Albümden çıkar', () {
                      final a = st.albumById(st.sectionArg);
                      if (a != null) st.removeFromAlbum(a, sel);
                    }),
                  act(Icons.delete_outline, 'Sil', () => _delete(st, sel)),
                  IconButton(tooltip: 'Seçimi temizle', onPressed: st.clearSelection, icon: const Icon(Icons.close)),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final MediaItem item;
  final double size;
  final VoidCallback onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback onLongPress;
  final void Function(Offset)? onSecondary;

  const _Tile({
    required this.item,
    required this.size,
    required this.onTap,
    required this.onDoubleTap,
    required this.onLongPress,
    required this.onSecondary,
  });

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final mt = st.meta(item);
    final sel = st.isSelected(item);
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      onLongPress: onLongPress,
      onSecondaryTapUp: onSecondary == null ? null : (d) => onSecondary!(d.globalPosition),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.all(sel ? 6 : 0),
          decoration: BoxDecoration(
            color: sel ? scheme.primary.withOpacity(0.25) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Stack(fit: StackFit.expand, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(sel ? 6 : 8),
              child: Container(
                color: scheme.surfaceContainerHighest.withOpacity(0.35),
                child: MediaThumb(item: item, edits: mt.edits, size: size),
              ),
            ),
            if (item.isVideo)
              const Positioned(
                left: 6,
                bottom: 6,
                child: CircleAvatar(
                  radius: 13,
                  backgroundColor: Colors.black54,
                  child: Icon(Icons.play_arrow, color: Colors.white, size: 18),
                ),
              ),
            if (mt.favorite)
              const Positioned(
                right: 6,
                bottom: 6,
                child: Icon(Icons.star, color: Colors.amber, size: 20, shadows: [Shadow(blurRadius: 4)]),
              ),
            if (mt.edits != null)
              const Positioned(
                right: 6,
                top: 6,
                child: Icon(Icons.auto_fix_high, color: Colors.white, size: 16, shadows: [Shadow(blurRadius: 4)]),
              ),
            if (sel)
              Positioned(
                left: 4,
                top: 4,
                child: CircleAvatar(
                  radius: 11,
                  backgroundColor: scheme.primary,
                  child: Icon(Icons.check, size: 15, color: scheme.onPrimary),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final VoidCallback onNavigate;
  const _Sidebar({required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final theme = Theme.of(context);
    final folders = st.folderCounts.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    final tags = st.allTags;
    final favCount = st.countWhere((m) => st.meta(m).favorite);
    final vidCount = st.countWhere((m) => m.isVideo);
    final pdfCount = st.countWhere((m) => m.isPdf);
    final memCount = st.memories.length;

    Widget tile(IconData icon, String label, Section s, {String? arg, int? count, Widget? trailing}) {
      final active = st.section == s && st.sectionArg == arg;
      return ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        selected: active,
        selectedTileColor: theme.colorScheme.primary.withOpacity(0.12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(icon, size: 20),
        title: Text(label, overflow: TextOverflow.ellipsis),
        trailing: trailing ?? (count == null ? null : Text('$count', style: theme.textTheme.bodySmall)),
        onTap: () {
          st.setSection(s, arg);
          onNavigate();
        },
      );
    }

    Widget header(String t, {Widget? action}) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
          child: Row(children: [
            Expanded(
              child: Text(t.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.2, color: theme.colorScheme.primary)),
            ),
            if (action != null) action,
          ]),
        );

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(children: [
              Icon(Icons.camera, color: theme.colorScheme.primary, size: 30),
              const SizedBox(width: 10),
              Text('Pikselhane', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            ]),
          ),
          header('Kütüphane'),
          tile(Icons.photo_library_outlined, 'Tüm Fotoğraflar', Section.all, count: st.items.length),
          tile(Icons.star_outline, 'Yıldızlılar', Section.favorites, count: favCount),
          tile(Icons.movie_outlined, 'Videolar', Section.videos, count: vidCount),
          if (pdfCount > 0) tile(Icons.picture_as_pdf_outlined, 'PDF Belgeleri', Section.documents, count: pdfCount),
          tile(Icons.history, 'Bu Gün Geçmişte', Section.memories, count: memCount),
          tile(Icons.schedule, 'Son 30 Gün', Section.recent),
          tile(Icons.auto_fix_high, 'Düzenlenenler', Section.edited),
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            leading: const Icon(Icons.content_copy_outlined, size: 20),
            title: const Text('Kopya Bulucu'),
            onTap: () {
              onNavigate();
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DuplicatesPage()));
            },
          ),
          header('Albümler',
              action: IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Yeni albüm',
                icon: const Icon(Icons.add, size: 18),
                onPressed: () async {
                  final n = await askText(context, 'Yeni albüm', hint: 'Albüm adı', ok: 'Oluştur');
                  if (n != null && n.trim().isNotEmpty) {
                    final a = st.createAlbum(n);
                    st.setSection(Section.album, a.id);
                  }
                },
              )),
          if (st.store.albums.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text('Henüz albüm yok. Fotoğrafları seçip "Albüme ekle" deyin.', style: theme.textTheme.bodySmall),
            ),
          for (final a in st.store.albums)
            tile(Icons.photo_album_outlined, a.name, Section.album, arg: a.id, count: a.items.length),
          if (tags.isNotEmpty) ...[
            header('Etiketler'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in tags)
                  ChoiceChip(
                    label: Text(t),
                    selected: st.section == Section.tag && st.sectionArg == t,
                    onSelected: (_) {
                      st.setSection(Section.tag, t);
                      onNavigate();
                    },
                  ),
              ]),
            ),
          ],
          header('Klasörler',
              action: isDesktop
                  ? IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Klasör ekle',
                      icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                      onPressed: () => pickAndAddFolder(context),
                    )
                  : null),
          for (final f in folders)
            tile(Icons.folder_outlined, _shortName(f.key), Section.folder, arg: f.key, count: f.value),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  String _shortName(String f) {
    final s = f.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final i = s.lastIndexOf('/');
    final n = i >= 0 ? s.substring(i + 1) : s;
    return n.isEmpty ? f : n;
  }
}
