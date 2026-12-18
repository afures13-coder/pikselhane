import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/image_ops.dart';
import '../services/library.dart';
import '../services/output.dart';
import '../services/pdf_maker.dart';
import '../util.dart';
import '../widgets/app_scope.dart';
import '../widgets/edited_image.dart';

// ---------------- Toplu dışa aktarma ----------------

Future<void> showExportDialog(BuildContext context, List<MediaItem> items) async {
  final imgs = items.where((m) => m.isImage).toList();
  if (imgs.isEmpty) {
    toast(context, 'Dışa aktarılacak fotoğraf yok.');
    return;
  }
  await showDialog(context: context, builder: (_) => _ExportDialog(items: imgs));
}

class _ExportDialog extends StatefulWidget {
  final List<MediaItem> items;
  const _ExportDialog({required this.items});
  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  int? _max = 1600;
  double _q = 88;
  bool _applyEdits = true;
  bool _png = false;
  String _dir = '';
  int _done = 0;
  bool _running = false;
  final List<String> _errors = [];

  @override
  void initState() {
    super.initState();
    _dir = AppScope.read(context).settings.exportDir;
  }

  Future<void> _pick() async {
    final d = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Dışa aktarma klasörü');
    if (d != null) setState(() => _dir = d);
  }

  Future<void> _run() async {
    final st = AppScope.read(context);
    setState(() {
      _running = true;
      _done = 0;
    });
    for (final m in widget.items) {
      try {
        final path = await m.resolvePath();
        if (path == null) throw Exception('dosya yok');
        final bytes = await renderEdited(path, _applyEdits ? st.edits(m) : null,
            maxSide: _max, quality: _q.round(), png: _png);
        await Output.save(bytes, '${p.basenameWithoutExtension(m.name)}.${_png ? 'png' : 'jpg'}', customDir: _dir);
      } catch (e) {
        _errors.add('${m.name}: $e');
      }
      if (!mounted) return;
      setState(() => _done++);
    }
    if (_dir.isNotEmpty) st.updateSettings((s) => s.exportDir = _dir);
    if (!mounted) return;
    Navigator.pop(context);
    toast(context,
        '${widget.items.length - _errors.length} fotoğraf dışa aktarıldı${_errors.isEmpty ? '' : ', ${_errors.length} hata'}.');
  }

  @override
  Widget build(BuildContext context) {
    final sizes = <int?, String>{640: '640 px', 1024: '1024 px', 1600: '1600 px', 2048: '2048 px', null: 'Orijinal boyut'};
    return AlertDialog(
      title: Text('${widget.items.length} fotoğrafı dışa aktar'),
      content: SizedBox(
        width: 420,
        child: _running
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                LinearProgressIndicator(value: _done / widget.items.length),
                const SizedBox(height: 12),
                Text('$_done / ${widget.items.length}'),
              ])
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('En uzun kenar'),
                Wrap(spacing: 6, children: [
                  for (final e in sizes.entries)
                    ChoiceChip(label: Text(e.value), selected: _max == e.key, onSelected: (_) => setState(() => _max = e.key)),
                ]),
                const SizedBox(height: 12),
                const Text('Biçim'),
                const SizedBox(height: 4),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('JPEG')),
                    ButtonSegment(value: true, label: Text('PNG (kayıpsız)')),
                  ],
                  selected: {_png},
                  onSelectionChanged: (v) => setState(() => _png = v.first),
                ),
                if (!_png) ...[
                  const SizedBox(height: 8),
                  Text('JPEG kalitesi: ${_q.round()}'),
                  Slider(value: _q, min: 50, max: 100, onChanged: (v) => setState(() => _q = v)),
                ],
                const Text('TIFF dosyaları da bu sayede JPEG/PNG\'ye dönüştürülebilir.', style: TextStyle(fontSize: 12)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Düzenlemeleri uygula'),
                  value: _applyEdits,
                  onChanged: (v) => setState(() => _applyEdits = v),
                ),
                const Text('Gizlilik: dışa aktarılan dosyalardan konum ve kamera (EXIF) bilgileri temizlenir.',
                    style: TextStyle(fontSize: 12)),
                if (isDesktop) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: Text(_dir.isEmpty ? 'Resimler\\Pikselhane' : _dir,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                    ),
                    TextButton(onPressed: _pick, child: const Text('Klasör seç')),
                  ]),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('Galeride Pictures/Pikselhane klasörüne kaydedilir.'),
                  ),
              ]),
      ),
      actions: _running
          ? []
          : [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
              FilledButton(onPressed: _run, child: const Text('Dışa aktar')),
            ],
    );
  }
}

// ---------------- Kopya bulucu ----------------

class DuplicatesPage extends StatefulWidget {
  const DuplicatesPage({super.key});
  @override
  State<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends State<DuplicatesPage> {
  List<List<MediaItem>>? _groups;
  String _status = 'Hazırlanıyor…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  Future<void> _scan() async {
    final st = AppScope.read(context);
    final byPath = <String, MediaItem>{};
    var i = 0;
    for (final m in st.items) {
      final path = await m.resolvePath();
      if (path != null) byPath[path] = m;
      i++;
      if (i % 100 == 0 && mounted) setState(() => _status = 'Dosyalar okunuyor… $i / ${st.items.length}');
    }
    if (mounted) setState(() => _status = 'Karşılaştırılıyor…');
    final groups = await findDuplicatePaths(byPath.keys.toList());
    if (!mounted) return;
    setState(() {
      _groups = groups.map((g) => g.map((pp) => byPath[pp]!).toList()).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final g = _groups;
    final wasted = g == null
        ? 0
        : g.fold<int>(0, (sum, grp) => sum + grp.skip(1).fold<int>(0, (s, m) => s + m.size));
    return Scaffold(
      appBar: AppBar(title: const Text('Kopya Bulucu')),
      body: g == null
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(_status),
            ]))
          : g.isEmpty
              ? const Center(child: Text('Harika! Birebir aynı kopya bulunamadı.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text('${g.length} kopya grubu bulundu · Boşa harcanan alan: ${fmtSize(wasted)}',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    const Text('Her gruptaki ilk dosya dışındakileri silebilirsiniz.'),
                    const SizedBox(height: 12),
                    for (final grp in g)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text('${grp.length} kopya · ${fmtSize(grp.first.size)} her biri')),
                              TextButton.icon(
                                onPressed: () async {
                                  final extra = grp.skip(1).toList();
                                  final ok = await confirm(context, 'Kopyalar silinsin mi?',
                                      '${extra.length} kopya ${isDesktop ? "Geri Dönüşüm Kutusu'na taşınacak" : "silinecek"}. İlki korunur.',
                                      ok: 'Sil', danger: true);
                                  if (!ok) return;
                                  await st.deleteItems(extra);
                                  setState(() => g.remove(grp));
                                },
                                icon: const Icon(Icons.delete_sweep_outlined),
                                label: const Text('Fazlalıkları sil'),
                              ),
                            ]),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 120,
                              child: ListView(scrollDirection: Axis.horizontal, children: [
                                for (final m in grp)
                                  Container(
                                    width: 150,
                                    margin: const EdgeInsets.only(right: 8),
                                    child: Column(children: [
                                      Expanded(
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(6),
                                          child: SizedBox(width: 150, child: MediaThumb(item: m, size: 150)),
                                        ),
                                      ),
                                      Text(m.folder,
                                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                                    ]),
                                  ),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                  ],
                ),
    );
  }
}

// ---------------- Ayarlar ----------------

Future<void> showSettings(BuildContext context) async {
  await showDialog(context: context, builder: (_) => const _SettingsDialog());
}

class _SettingsDialog extends StatelessWidget {
  const _SettingsDialog();

  @override
  Widget build(BuildContext context) {
    final st = AppScope.of(context);
    final s = st.settings;
    return AlertDialog(
      title: const Text('Ayarlar'),
      content: SizedBox(
        width: 480,
        child: ListView(shrinkWrap: true, children: [
          if (isDesktop) ...[
            Text('Görüntüleyici arka planı', style: Theme.of(context).textTheme.titleSmall),
            RadioListTile<String>(
              value: 'transparent',
              groupValue: s.viewerBg,
              onChanged: (v) => st.updateSettings((x) => x.viewerBg = v!),
              title: const Text('Şeffaf (Picasa tarzı)'),
              subtitle: const Text('Masaüstü ve klasörler arkada karartılmış görünür'),
            ),
            RadioListTile<String>(
              value: 'acrylic',
              groupValue: s.viewerBg,
              onChanged: (v) => st.updateSettings((x) => x.viewerBg = v!),
              title: const Text('Buzlu cam'),
              subtitle: const Text('Arka plan bulanık akrilik camla görünür (Windows 10/11)'),
            ),
            RadioListTile<String>(
              value: 'black',
              groupValue: s.viewerBg,
              onChanged: (v) => st.updateSettings((x) => x.viewerBg = v!),
              title: const Text('Düz siyah'),
            ),
            Text('Karartma: %${(s.dim * 100).round()}'),
            Slider(
              value: s.dim,
              min: 0.2,
              max: 0.95,
              onChanged: (v) => st.updateSettings((x) => x.dim = v),
            ),
            SwitchListTile(
              title: const Text('Görüntüleyicide film şeridi'),
              value: s.filmstrip,
              onChanged: (v) => st.updateSettings((x) => x.filmstrip = v),
            ),
            const Divider(),
          ],
          SwitchListTile(
            title: const Text('Koyu tema'),
            value: s.dark,
            onChanged: (v) => st.updateSettings((x) => x.dark = v),
          ),
          SwitchListTile(
            title: const Text('Slayt gösterisinde Ken Burns efekti'),
            subtitle: const Text('Fotoğraflar yavaşça yakınlaşıp kayar'),
            value: s.kenBurns,
            onChanged: (v) => st.updateSettings((x) => x.kenBurns = v),
          ),
          ListTile(
            title: const Text('Slayt süresi'),
            trailing: DropdownButton<int>(
              value: s.slideSeconds,
              items: [for (final n in [2, 3, 4, 5, 7, 10, 15]) DropdownMenuItem(value: n, child: Text('$n sn'))],
              onChanged: (v) => st.updateSettings((x) => x.slideSeconds = v ?? 4),
            ),
          ),
          if (st.hiddenCount > 0)
            ListTile(
              title: Text('${st.hiddenCount} gizlenmiş öğe'),
              trailing: TextButton(onPressed: st.unhideAll, child: const Text('Hepsini göster')),
            ),
          if (isDesktop) ...[
            const Divider(),
            Text('İzlenen klasörler', style: Theme.of(context).textTheme.titleSmall),
            for (final f in st.store.folders)
              ListTile(
                dense: true,
                leading: const Icon(Icons.folder_outlined),
                title: Text(f, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  tooltip: 'Kaldır',
                  icon: const Icon(Icons.close),
                  onPressed: () => st.removeFolder(f),
                ),
              ),
            TextButton.icon(
              onPressed: () => pickAndAddFolder(context),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Klasör ekle'),
            ),
          ],
          const Divider(),
          const ListTile(
            title: Text('Pikselhane 1.0'),
            subtitle: Text('Picasa 3 ruhunda, Türkçe ve açık kaynaklı fotoğraf yöneticisi.'),
          ),
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat'))],
    );
  }
}

Future<void> pickAndAddFolder(BuildContext context) async {
  final st = AppScope.read(context);
  final d = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Kütüphaneye klasör ekle');
  if (d != null) await st.addFolder(d);
}

// ---------------- Albüm / etiket seçici ----------------

Future<void> addToAlbumFlow(BuildContext context, List<MediaItem> items) async {
  final st = AppScope.read(context);
  final r = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        const ListTile(title: Text('Albüme ekle', style: TextStyle(fontWeight: FontWeight.bold))),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('Yeni albüm…'),
          onTap: () => Navigator.pop(ctx, '__new__'),
        ),
        for (final a in st.store.albums)
          ListTile(
            leading: const Icon(Icons.photo_album_outlined),
            title: Text(a.name),
            trailing: Text('${a.items.length}'),
            onTap: () => Navigator.pop(ctx, a.id),
          ),
      ]),
    ),
  );
  if (r == null || !context.mounted) return;
  if (r == '__new__') {
    final name = await askText(context, 'Yeni albüm', hint: 'Albüm adı', ok: 'Oluştur');
    if (name == null || name.trim().isEmpty) return;
    final a = st.createAlbum(name);
    st.addToAlbum(a, items);
    if (context.mounted) toast(context, '${items.length} öğe "${a.name}" albümüne eklendi.');
  } else {
    final a = st.albumById(r);
    if (a == null) return;
    st.addToAlbum(a, items);
    toast(context, '${items.length} öğe "${a.name}" albümüne eklendi.');
  }
}

Future<void> addTagFlow(BuildContext context, List<MediaItem> items) async {
  final st = AppScope.read(context);
  final existing = st.allTags;
  final t = await askText(context, 'Etiket ekle',
      hint: existing.isEmpty ? 'örn. tatil, aile, doğa' : 'Mevcut: ${existing.take(6).join(', ')}');
  if (t == null || t.trim().isEmpty) return;
  st.addTag(items, t);
  if (context.mounted) toast(context, '"${t.trim()}" etiketi ${items.length} öğeye eklendi.');
}

// ---------------- Fotoğraflardan PDF ----------------

Future<void> showMakePdfDialog(BuildContext context, List<MediaItem> items) async {
  final imgs = items.where((m) => m.isImage).toList();
  if (imgs.isEmpty) {
    toast(context, 'PDF için fotoğraf seçin.');
    return;
  }
  await showDialog(context: context, builder: (_) => _MakePdfDialog(items: imgs));
}

class _MakePdfDialog extends StatefulWidget {
  final List<MediaItem> items;
  const _MakePdfDialog({required this.items});
  @override
  State<_MakePdfDialog> createState() => _MakePdfDialogState();
}

class _MakePdfDialogState extends State<_MakePdfDialog> {
  final _title = TextEditingController();
  int _perPage = 1;
  bool _landscape = false;
  bool _captions = true;
  bool _running = false;
  int _done = 0;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final st = AppScope.read(context);
    setState(() => _running = true);
    try {
      final bytes = await PdfMaker.build(
        items: widget.items,
        editsOf: st.edits,
        captionOf: (m) => st.meta(m).caption,
        title: _title.text.trim(),
        perPage: _perPage,
        landscape: _landscape,
        captions: _captions,
        onProgress: (n) {
          if (mounted) setState(() => _done = n);
        },
      );
      final name = '${_title.text.trim().isEmpty ? 'fotograflar' : _title.text.trim()}_${Output.stamp()}.pdf';
      final out = await PdfMaker.saveWithDialog(bytes, name);
      if (!mounted) return;
      Navigator.pop(context);
      toast(context, out == null ? 'PDF kaydedilmedi.' : 'PDF kaydedildi: $out');
    } catch (e) {
      if (!mounted) return;
      setState(() => _running = false);
      toast(context, 'PDF oluşturulamadı: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    return AlertDialog(
      title: Text('$n fotoğraftan PDF oluştur'),
      content: SizedBox(
        width: 420,
        child: _running
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                LinearProgressIndicator(value: _done >= n ? null : _done / n),
                const SizedBox(height: 12),
                Text(_done >= n ? 'PDF hazırlanıyor…' : 'Fotoğraflar işleniyor: $_done / $n'),
              ])
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(
                  controller: _title,
                  decoration: const InputDecoration(labelText: 'Başlık (isteğe bağlı)', hintText: 'örn. Kapadokya 2026'),
                ),
                const SizedBox(height: 14),
                const Text('Sayfa başına fotoğraf'),
                Wrap(spacing: 6, children: [
                  for (final k in [1, 2, 4, 6, 12])
                    ChoiceChip(
                      label: Text(k == 12 ? '12 (temas sayfası)' : '$k'),
                      selected: _perPage == k,
                      onSelected: (_) => setState(() => _perPage = k),
                    ),
                ]),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Yatay sayfa'),
                  value: _landscape,
                  onChanged: (v) => setState(() => _landscape = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Açıklama / dosya adı yaz'),
                  value: _captions,
                  onChanged: (v) => setState(() => _captions = v),
                ),
                Text('${(n / _perPage).ceil()} sayfa, A4 boyutunda', style: const TextStyle(fontSize: 12)),
              ]),
      ),
      actions: _running
          ? []
          : [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
              FilledButton.icon(onPressed: _run, icon: const Icon(Icons.picture_as_pdf), label: const Text('Oluştur')),
            ],
    );
  }
}

// ---------------- Dosya aç ----------------

/// Fotoğraf, TIFF, video veya PDF dosyalarını seçtirip listesini döndürür.
Future<List<MediaItem>> pickMediaFiles() async {
  final r = await FilePicker.platform.pickFiles(
    allowMultiple: true,
    type: FileType.custom,
    allowedExtensions: [
      ...imageExts.map((e) => e.substring(1)),
      ...videoExts.map((e) => e.substring(1)),
      'pdf',
    ],
  );
  if (r == null) return [];
  final paths = r.files.map((f) => f.path).whereType<String>().toList();
  return LibraryService.itemsFromPaths(paths);
}
