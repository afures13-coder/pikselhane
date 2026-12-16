import 'dart:io';

const trMonths = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];

String two(int n) => n.toString().padLeft(2, '0');
String fmtMonth(DateTime d) => '${trMonths[d.month - 1]} ${d.year}';
String fmtDate(DateTime d) => '${d.day} ${trMonths[d.month - 1]} ${d.year}';
String fmtDateTime(DateTime d) => '${fmtDate(d)}  ${two(d.hour)}:${two(d.minute)}';

String fmtSize(int b) {
  if (b <= 0) return '-';
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

String fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

bool get isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

String lowerTr(String s) => s
    .replaceAll('I', 'ı')
    .replaceAll('İ', 'i')
    .toLowerCase();

String yearsAgo(DateTime d) {
  final n = DateTime.now().year - d.year;
  return n <= 0 ? 'Bu yıl' : '$n yıl önce';
}
