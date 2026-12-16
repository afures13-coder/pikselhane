import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// Windows'a özgü kabuk işlemleri.
class WinShell {
  static bool get supported => Platform.isWindows;

  /// Masaüstü arka planı yap (Picasa: "Masaüstü olarak ayarla").
  static bool setWallpaper(String path) {
    if (!supported) return false;
    final ptr = path.toNativeUtf16();
    try {
      final r = SystemParametersInfo(
          SPI_SETDESKWALLPAPER, 0, ptr.cast(), SPIF_UPDATEINIFILE | SPIF_SENDCHANGE);
      return r != 0;
    } finally {
      calloc.free(ptr);
    }
  }

  /// Dosyayı Geri Dönüşüm Kutusu'na gönderir (kalıcı silmez).
  static bool recycle(String path) {
    if (!supported) return false;
    final op = calloc<SHFILEOPSTRUCT>();
    // pFrom çift null ile bitmeli: toNativeUtf16 bir null ekler, biz bir tane daha.
    final from = '$path\u0000'.toNativeUtf16();
    try {
      op.ref.wFunc = FO_DELETE;
      op.ref.pFrom = from;
      op.ref.fFlags = FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_SILENT | FOF_NOERRORUI;
      final r = SHFileOperation(op);
      return r == 0 && op.ref.fAnyOperationsAborted == 0;
    } finally {
      calloc.free(from);
      calloc.free(op);
    }
  }

  /// Dosyayı Gezgin'de seçili gösterir.
  static Future<void> showInExplorer(String path) async {
    if (!supported) return;
    await Process.run('explorer.exe', ['/select,', path]);
  }
}
