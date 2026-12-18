import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat, PdfColors;
import 'package:pdf/widgets.dart' as pw;

import '../util.dart';
import 'edit_params.dart';
import 'image_ops.dart';
import 'library.dart';

/// Seçilen fotoğraflardan PDF albüm / temas sayfası üretir.
class PdfMaker {
  /// Türkçe karakterleri gösterebilen bir sistem yazı tipi bulmaya çalışır.
  static pw.Font? _font() {
    const candidates = [
      r'C:\Windows\Fonts\segoeui.ttf',
      r'C:\Windows\Fonts\arial.ttf',
      '/system/fonts/Roboto-Regular.ttf',
      '/system/fonts/NotoSans-Regular.ttf',
      '/system/fonts/DroidSans.ttf',
      '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    ];
    for (final c in candidates) {
      try {
        final f = File(c);
        if (f.existsSync()) {
          final bytes = f.readAsBytesSync();
          return pw.Font.ttf(ByteData.sublistView(bytes));
        }
      } catch (_) {}
    }
    return null;
  }

  static String _ascii(String s) {
    const m = {'ç': 'c', 'Ç': 'C', 'ğ': 'g', 'Ğ': 'G', 'ı': 'i', 'İ': 'I', 'ö': 'o', 'Ö': 'O', 'ş': 's', 'Ş': 'S', 'ü': 'u', 'Ü': 'U'};
    return s.split('').map((c) => m[c] ?? c).join();
  }

  /// [perPage]: 1, 2, 4, 6 veya 12. [onProgress] işlenen fotoğraf sayısını bildirir.
  static Future<Uint8List> build({
    required List<MediaItem> items,
    required EditParams? Function(MediaItem) editsOf,
    required String Function(MediaItem) captionOf,
    String title = '',
    int perPage = 1,
    bool landscape = false,
    bool captions = true,
    void Function(int done)? onProgress,
  }) async {
    final font = _font();
    String t(String s) => font == null ? _ascii(s) : s;
    final style = pw.TextStyle(font: font, fontSize: perPage >= 6 ? 7 : 10, color: PdfColors.grey800);
    final fmt = landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
    final maxSide = perPage == 1 ? 2400 : (perPage <= 4 ? 1600 : 900);

    final images = <pw.MemoryImage>[];
    final labels = <String>[];
    var done = 0;
    for (final m in items) {
      final path = await m.resolvePath();
      if (path == null) continue;
      try {
        final bytes = await renderEdited(path, editsOf(m), maxSide: maxSide, quality: 85);
        images.add(pw.MemoryImage(bytes));
        final cap = captionOf(m);
        labels.add(t(cap.isNotEmpty ? cap : '${m.name} · ${fmtDate(m.date)}'));
      } catch (_) {}
      done++;
      onProgress?.call(done);
    }

    final doc = pw.Document(title: title.isEmpty ? 'Pikselhane' : t(title), creator: 'Pikselhane');
    final cols = switch (perPage) { 1 => 1, 2 => landscape ? 2 : 1, 4 => 2, 6 => landscape ? 3 : 2, _ => landscape ? 4 : 3 };
    final rows = (perPage / cols).ceil();

    for (var start = 0; start < images.length; start += perPage) {
      final end = (start + perPage) > images.length ? images.length : start + perPage;
      doc.addPage(pw.Page(
        pageFormat: fmt,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) {
          final cells = <pw.Widget>[];
          for (var i = start; i < start + rows * cols; i++) {
            if (i >= end) {
              cells.add(pw.SizedBox());
              continue;
            }
            cells.add(pw.Padding(
              padding: const pw.EdgeInsets.all(6),
              child: pw.Column(children: [
                pw.Expanded(child: pw.Center(child: pw.Image(images[i], fit: pw.BoxFit.contain))),
                if (captions)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 4),
                    child: pw.Text(labels[i], style: style, maxLines: 2, textAlign: pw.TextAlign.center),
                  ),
              ]),
            ));
          }
          final grid = pw.Column(children: [
            for (var r = 0; r < rows; r++)
              pw.Expanded(
                child: pw.Row(children: [
                  for (var c = 0; c < cols; c++) pw.Expanded(child: cells[r * cols + c]),
                ]),
              ),
          ]);
          if (start == 0 && title.isNotEmpty) {
            return pw.Column(children: [
              pw.Text(t(title), style: pw.TextStyle(font: font, fontSize: 20, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 10),
              pw.Expanded(child: grid),
            ]);
          }
          return grid;
        },
      ));
    }
    return doc.save();
  }

  /// Kullanıcıya kaydetme yeri sorar ve PDF'i yazar. Kaydedilen yolu döndürür.
  static Future<String?> saveWithDialog(Uint8List bytes, String fileName) async {
    if (isDesktop) {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'PDF olarak kaydet',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (path == null) return null;
      final out = path.toLowerCase().endsWith('.pdf') ? path : '$path.pdf';
      await File(out).writeAsBytes(bytes, flush: true);
      return out;
    }
    return FilePicker.platform.saveFile(
      dialogTitle: 'PDF olarak kaydet',
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      bytes: bytes,
    );
  }
}
