const List<String> pazarcikDeliveryNeighborhoods = [
  '15 Temmuz Mahallesi',
  'Ahmet Bozdağ Mahallesi',
  'Akçakoyunlu Mahallesi',
  'Akçalar Mahallesi',
  'Akdemir Mahallesi',
  'Armutlu Mahallesi',
  'Aşağımülk Mahallesi',
  'Bağdınısağır Mahallesi',
  'Beşçeşme Mahallesi',
  'Bölükçam Mahallesi',
  'Büyüknacar Fatih Mahallesi',
  'Büyüknacar Kocadere Mahallesi',
  'Büyüknacar Merkez Mahallesi',
  'Camlıca Mahallesi',
  'Cengiztopel Mahallesi',
  'Cimikanlı Mahallesi',
  'Çamlıtepe Mahallesi',
  'Çiçek Mahallesi',
  'Çiçekalanı Mahallesi',
  'Çiğdemtepe Mahallesi',
  'Çöçelli Mahallesi',
  'Damlataş Mahallesi',
  'Dedepaşa Mahallesi',
  'Eğlen Mahallesi',
  'Eğrice Mahallesi',
  'Emiroğlu Mahallesi',
  'Evri Pınarbaşı Mahallesi',
  'Evri Taşbiçme Mahallesi',
  'Fatih Mahallesi',
  'Ganidağıketiler Mahallesi',
  'Göçer Mahallesi',
  'Göynük Mahallesi',
  'Hanobası Mahallesi',
  'Harmancık Mahallesi',
  'Hasankoca Mahallesi',
  'Hürriyet Mahallesi',
  'İncirli Mahallesi',
  'Kadıncık Mahallesi',
  'Karaağaç Mahallesi',
  'Karabıyıklı Mahallesi',
  'Karaçay Mahallesi',
  'Karagöl Mahallesi',
  'Karahüyük Mahallesi',
  'Keleş Mahallesi',
  'Kızkapanlı Mahallesi',
  'Kizirli Mahallesi',
  'Kuzeykent Mahallesi',
  'Mehmet Emin Arıkoğlu Mahallesi',
  'Memiş Özdal Mahallesi',
  'Memişkahya Mahallesi',
  'Menderes Mahallesi',
  'Mezere Mahallesi',
  'Musolar Mahallesi',
  'Narlı Bahçeli Evler Mahallesi',
  'Narlı Cumhuriyet Mahallesi',
  'Narlı İsmetpaşa Mahallesi',
  'Nefsidoğanlı Mahallesi',
  'Osmandede Mahallesi',
  'Ördekdede Mahallesi',
  'Sadakalar Mahallesi',
  'Sakarkaya Mahallesi',
  'Salmanlı Mahallesi',
  'Salmanıpak Mahallesi',
  'Sarıerik Mahallesi',
  'Sarıl Mahallesi',
  'Soku Mahallesi',
  'Sultanlar Mahallesi',
  'Şahintepe Mahallesi',
  'Şallıuşağı Mahallesi',
  'Şehit Nurettin Ademoğlu Mahallesi',
  'Taşdemir Mahallesi',
  'Tetirlik Mahallesi',
  'Tilkiler Mahallesi',
  'Turunçul Mahallesi',
  'Ufacıklı Mahallesi',
  'Ulubahçe Mahallesi',
  'Yarbaşı Mahallesi',
  'Yeşilkent Mahallesi',
  'Yiğitler Mahallesi',
  'Yolboyu Mahallesi',
  'Yukarıhöcüklü Mahallesi',
  'Yukarımülk Mahallesi',
  'Yumaklıcerit Bağlar Mahallesi',
  'Yumaklıcerit Cumhuriyet Mahallesi',
];

/// Pazarcık ilçe merkezindeki yoğun sipariş alan mahalleler (tek tıkla toplu ekleme için).
const List<String> pazarcikCenterNeighborhoods = [
  '15 Temmuz Mahallesi',
  'Ahmet Bozdağ Mahallesi',
  'Bağdınısağır Mahallesi',
  'Cengiztopel Mahallesi',
  'Çiğdemtepe Mahallesi',
  'Fatih Mahallesi',
  'Hürriyet Mahallesi',
  'Kuzeykent Mahallesi',
  'Mehmet Emin Arıkoğlu Mahallesi',
  'Memiş Özdal Mahallesi',
  'Menderes Mahallesi',
  'Şehit Nurettin Ademoğlu Mahallesi',
];

/// Mahalle bazlı teslimat kuralı (Yemeksepeti tarzı özelleştirme).
class DeliveryZoneRule {
  final String neighborhood;
  final double minOrder;
  final double deliveryFee;
  final double freeDeliveryOver; // 0 ise ücretsiz alt limit yok
  final int estimatedMinutes;
  final bool isActive;

  const DeliveryZoneRule({
    required this.neighborhood,
    this.minOrder = 0,
    this.deliveryFee = 0,
    this.freeDeliveryOver = 0,
    this.estimatedMinutes = 30,
    this.isActive = true,
  });

  /// Verilen sepet ara toplamına göre efektif kurye ücretini hesaplar.
  double computeDeliveryFee(double subtotal) {
    if (deliveryFee <= 0) return 0;
    if (freeDeliveryOver > 0 && subtotal >= freeDeliveryOver) return 0;
    return deliveryFee;
  }

  DeliveryZoneRule copyWith({
    String? neighborhood,
    double? minOrder,
    double? deliveryFee,
    double? freeDeliveryOver,
    int? estimatedMinutes,
    bool? isActive,
  }) {
    return DeliveryZoneRule(
      neighborhood: neighborhood ?? this.neighborhood,
      minOrder: minOrder ?? this.minOrder,
      deliveryFee: deliveryFee ?? this.deliveryFee,
      freeDeliveryOver: freeDeliveryOver ?? this.freeDeliveryOver,
      estimatedMinutes: estimatedMinutes ?? this.estimatedMinutes,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toMap() => {
        'neighborhood': neighborhood,
        'minOrder': minOrder,
        'deliveryFee': deliveryFee,
        'freeDeliveryOver': freeDeliveryOver,
        'estimatedMinutes': estimatedMinutes,
        'isActive': isActive,
      };

  static DeliveryZoneRule? fromDynamic(Object? raw) {
    double asD(dynamic v, double fb) =>
        v is num ? v.toDouble() : double.tryParse('$v'.replaceAll(',', '.')) ?? fb;
    int asI(dynamic v, int fb) =>
        v is num ? v.toInt() : int.tryParse('$v') ?? fb;

    if (raw is Map) {
      final name =
          (raw['neighborhood'] ?? raw['mahalle'] ?? raw['name'] ?? '')
              .toString()
              .trim();
      if (name.isEmpty || name.toLowerCase() == 'null') return null;
      return DeliveryZoneRule(
        neighborhood: name,
        minOrder: asD(raw['minOrder'] ?? raw['minOrderAmount'], 0),
        deliveryFee: asD(raw['deliveryFee'] ?? raw['courierFee'], 0),
        freeDeliveryOver: asD(raw['freeDeliveryOver'], 0),
        estimatedMinutes: asI(raw['estimatedMinutes'] ?? raw['etaMinutes'], 30),
        isActive: raw['isActive'] != false,
      );
    }

    final name = raw?.toString().trim() ?? '';
    if (name.isEmpty || name.toLowerCase() == 'null') return null;
    return DeliveryZoneRule(neighborhood: name);
  }
}

/// Firestore'daki `deliveryZones` alanından tüm mahalle kurallarını okur.
List<DeliveryZoneRule> readDeliveryZoneRules(Object? rawZones,
    {bool onlyActive = true}) {
  if (rawZones is! Iterable) return const [];
  final map = <String, DeliveryZoneRule>{};
  for (final item in rawZones) {
    final rule = DeliveryZoneRule.fromDynamic(item);
    if (rule == null) continue;
    if (onlyActive && !rule.isActive) continue;
    map[rule.neighborhood] = rule;
  }
  final list = map.values.toList()
    ..sort((a, b) => a.neighborhood.compareTo(b.neighborhood));
  return list;
}

/// Seçilen mahalle için tanımlı kuralı döndürür (yoksa null).
DeliveryZoneRule? findDeliveryZoneRule(Object? rawZones, String? neighborhood) {
  if (neighborhood == null || neighborhood.trim().isEmpty) return null;
  final target = neighborhood.trim();
  for (final r in readDeliveryZoneRules(rawZones, onlyActive: false)) {
    if (r.neighborhood == target) return r;
  }
  return null;
}

List<String> readDeliveryNeighborhoods(Object? rawZones) {
  final rules = readDeliveryZoneRules(rawZones, onlyActive: true);
  if (rules.isNotEmpty) {
    return rules.map((e) => e.neighborhood).toList();
  }
  return List.of(pazarcikDeliveryNeighborhoods);
}
