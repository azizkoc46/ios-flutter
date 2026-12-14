import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:pazarcik_portal/esnaf_sistemi/lib/utils/delivery_neighborhoods.dart';
import '../market_categories.dart';

class MarketStore {
  final String id;
  final String ownerId;
  final String name;
  final String description;
  final String logoUrl;
  final String coverUrl;
  final String phone;
  final String address;
  final String mapLink;
  final bool isOpen;
  final int deliveryTimeMin;
  final int deliveryTimeMax;
  final double minOrderAmount;
  final double deliveryFee;
  final double freeDeliveryOver;
  final double rating;
  final int reviewCount;
  final bool acceptCash;
  final bool acceptCard;
  final bool acceptIban;
  final String ibanNumber;
  final String bankName;
  final String ibanHolderName;
  final String workingHours;
  final String status; // active | pending | suspended
  final int promoExtraQuota; // 0: ücretsiz (1 hak), 3: 1+3 (4 hak), 5: 1+5 (6 hak)
  final String promoPackageName;
  final String promoMonthKey;
  final List<String> monthlyUsedPromoProductIds;
  final DateTime? promoPackageExpiresAt;
  final List<DeliveryZoneRule> deliveryZones;

  const MarketStore({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.description,
    required this.logoUrl,
    required this.coverUrl,
    required this.phone,
    required this.address,
    required this.mapLink,
    required this.isOpen,
    required this.deliveryTimeMin,
    required this.deliveryTimeMax,
    required this.minOrderAmount,
    required this.deliveryFee,
    required this.freeDeliveryOver,
    required this.rating,
    required this.reviewCount,
    required this.acceptCash,
    required this.acceptCard,
    required this.acceptIban,
    required this.ibanNumber,
    required this.bankName,
    required this.ibanHolderName,
    required this.workingHours,
    required this.status,
    this.promoExtraQuota = 0,
    this.promoPackageName = 'Ücretsiz (Aylık 1 Hak)',
    this.promoMonthKey = '',
    this.monthlyUsedPromoProductIds = const [],
    this.promoPackageExpiresAt,
    this.deliveryZones = const [],
  });

  /// Seçilen mahalle için tanımlı özel kuralı bulur (yoksa null).
  DeliveryZoneRule? findZoneRule(String? neighborhood) {
    if (neighborhood == null || neighborhood.trim().isEmpty) return null;
    final t = neighborhood.trim();
    for (final z in deliveryZones) {
      if (z.neighborhood == t && z.isActive) return z;
    }
    return null;
  }

  /// Marketin aktif teslimat mahalle listesi (özel tanımlanmadıysa tüm Pazarcık mahalleleri).
  List<String> get activeNeighborhoodNames {
    final active = deliveryZones.where((z) => z.isActive).toList();
    if (active.isNotEmpty) {
      return active.map((z) => z.neighborhood).toList()..sort();
    }
    return List.of(pazarcikDeliveryNeighborhoods);
  }

  static String currentMonthKey([DateTime? now]) {
    final dt = now ?? DateTime.now();
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
  }

  /// Geçerli ek paket hakkı (süresi dolmadıysa 3 veya 5, aksi halde 0).
  int get effectiveExtraQuota {
    if (promoExtraQuota <= 0) return 0;
    if (promoPackageExpiresAt != null &&
        promoPackageExpiresAt!.isBefore(DateTime.now())) {
      return 0;
    }
    return promoExtraQuota;
  }

  /// Toplam aylık Fırsat & Öne Çıkan ürün hakkı (Ücretsiz 1 + Ek Paket).
  int get monthlyPromoLimit => 1 + effectiveExtraQuota;

  /// Aktif ayda Fırsat/Öne Çıkan olarak kullanılmış ürün ID listesi.
  List<String> get activeMonthUsedPromoIds {
    if (promoMonthKey != currentMonthKey()) return const [];
    return monthlyUsedPromoProductIds;
  }

  String get effectivePromoPackageLabel {
    final extra = effectiveExtraQuota;
    if (extra >= 5) return '1+5 Paketi (Aylık 6 Hak • 500 ₺)';
    if (extra >= 3) return '1+3 Paketi (Aylık 4 Hak • 250 ₺)';
    return 'Ücretsiz Plan (Aylık 1 Hak)';
  }

  bool get hasValidIban =>
      acceptIban && ibanNumber.replaceAll(' ', '').length >= 16;

  factory MarketStore.fromDoc(DocumentSnapshot doc) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    return MarketStore.fromMap(doc.id, d);
  }

  factory MarketStore.fromMap(String id, Map<String, dynamic> d) {
    double asD(dynamic v, double fb) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? fb;
    int asI(dynamic v, int fb) =>
        v is num ? v.toInt() : int.tryParse('$v') ?? fb;

    return MarketStore(
      id: id,
      ownerId: (d['ownerId'] ?? d['uid'] ?? id).toString(),
      name: (d['name'] ?? d['storeName'] ?? 'Market').toString(),
      description: (d['description'] ?? 'Dakikalar içinde kapınızda!').toString(),
      logoUrl: (d['logoUrl'] ?? d['imageUrl'] ?? '').toString(),
      coverUrl: (d['coverUrl'] ?? d['bannerUrl'] ?? '').toString(),
      phone: (d['phone'] ?? d['storePhone'] ?? '').toString(),
      address: (d['address'] ?? d['storeAddress'] ?? 'Pazarcık / Kahramanmaraş').toString(),
      mapLink: (d['mapLink'] ?? d['storeMapLink'] ?? '').toString(),
      isOpen: d['isOpen'] != false && d['isStoreOpen'] != false,
      deliveryTimeMin: asI(d['deliveryTimeMin'], 15),
      deliveryTimeMax: asI(d['deliveryTimeMax'], 30),
      minOrderAmount: asD(d['minOrderAmount'], 100),
      deliveryFee: asD(d['deliveryFee'], 15),
      freeDeliveryOver: asD(d['freeDeliveryOver'], 400),
      rating: asD(d['rating'], 4.9),
      reviewCount: asI(d['reviewCount'], 0),
      acceptCash: d['acceptCash'] != false,
      acceptCard: d['acceptCard'] != false,
      acceptIban: d['acceptIban'] == true,
      ibanNumber: (d['ibanNumber'] ?? '').toString(),
      bankName: (d['bankName'] ?? 'Ziraat Bankası').toString(),
      ibanHolderName: (d['ibanHolderName'] ?? '').toString(),
      workingHours: (d['workingHours'] ?? '08:00 - 23:30').toString(),
      status: (d['status'] ?? 'active').toString(),
      promoExtraQuota: asI(d['promoExtraQuota'], 0),
      promoPackageName:
          (d['promoPackageName'] ?? 'Ücretsiz (Aylık 1 Hak)').toString(),
      promoMonthKey: (d['promoMonthKey'] ?? '').toString(),
      monthlyUsedPromoProductIds:
          (d['monthlyUsedPromoProductIds'] as List?)
                  ?.map((e) => e.toString())
                  .toList() ??
              const [],
      promoPackageExpiresAt: d['promoPackageExpiresAt'] is Timestamp
          ? (d['promoPackageExpiresAt'] as Timestamp).toDate()
          : null,
      deliveryZones:
          readDeliveryZoneRules(d['deliveryZones'], onlyActive: false),
    );
  }

  Map<String, dynamic> toMap() => {
        'ownerId': ownerId,
        'name': name,
        'description': description,
        'logoUrl': logoUrl,
        'coverUrl': coverUrl,
        'phone': phone,
        'address': address,
        'mapLink': mapLink,
        'isOpen': isOpen,
        'deliveryTimeMin': deliveryTimeMin,
        'deliveryTimeMax': deliveryTimeMax,
        'minOrderAmount': minOrderAmount,
        'deliveryFee': deliveryFee,
        'freeDeliveryOver': freeDeliveryOver,
        'rating': rating,
        'reviewCount': reviewCount,
        'acceptCash': acceptCash,
        'acceptCard': acceptCard,
        'acceptIban': acceptIban,
        'ibanNumber': ibanNumber,
        'bankName': bankName,
        'ibanHolderName': ibanHolderName,
        'workingHours': workingHours,
        'status': status,
      };
}

class MarketProduct {
  final String id;
  final String marketId;
  final String ownerId;
  final String name;
  final String brand;
  final String barcode;
  final String categoryId;
  final String subCategory;
  final String description;
  final String imageUrl;
  final double price;
  final double? discountPrice;
  final String unitType; // Adet, Kg, Gram (g), Litre (L), Mililitre (ml), Paket...
  final String unitQuantity; // e.g. "1", "500", "1.5", "330"
  final bool unlimitedStock;
  final int stockCount;
  final bool isAvailable;
  final bool isAlcohol;
  final bool isFeatured;
  final bool isDeal;
  final String dealLabel;
  final List<String> tags;
  final int salesCount;

  const MarketProduct({
    required this.id,
    required this.marketId,
    required this.ownerId,
    required this.name,
    required this.brand,
    required this.barcode,
    required this.categoryId,
    required this.subCategory,
    required this.description,
    required this.imageUrl,
    required this.price,
    this.discountPrice,
    required this.unitType,
    required this.unitQuantity,
    required this.unlimitedStock,
    required this.stockCount,
    required this.isAvailable,
    required this.isAlcohol,
    this.isFeatured = false,
    this.isDeal = false,
    this.dealLabel = '',
    required this.tags,
    required this.salesCount,
  });

  double get effectivePrice =>
      (discountPrice != null && discountPrice! > 0 && discountPrice! < price)
          ? discountPrice!
          : price;

  bool get hasDiscount =>
      discountPrice != null && discountPrice! > 0 && discountPrice! < price;

  int get discountPercent => hasDiscount && price > 0
      ? (((price - discountPrice!) / price) * 100).round()
      : 0;

  bool get isInStock => isAvailable && (unlimitedStock || stockCount > 0);

  String get formattedUnit {
    final qty = unitQuantity.trim().isEmpty ? '1' : unitQuantity.trim();
    return '$qty ${shortUnitLabel(unitType)}';
  }

  factory MarketProduct.fromDoc(DocumentSnapshot doc) {
    final d = (doc.data() as Map<String, dynamic>?) ?? {};
    return MarketProduct.fromMap(doc.id, d);
  }

  factory MarketProduct.fromMap(String id, Map<String, dynamic> d) {
    double asD(dynamic v, double fb) =>
        v is num ? v.toDouble() : double.tryParse('$v'.replaceAll(',', '.')) ?? fb;
    int asI(dynamic v, int fb) =>
        v is num ? v.toInt() : int.tryParse('$v') ?? fb;

    final rawDiscount = d['discountPrice'];
    final parsedDiscount =
        rawDiscount == null ? null : asD(rawDiscount, 0);

    return MarketProduct(
      id: id,
      marketId: (d['marketId'] ?? '').toString(),
      ownerId: (d['ownerId'] ?? d['sellerId'] ?? '').toString(),
      name: (d['name'] ?? 'Ürün').toString(),
      brand: (d['brand'] ?? '').toString(),
      barcode: (d['barcode'] ?? '').toString(),
      categoryId: (d['categoryId'] ?? 'temel_gida').toString(),
      subCategory: (d['subCategory'] ?? '').toString(),
      description: (d['description'] ?? '').toString(),
      imageUrl: (d['imageUrl'] ?? '').toString(),
      price: asD(d['price'], 0),
      discountPrice: (parsedDiscount != null && parsedDiscount > 0)
          ? parsedDiscount
          : null,
      unitType: (d['unitType'] ?? 'Adet').toString(),
      unitQuantity: (d['unitQuantity'] ?? '1').toString(),
      unlimitedStock: d['unlimitedStock'] != false,
      stockCount: asI(d['stockCount'], 0),
      isAvailable: d['isAvailable'] != false,
      isAlcohol: d['isAlcohol'] == true ||
          (d['subCategory'] ?? '').toString().toLowerCase().contains('alkol'),
      isFeatured: d['isFeatured'] == true,
      isDeal: d['isDeal'] == true || d['isMonthlyDeal'] == true,
      dealLabel: (d['dealLabel'] ?? '').toString(),
      tags: (d['tags'] is List)
          ? (d['tags'] as List).map((e) => e.toString()).toList()
          : const [],
      salesCount: asI(d['salesCount'], 0),
    );
  }

  Map<String, dynamic> toMap() => {
        'marketId': marketId,
        'ownerId': ownerId,
        'name': name,
        'brand': brand,
        'barcode': barcode,
        'categoryId': categoryId,
        'subCategory': subCategory,
        'description': description,
        'imageUrl': imageUrl,
        'price': price,
        'discountPrice': discountPrice,
        'unitType': unitType,
        'unitQuantity': unitQuantity,
        'unlimitedStock': unlimitedStock,
        'stockCount': stockCount,
        'isAvailable': isAvailable,
        'isAlcohol': isAlcohol,
        'isFeatured': isFeatured,
        'isDeal': isDeal,
        'dealLabel': dealLabel,
        'tags': tags,
        'salesCount': salesCount,
      };
}

class MarketCartItem {
  final MarketProduct product;
  int quantity;

  MarketCartItem({required this.product, this.quantity = 1});

  double get lineTotal => product.effectivePrice * quantity;
}
