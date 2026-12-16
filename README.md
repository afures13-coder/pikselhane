# Pikselhane

Picasa 3'ün ruhunu yaşatan, **Türkçe**, Windows (.exe) ve Android (.apk) için fotoğraf ve video yöneticisi.
Flutter ile tek kod tabanından yazılmıştır.

## İndirme
**Releases** (Sürümler) bölümünden en son sürümü indirin:
- `Pikselhane-Windows-Kurulum.exe`: Windows kurulumu
- `Pikselhane-Windows-Tasinabilir.zip`: kurulumsuz Windows sürümü
- `Pikselhane-Android.apk`: Android

Her `main` dalına gönderimde GitHub Actions üçünü de otomatik derler ve yeni sürüm yayınlar.

## Picasa'dan gelenler
- **Şeffaf fotoğraf görüntüleyici** (Windows): Fotoğraf açıldığında pencere tam ekran ve şeffaf olur; masaüstünüz
  arkada karartılmış olarak görünür. Boş alana tıklayınca kapanır. Ayarlardan *Şeffaf / Buzlu cam / Siyah* ve
  karartma oranı seçilebilir.
- **Birlikte Aç** entegrasyonu: Kurulumda işaretlerseniz Gezgin'de bir resme sağ tıklayıp Pikselhane ile açabilirsiniz.
- Klasör izleme, tarihe veya klasöre göre gruplama, küçük resim boyutu kaydırıcısı
- **Fotoğraf Tepsisi**: seçilenlerle toplu işlem
- **Tahribatsız düzenleme**: Kırp, Düzelt (eğiklik), Otomatik Kontrast, *Kendinden Emin Düzelt*, Dolgu Işığı,
  parlaklık, kontrast, doygunluk, sıcaklık, vinyet, yumuşak odak, keskinleştirme ve 11 efekt.
  Orijinal dosya hiç değişmez; istenirse düzenlenmiş kopya kaydedilir.
- Yıldızlama, açıklama ("Açıklama eklemek için tıklayın"), etiketler, albümler
- Slayt gösterisi, Kolaj (Izgara / Mozaik / Fotoğraf Yığını), toplu dışa aktarma
- Masaüstü arka planı yapma, Klasörde göster, Geri Dönüşüm Kutusu'na silme

## Ekstralar
- **Bu Gün Geçmişte**: geçmiş yıllarda bugün çekilen fotoğraflar
- **Kopya Bulucu**: birebir aynı dosyaları bulur, boşa giden alanı gösterir
- **Ken Burns** efektli slayt gösterisi
- Dışa aktarırken konum ve EXIF bilgilerinin temizlenmesi (gizlilik)
- Sürükle-bırak ile klasör ekleme, açık/koyu tema, klavye kısayolları
  (← → gezin, S yıldız, R/L döndür, E düzenle, I bilgi, F5 slayt, Del sil, Esc kapat)
- Video oynatma (kütüphanede ve görüntüleyicide)

## Geliştirme
```bash
flutter create --platforms=windows,android --org com.pikselhane --project-name pikselhane .
python tool/patch_platforms.py
flutter run -d windows
```
