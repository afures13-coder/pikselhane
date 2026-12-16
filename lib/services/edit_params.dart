import 'dart:math' as math;

/// Picasa tarzı tahribatsız düzenleme parametreleri.
/// Orijinal dosyaya dokunulmaz; bu ayarlar kütüphane veritabanında saklanır
/// ve görüntülerken anında uygulanır (Picasa'nın .picasa.ini mantığı).
class EditParams {
  int quarterTurns;
  double straighten; // derece, -15..15
  double cropL, cropT, cropR, cropB; // 0..1 (döndürülmüş görüntüye göre)
  double brightness; // -1..1
  double contrast; // -1..1
  double saturation; // -1..1
  double warmth; // -1..1
  double fillLight; // 0..1 (Dolgu Işığı)
  double levelLo, levelHi; // 0..1 (Otomatik Kontrast)
  String filter;
  double filterStrength; // 0..1
  double vignette; // 0..1
  double sharpen; // 0..1
  double softFocus; // 0..1

  EditParams({
    this.quarterTurns = 0,
    this.straighten = 0,
    this.cropL = 0,
    this.cropT = 0,
    this.cropR = 1,
    this.cropB = 1,
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.warmth = 0,
    this.fillLight = 0,
    this.levelLo = 0,
    this.levelHi = 1,
    this.filter = 'none',
    this.filterStrength = 1,
    this.vignette = 0,
    this.sharpen = 0,
    this.softFocus = 0,
  });

  EditParams copy() => EditParams.fromJson(toJson());

  bool get hasCrop => cropL > 0.001 || cropT > 0.001 || cropR < 0.999 || cropB < 0.999;

  bool get hasGeometry => quarterTurns % 4 != 0 || straighten.abs() > 0.01 || hasCrop;

  bool get hasColor =>
      brightness != 0 ||
      contrast != 0 ||
      saturation != 0 ||
      warmth != 0 ||
      fillLight != 0 ||
      levelLo > 0 ||
      levelHi < 1 ||
      (filter != 'none' && filterStrength > 0);

  bool get hasEffects => vignette > 0 || sharpen > 0 || softFocus > 0;

  bool get isIdentity => !hasGeometry && !hasColor && !hasEffects;

  Map<String, dynamic> toJson() => {
        'qt': quarterTurns,
        'st': straighten,
        'cl': cropL,
        'ct': cropT,
        'cr': cropR,
        'cb': cropB,
        'br': brightness,
        'co': contrast,
        'sa': saturation,
        'wa': warmth,
        'fl': fillLight,
        'lo': levelLo,
        'hi': levelHi,
        'fi': filter,
        'fs': filterStrength,
        'vi': vignette,
        'sh': sharpen,
        'sf': softFocus,
      };

  static double _d(Object? v, [double def = 0]) => v == null ? def : (v as num).toDouble();

  factory EditParams.fromJson(Map<String, dynamic> j) => EditParams(
        quarterTurns: (j['qt'] as num? ?? 0).toInt(),
        straighten: _d(j['st']),
        cropL: _d(j['cl']),
        cropT: _d(j['ct']),
        cropR: _d(j['cr'], 1),
        cropB: _d(j['cb'], 1),
        brightness: _d(j['br']),
        contrast: _d(j['co']),
        saturation: _d(j['sa']),
        warmth: _d(j['wa']),
        fillLight: _d(j['fl']),
        levelLo: _d(j['lo']),
        levelHi: _d(j['hi'], 1),
        filter: (j['fi'] as String?) ?? 'none',
        filterStrength: _d(j['fs'], 1),
        vignette: _d(j['vi']),
        sharpen: _d(j['sh']),
        softFocus: _d(j['sf']),
      );

  /// Döndürülmüş görüntünün köşe boşluklarını gizlemek için gereken büyütme.
  double straightenScale(double w, double h) {
    final t = straighten.abs() * math.pi / 180;
    if (t == 0 || w <= 0 || h <= 0) return 1;
    final c = math.cos(t), s = math.sin(t);
    return math.max((w * c + h * s) / w, (w * s + h * c) / h);
  }

  /// Flutter ColorFilter.matrix ile aynı biçimde 4x5 renk matrisi (ofsetler 0..255).
  /// Dışa aktarma da birebir aynı matrisi kullanır; önizleme = sonuç.
  List<double> colorMatrix() {
    var m = _id();
    if (levelLo > 0 || levelHi < 1) {
      final s = 1 / (levelHi - levelLo).clamp(0.05, 1.0).toDouble();
      m = _mul(_so(s, -levelLo * s * 255), m);
    }
    if (fillLight != 0) {
      final k = 0.3 * fillLight;
      m = _mul(_so(1 - k, k * 255), m);
    }
    if (brightness != 0) m = _mul(_so(1, brightness * 90), m);
    if (contrast != 0) {
      final c = 1 + contrast * 0.8;
      m = _mul(_so(c, 128 * (1 - c)), m);
    }
    if (saturation != 0) m = _mul(_sat(1 + saturation), m);
    if (warmth != 0) {
      m = _mul(_rgb3(_i3, [warmth * 30, warmth * 8, -warmth * 30]), m);
    }
    if (filter != 'none' && filterStrength > 0) {
      final f = filterMatrix(filter);
      if (f != null) m = _mul(_mix(f, filterStrength.clamp(0.0, 1.0).toDouble()), m);
    }
    return m.sublist(0, 20);
  }
}

const filterNames = <String, String>{
  'none': 'Yok',
  'bw': 'Siyah-Beyaz',
  'sepia': 'Sepya',
  'warm': 'Sıcaklaştır',
  'cool': 'Soğuk Ton',
  'vintage': "1960'lar",
  'vivid': 'Canlandır',
  'cross': 'Çapraz İşlem',
  'infrared': 'Kızılötesi Film',
  'duotone': 'Çift Ton',
  'lomo': 'Lomo',
  'invert': 'Negatif',
};

const _i3 = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];

List<double> _id() => <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
      0, 0, 0, 0, 1,
    ];

List<double> _mul(List<double> a, List<double> b) {
  final r = List<double>.filled(25, 0);
  for (var i = 0; i < 5; i++) {
    for (var j = 0; j < 5; j++) {
      double s = 0;
      for (var k = 0; k < 5; k++) {
        s += a[i * 5 + k] * b[k * 5 + j];
      }
      r[i * 5 + j] = s;
    }
  }
  return r;
}

List<double> _so(double s, double o) => <double>[
      s, 0, 0, 0, o,
      0, s, 0, 0, o,
      0, 0, s, 0, o,
      0, 0, 0, 1, 0,
      0, 0, 0, 0, 1,
    ];

List<double> _sat(double s) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final t = 1 - s;
  return <double>[
    lr * t + s, lg * t, lb * t, 0, 0,
    lr * t, lg * t + s, lb * t, 0, 0,
    lr * t, lg * t, lb * t + s, 0, 0,
    0, 0, 0, 1, 0,
    0, 0, 0, 0, 1,
  ];
}

List<double> _rgb3(List<double> m, [List<double> off = const [0, 0, 0]]) => <double>[
      m[0], m[1], m[2], 0, off[0],
      m[3], m[4], m[5], 0, off[1],
      m[6], m[7], m[8], 0, off[2],
      0, 0, 0, 1, 0,
      0, 0, 0, 0, 1,
    ];

List<double> _mix(List<double> m, double t) {
  final id = _id();
  return List<double>.generate(25, (i) => id[i] * (1 - t) + m[i] * t);
}

List<double>? filterMatrix(String f) {
  final sepia = _rgb3([0.393, 0.769, 0.189, 0.349, 0.686, 0.168, 0.272, 0.534, 0.131]);
  switch (f) {
    case 'bw':
      return _sat(0);
    case 'sepia':
      return sepia;
    case 'warm':
      return _mul(_rgb3(_i3, [28, 10, -22]), _sat(1.1));
    case 'cool':
      return _mul(_rgb3(_i3, [-18, 4, 30]), _sat(0.95));
    case 'vintage':
      return _mul(_rgb3(_i3, [20, 10, -10]), _mul(_so(0.85, 20), _mix(sepia, 0.55)));
    case 'vivid':
      return _mul(_so(1.1, -12.8), _sat(1.5));
    case 'cross':
      return _mul(_so(1.15, -19), _rgb3([1.1, 0, 0, 0, 1.05, 0, 0, 0, 0.8], [-10, 10, 30]));
    case 'infrared':
      return _rgb3([-0.3, 1.6, -0.3, -0.3, 1.6, -0.3, -0.3, 1.6, -0.3]);
    case 'duotone':
      return _mul(_rgb3([0.9, 0, 0, 0, 0.85, 0, 0, 0, 0.7], [20, 10, 40]), _sat(0));
    case 'lomo':
      return _mul(_rgb3(_i3, [6, 10, -12]), _mul(_so(1.25, -32), _sat(1.35)));
    case 'invert':
      return _rgb3([-1, 0, 0, 0, -1, 0, 0, 0, -1], [255, 255, 255]);
  }
  return null;
}
