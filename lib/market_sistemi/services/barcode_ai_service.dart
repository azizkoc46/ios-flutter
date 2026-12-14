import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import '../market_categories.dart';
import '../models/market_models.dart';

class CategorySuggestion {
  final String categoryId;
  final String subCategory;
  final int score;

  const CategorySuggestion({
    required this.categoryId,
    required this.subCategory,
    required this.score,
  });

  String get displayLabel {
    final c = findMarketCategory(categoryId);
    return '${c?.emoji ?? '📦'} ${c?.name ?? categoryId} • $subCategory';
  }
}

class BarcodeLookupResult {
  final String barcode;
  final String name;
  final String brand;
  final String categoryId;
  final String subCategory;
  final String unitType;
  final String unitQuantity;
  final String imageUrl;
  final List<String> candidateImages;
  final String description;
  final bool isAlcohol;
  final bool found;
  final String source;
  final double confidence; // 0.0 - 1.0
  final List<CategorySuggestion> alternatives;

  const BarcodeLookupResult({
    required this.barcode,
    required this.name,
    required this.brand,
    required this.categoryId,
    required this.subCategory,
    required this.unitType,
    required this.unitQuantity,
    required this.imageUrl,
    this.candidateImages = const [],
    required this.description,
    required this.isAlcohol,
    required this.found,
    required this.source,
    this.confidence = 0.0,
    this.alternatives = const [],
  });
}

class AiShoppingMatch {
  final String requestedText;
  final int suggestedQuantity;
  final MarketProduct? matchedProduct;

  const AiShoppingMatch({
    required this.requestedText,
    required this.suggestedQuantity,
    this.matchedProduct,
  });
}

class _WeightedRule {
  final String categoryId;
  final String subCategory;
  final int weight;
  final List<String> exactPhrases;
  final List<String> wholeWords;
  final List<String> offTags;
  final bool isAlcohol;
  final String? defaultUnit;

  const _WeightedRule({
    required this.categoryId,
    required this.subCategory,
    required this.weight,
    this.exactPhrases = const [],
    this.wholeWords = const [],
    this.offTags = const [],
    this.isAlcohol = false,
    this.defaultUnit,
  });
}

/// Gelişmiş Yapay Zeka & Çok Kaynaklı Barkod Tanıma Motoru (v2)
///
/// 1. Pazarcık Portal Doğrulanmış Barkod Hafızası (`barcode_catalog/{barcode}`)
/// 2. Türkiye Hızlı Barkod Kataloğu + Canlı Ön-Yüz Görsel Zenginleştirme
/// 3. 4 Açık Veritabanı Sorgusu: OpenFoodFacts (TR+World), OpenBeautyFacts (Kozmetik/Bakım),
///    OpenProductsFacts (Temizlik/Ev), OpenPetFoodFacts (Evcil Hayvan)
/// 4. Türkçe Ek Duyarlı (Flavor-Safe) Ağırlıklı Skorlama Sınıflandırıcısı:
///    - "Elmalı Kek" -> Manav değil Atıştırmalık!
///    - "Eti Cin" -> Alkol değil Bisküvi & Kek!
///    - "Çamaşır Suyu" -> Su değil Temizlik!
///    - "Zeytinyağı" -> Zeytin değil Sıvı Yağ!
///    - "Sütlü Çikolata" -> Süt değil Çikolata!
/// 5. Ön-yüz (front-pack) görsel filtresi: besin tablosu / içindekiler / kırık görselleri eler,
///    birden fazla aday görsel sunar.
class BarcodeAiService {
  BarcodeAiService._();
  static final instance = BarcodeAiService._();

  // Türkiye'de en sık satılan temel ürünlerin dahili hızlı barkod kataloğu
  static final Map<String, Map<String, dynamic>> _localTrBarcodes = {
    '5449000000996': {
      'name': 'Coca-Cola Orijinal Tat 330 ml',
      'brand': 'Coca-Cola',
      'cat': 'icecek',
      'sub': 'Gazlı İçecekler',
      'unit': 'Mililitre (ml)',
      'qty': '330',
    },
    '5449000054227': {
      'name': 'Coca-Cola Orijinal Tat 1 L',
      'brand': 'Coca-Cola',
      'cat': 'icecek',
      'sub': 'Gazlı İçecekler',
      'unit': 'Litre (L)',
      'qty': '1',
    },
    '8690504019503': {
      'name': 'Ülker Çikolatalı Gofret 36 g',
      'brand': 'Ülker',
      'cat': 'atistirmalik',
      'sub': 'Çikolata & Gofret',
      'unit': 'Gram (g)',
      'qty': '36',
    },
    '8690526014203': {
      'name': 'Eti Browni Intense 50 g',
      'brand': 'Eti',
      'cat': 'atistirmalik',
      'sub': 'Bisküvi & Kek',
      'unit': 'Gram (g)',
      'qty': '50',
    },
    '8690530010109': {
      'name': 'Sütaş Tam Yağlı Süt 1 L',
      'brand': 'Sütaş',
      'cat': 'kahvaltilik',
      'sub': 'Süt & Yoğurt',
      'unit': 'Litre (L)',
      'qty': '1',
    },
    '8690565000014': {
      'name': 'Pınar Tam Yağlı Süt 1 L',
      'brand': 'Pınar',
      'cat': 'kahvaltilik',
      'sub': 'Süt & Yoğurt',
      'unit': 'Litre (L)',
      'qty': '1',
    },
    '8690637000102': {
      'name': 'Çaykur Rize Turist Çayı 1 Kg',
      'brand': 'Çaykur',
      'cat': 'icecek',
      'sub': 'Çay & Kahve (Sıcak)',
      'unit': 'Kg',
      'qty': '1',
    },
    '8690572001011': {
      'name': 'Erikli Doğal Kaynak Suyu 1.5 L',
      'brand': 'Erikli',
      'cat': 'icecek',
      'sub': 'Su & Maden Suyu',
      'unit': 'Litre (L)',
      'qty': '1.5',
    },
    '8690624100259': {
      'name': 'Beypazarı Doğal Maden Suyu 6x200 ml',
      'brand': 'Beypazarı',
      'cat': 'icecek',
      'sub': 'Su & Maden Suyu',
      'unit': 'Paket',
      'qty': '6',
    },
    '8690541000250': {
      'name': 'Filiz Burgu Makarna 500 g',
      'brand': 'Filiz',
      'cat': 'temel_gida',
      'sub': 'Makarna & Erişte',
      'unit': 'Gram (g)',
      'qty': '500',
    },
    '8690536000012': {
      'name': 'Selpak Tuvalet Kağıdı 16\'lı',
      'brand': 'Selpak',
      'cat': 'temizlik',
      'sub': 'Kağıt Ürünleri (Peçete/Havlu)',
      'unit': 'Paket',
      'qty': '16',
    },
  };

  /// Türkçe büyük/küçük harf duyarsız normalleştirme.
  String _trLower(String s) {
    return s
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .replaceAll('Ş', 'ş')
        .replaceAll('Ğ', 'ğ')
        .replaceAll('Ü', 'ü')
        .replaceAll('Ö', 'ö')
        .replaceAll('Ç', 'ç')
        .toLowerCase();
  }

  /// ASCII-dostu kıyaslama için Türkçe karakterleri sadeleştirir.
  String _asciiFold(String s) {
    return _trLower(s)
        .replaceAll('ı', 'i')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c');
  }

  /// Esnaf bir ürünü barkoduyla kaydettiğinde ortak doğrulanmış kataloğu öğretir.
  /// Böylece aynı barkod bir sonraki taramada %100 doğru görsel ve kategoriyle gelir.
  Future<void> saveVerifiedBarcode({
    required String barcode,
    required String name,
    required String brand,
    required String categoryId,
    required String subCategory,
    required String unitType,
    required String unitQuantity,
    required String imageUrl,
    required bool isAlcohol,
  }) async {
    final code = barcode.trim().replaceAll(RegExp(r'\s+'), '');
    if (code.length < 6 || name.trim().isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('barcode_catalog')
          .doc(code)
          .set({
        'barcode': code,
        'name': name.trim(),
        'brand': brand.trim(),
        'categoryId': categoryId,
        'subCategory': subCategory,
        'unitType': unitType,
        'unitQuantity': unitQuantity,
        if (imageUrl.trim().isNotEmpty) 'imageUrl': imageUrl.trim(),
        'isAlcohol': isAlcohol,
        'verifiedCount': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Yalnızca geçerli, ön-yüz (front-pack) yüksek kaliteli görsel URL'lerini toplar.
  List<String> _extractCleanProductImages(Map<String, dynamic> p) {
    final candidates = <String>[];

    void addIfClean(dynamic raw) {
      final url = (raw ?? '').toString().trim();
      if (url.isEmpty || !url.startsWith('http')) return;
      final low = url.toLowerCase();
      // Besin değeri tablosu, içindekiler etiketi veya çok küçük 100px thumbnail'ları ele
      if (low.contains('ingredients') ||
          low.contains('nutrition') ||
          low.contains('packaging') ||
          low.endsWith('.100.jpg') ||
          low.contains('invalid')) {
        return;
      }
      if (!candidates.contains(url)) candidates.add(url);
    }

    // 1. Öncelik: selected_images -> front -> display (tr, sonra en, sonra ilk dil)
    final selected = p['selected_images'];
    if (selected is Map) {
      final front = selected['front'];
      if (front is Map) {
        final display = front['display'];
        if (display is Map) {
          addIfClean(display['tr']);
          addIfClean(display['en']);
          for (final v in display.values) {
            addIfClean(v);
          }
        }
      }
    }

    // 2. Öncelik: image_front_url ve image_url
    addIfClean(p['image_front_url']);
    addIfClean(p['image_url']);
    addIfClean(p['image_front_small_url']);

    return candidates.take(4).toList();
  }

  /// Barkod numarasından ürünü çok kaynaklı tanı:
  /// 1) Pazarcık Doğrulanmış Katalog (Firestore)
  /// 2) Dahili TR Katalog (+ canlı görsel zenginleştirme)
  /// 3) OpenFoodFacts (TR + World) + OpenBeautyFacts + OpenProductsFacts + OpenPetFoodFacts
  Future<BarcodeLookupResult> lookupBarcode(String rawBarcode) async {
    final code = rawBarcode.trim().replaceAll(RegExp(r'\s+'), '');
    if (code.isEmpty) {
      return const BarcodeLookupResult(
        barcode: '',
        name: '',
        brand: '',
        categoryId: 'temel_gida',
        subCategory: 'Bakliyat & Pirinç',
        unitType: 'Adet',
        unitQuantity: '1',
        imageUrl: '',
        description: '',
        isAlcohol: false,
        found: false,
        source: 'empty',
      );
    }

    // 1. PAZARCIK PORTAL DOĞRULANMIŞ ORTAK BARKOD HAFIZASI (EN YÜKSEK DOĞRULUK!)
    try {
      final cached = await FirebaseFirestore.instance
          .collection('barcode_catalog')
          .doc(code)
          .get()
          .timeout(const Duration(seconds: 4));
      if (cached.exists && cached.data() != null) {
        final d = cached.data()!;
        final cName = (d['name'] ?? '').toString().trim();
        if (cName.isNotEmpty) {
          final cBrand = (d['brand'] ?? '').toString().trim();
          final cImg = (d['imageUrl'] ?? '').toString().trim();
          final cCat = (d['categoryId'] ?? 'temel_gida').toString();
          final cSub = (d['subCategory'] ?? 'Bakliyat & Pirinç').toString();
          final cUnit = (d['unitType'] ?? 'Adet').toString();
          final cQty = (d['unitQuantity'] ?? '1').toString();
          return BarcodeLookupResult(
            barcode: code,
            name: cName,
            brand: cBrand,
            categoryId: cCat,
            subCategory: cSub,
            unitType: cUnit,
            unitQuantity: cQty,
            imageUrl: cImg,
            candidateImages: cImg.isNotEmpty ? [cImg] : const [],
            description: cBrand.isNotEmpty
                ? '$cBrand kalitesiyle $cName.'
                : '$cName ($cQty ${shortUnitLabel(cUnit)}).',
            isAlcohol: d['isAlcohol'] == true,
            found: true,
            source: 'Pazarcık Doğrulanmış Katalog',
            confidence: 0.99,
            alternatives: [
              CategorySuggestion(
                  categoryId: cCat, subCategory: cSub, score: 200),
            ],
          );
        }
      }
    } catch (_) {}

    // 2. ÇOK KAYNAKLI OPEN*FACTS API (Gıda + Kozmetik/Bakım + Temizlik/Ev + Evcil Hayvan)
    const fields =
        'product_name,product_name_tr,brands,quantity,categories_tags,image_front_url,image_front_small_url,image_url,selected_images,generic_name_tr';
    final sources = [
      (
        url: 'https://tr.openfoodfacts.org/api/v2/product/$code.json?fields=$fields',
        domain: 'food',
        label: 'OpenFoodFacts TR',
      ),
      (
        url: 'https://world.openfoodfacts.org/api/v2/product/$code.json?fields=$fields',
        domain: 'food',
        label: 'OpenFoodFacts Global',
      ),
      (
        url: 'https://world.openbeautyfacts.org/api/v2/product/$code.json?fields=$fields',
        domain: 'beauty',
        label: 'OpenBeautyFacts (Bakım)',
      ),
      (
        url: 'https://world.openproductsfacts.org/api/v2/product/$code.json?fields=$fields',
        domain: 'products',
        label: 'OpenProductsFacts (Ev/Temizlik)',
      ),
      (
        url: 'https://world.openpetfoodfacts.org/api/v2/product/$code.json?fields=$fields',
        domain: 'pet',
        label: 'OpenPetFoodFacts (Evcil Hayvan)',
      ),
    ];

    // Dahili TR barkodu varsa bile görselini OpenFoodFacts'ten zenginleştirmeyi dene
    final local = _localTrBarcodes[code];
    if (local != null) {
      List<String> enrichedImages = const [];
      try {
        final resp = await http
            .get(Uri.parse(sources.first.url),
                headers: {'User-Agent': 'PazarcikPortalMarket/2.0'})
            .timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200) {
          final json = jsonDecode(resp.body) as Map<String, dynamic>;
          if (json['status'] == 1 && json['product'] is Map<String, dynamic>) {
            enrichedImages = _extractCleanProductImages(
                json['product'] as Map<String, dynamic>);
          }
        }
      } catch (_) {}

      final name = local['name'] as String;
      final brand = local['brand'] as String;
      return BarcodeLookupResult(
        barcode: code,
        name: name,
        brand: brand,
        categoryId: local['cat'] as String,
        subCategory: local['sub'] as String,
        unitType: local['unit'] as String,
        unitQuantity: local['qty'] as String,
        imageUrl: enrichedImages.isNotEmpty ? enrichedImages.first : '',
        candidateImages: enrichedImages,
        description: '$brand kalitesiyle $name.',
        isAlcohol: false,
        found: true,
        source: 'TR Hızlı Katalog',
        confidence: 0.98,
        alternatives: [
          CategorySuggestion(
            categoryId: local['cat'] as String,
            subCategory: local['sub'] as String,
            score: 200,
          ),
        ],
      );
    }

    for (final src in sources) {
      try {
        final resp = await http
            .get(Uri.parse(src.url),
                headers: {'User-Agent': 'PazarcikPortalMarket/2.0'})
            .timeout(const Duration(seconds: 6));
        if (resp.statusCode != 200) continue;
        final json = jsonDecode(resp.body) as Map<String, dynamic>;
        if (json['status'] != 1 || json['product'] is! Map<String, dynamic>) {
          continue;
        }
        final p = json['product'] as Map<String, dynamic>;
        final rawName = (p['product_name_tr'] ??
                p['product_name'] ??
                p['generic_name_tr'] ??
                '')
            .toString()
            .trim();
        final brand = (p['brands'] ?? '').toString().split(',').first.trim();
        final qtyText = (p['quantity'] ?? '').toString().trim();
        final candidateImages = _extractCleanProductImages(p);
        final catTags = (p['categories_tags'] is List)
            ? (p['categories_tags'] as List).map((e) => e.toString()).toList()
            : <String>[];

        if (rawName.isEmpty && brand.isEmpty) continue;

        final fullTitle = rawName.isEmpty
            ? brand
            : (brand.isNotEmpty &&
                    !_trLower(rawName).contains(_trLower(brand))
                ? '$brand $rawName'
                : rawName);

        final parsed = classifyProductByText(
          fullTitle,
          brandHint: brand,
          quantityHint: qtyText,
          externalTags: catTags,
          domainHint: src.domain,
        );

        final finalName = qtyText.isNotEmpty &&
                !_trLower(fullTitle).contains(_trLower(qtyText))
            ? '$fullTitle $qtyText'
            : fullTitle;

        return BarcodeLookupResult(
          barcode: code,
          name: finalName,
          brand: brand,
          categoryId: parsed.categoryId,
          subCategory: parsed.subCategory,
          unitType: parsed.unitType,
          unitQuantity: parsed.unitQuantity,
          imageUrl: candidateImages.isNotEmpty ? candidateImages.first : '',
          candidateImages: candidateImages,
          description: parsed.description,
          isAlcohol: parsed.isAlcohol,
          found: true,
          source: src.label,
          confidence: parsed.confidence,
          alternatives: parsed.alternatives,
        );
      } catch (_) {
        // Sonraki kaynağa geç
      }
    }

    // 3. Bulunamadıysa Türkiye barkod ön ek bilgisi ile manuel girişe hazırla
    final isTrOrigin = code.startsWith('869') || code.startsWith('868');
    return BarcodeLookupResult(
      barcode: code,
      name: '',
      brand: '',
      categoryId: 'temel_gida',
      subCategory: 'Bakliyat & Pirinç',
      unitType: 'Adet',
      unitQuantity: '1',
      imageUrl: '',
      description: isTrOrigin ? 'Yerli Üretim (869 Barkod)' : '',
      isAlcohol: false,
      found: false,
      source: isTrOrigin ? 'Yerli Barkod (Manuel İsim Girin)' : 'Manuel Giriş',
      confidence: 0.0,
    );
  }

  /// Ağırlıklı Skorlama Kuralları (Türkçe ürün cinsleri + bileşik isimler + Open*Facts taksonomisi)
  static const List<_WeightedRule> _rules = [
    // ── ÖNCELİKLİ BİLEŞİK / ÇAKIŞMA ÇÖZÜCÜ KURALLAR (150 puan) ──
    _WeightedRule(
      categoryId: 'temizlik',
      subCategory: 'Yüzey & Banyo Temizleyici',
      weight: 160,
      exactPhrases: [
        'camasir suyu', 'yuzey temizleyici', 'banyo temizleyici', 'wc temizleyici',
        'kirec cozucu', 'yag cozucu', 'cam sil', 'camsil', 'domestos', 'porcoz',
        'asperox', 'cif krem', 'mr muscle',
      ],
      offTags: ['en:cleaning-products', 'en:bleaches', 'en:surface-cleaners'],
    ),
    _WeightedRule(
      categoryId: 'temizlik',
      subCategory: 'Bulaşık Bakım',
      weight: 160,
      exactPhrases: [
        'bulasik deterjani', 'bulasik tableti', 'bulasik kapsulu', 'bulasik makinesi',
        'bulasik sungeri', 'parlatici', 'bulasik tuzu', 'fairy', 'pril', 'finish',
      ],
      offTags: ['en:dishwashing-liquids', 'en:dishwasher-tablets'],
    ),
    _WeightedRule(
      categoryId: 'temizlik',
      subCategory: 'Çamaşır Deterjanı',
      weight: 160,
      exactPhrases: [
        'camasir deterjani', 'sivi deterjan', 'toz deterjan', 'camasir yumusatici',
        'yumusatici', 'leke cikarici', 'vanish', 'omo', 'ariel', 'persil', 'rinso',
        'bingo', 'vernel', 'yumos', 'perwoll', 'tursil', 'abc deterjan',
      ],
      offTags: ['en:laundry-detergents', 'en:fabric-softeners'],
    ),
    _WeightedRule(
      categoryId: 'temizlik',
      subCategory: 'Kağıt Ürünleri (Peçete/Havlu)',
      weight: 160,
      exactPhrases: [
        'tuvalet kagidi', 'kagit havlu', 'kagit pecete', 'kagit mendil',
        'selpak', 'solo', 'papia', 'familia', 'maylo', 'sophia',
      ],
      wholeWords: ['pecete'],
      offTags: ['en:toilet-papers', 'en:paper-towels'],
    ),
    _WeightedRule(
      categoryId: 'temizlik',
      subCategory: 'Çöp Poşeti & Mutfak Sarf',
      weight: 150,
      exactPhrases: [
        'cop poseti', 'cop torbasi', 'strec film', 'aluminyum folyo',
        'pisirme kagidi', 'yagli kagit', 'buzdolabi poseti', 'kilitli poset', 'koroplast',
      ],
    ),
    _WeightedRule(
      categoryId: 'temel_gida',
      subCategory: 'Sıvı Yağ & Zeytinyağı',
      weight: 160,
      exactPhrases: [
        'zeytinyagi', 'sizma zeytinyagi', 'riviera zeytinyagi', 'aycicek yagi',
        'misir yagi', 'findik yagi', 'sivi yag', 'yudum', 'komili', 'orkide',
        'kristal zeytinyagi', 'biryag', 'turna yag', 'kirlangic',
      ],
      offTags: ['en:olive-oils', 'en:sunflower-oils', 'en:vegetable-oils'],
    ),
    _WeightedRule(
      categoryId: 'temel_gida',
      subCategory: 'Salça, Sos & Konserve',
      weight: 155,
      exactPhrases: [
        'domates salcasi', 'biber salcasi', 'salca', 'ketcap', 'mayonez',
        'hardal', 'barbeku sos', 'soya sosu', 'nar eksisi', 'limon sosu',
        'elma sirkesi', 'uzum sirkesi', 'garnitur', 'misir konservesi',
        'bezelye konservesi', 'tursu', 'tat salca', 'oncu salca', 'tukas', 'calve', 'heinz',
      ],
      wholeWords: ['sirke', 'konserve'],
      offTags: ['en:tomato-pastes', 'en:ketchup', 'en:mayonnaises', 'en:sauces', 'en:pickles'],
    ),
    _WeightedRule(
      categoryId: 'temel_gida',
      subCategory: 'Çorba & Bulyon',
      weight: 155,
      exactPhrases: [
        'tavuk bulyon', 'et bulyon', 'sebze bulyon', 'hazir corba', 'ezogelin corba',
        'mercimek corba', 'tarhana corba', 'domates corba', 'knorr', 'bizim mutfak',
      ],
      wholeWords: ['bulyon', 'corba'],
      offTags: ['en:soups', 'en:broths', 'en:bouillon-cubes'],
    ),
    _WeightedRule(
      categoryId: 'atistirmalik',
      subCategory: 'Bisküvi & Kek',
      weight: 150,
      exactPhrases: [
        'eti cin', 'eti burcak', 'eti negro', 'eti nero', 'eti popkek', 'eti browni',
        'eti puf', 'eti tutku', 'ulker halley', 'ulker biskuvi', 'ulker kek',
        'ulker probis', 'ulker ikram', 'ulker saklikoy', 'ulker dankek',
        'petibor', 'potibor', 'biskuvi', 'browni', 'kek', 'kurabiye', 'oreo', 'hanimeller',
        'tutku', 'halley', 'burcak', 'biskrem', 'puf',
      ],
      wholeWords: ['kek', 'biskuvi', 'kurabiye', 'browni'],
      offTags: ['en:biscuits', 'en:cakes', 'en:cookies', 'en:biscuits-and-cakes'],
    ),
    _WeightedRule(
      categoryId: 'atistirmalik',
      subCategory: 'Çikolata & Gofret',
      weight: 150,
      exactPhrases: [
        'cikolatali gofret', 'sutlu cikolata', 'bitter cikolata', 'findikli cikolata',
        'fistikli cikolata', 'beyaz cikolata', 'tadelle', 'albeni', 'metro', 'snickers',
        'twix', 'mars', 'bounty', 'kinder', 'milka', 'toblerone', 'karam', 'didio', 'dido',
        'laviva', 'canga', 'cokonat', 'cokoprens', 'hosbes', 'gofrik',
      ],
      wholeWords: ['cikolata', 'gofret', 'wafer', 'chocolate'],
      offTags: ['en:chocolates', 'en:chocolate-bars', 'en:wafers'],
    ),
    _WeightedRule(
      categoryId: 'atistirmalik',
      subCategory: 'Cips & Kraker',
      weight: 150,
      exactPhrases: [
        'balik kraker', 'cubuk kraker', 'patates cipsi', 'misir cipsi',
        'doritos', 'lays', 'ruffles', 'pringles', 'cheetos', 'cerezza',
        'patos', 'cipso', 'crax', 'gong', 'krispi', 'cizi',
      ],
      wholeWords: ['cips', 'kraker', 'chips', 'cracker'],
      offTags: ['en:crisps', 'en:potato-crisps', 'en:corn-chips', 'en:crackers', 'en:salty-snacks'],
    ),
    _WeightedRule(
      categoryId: 'atistirmalik',
      subCategory: 'Şekerleme & Sakız',
      weight: 145,
      exactPhrases: [
        'yumusak seker', 'jelibon', 'haribo', 'bebeto', 'falim', 'vivident',
        'first sakiz', 'mentos', 'olips', 'polo seker', 'lolipop', 'marshmallow',
      ],
      wholeWords: ['sakiz', 'jelibon', 'sekerleme', 'bonibon'],
      offTags: ['en:candies', 'en:chewing-gum', 'en:gummy-candies'],
    ),
    _WeightedRule(
      categoryId: 'atistirmalik',
      subCategory: 'Dondurma',
      weight: 150,
      exactPhrases: [
        'dondurma', 'magnum', 'cornetto', 'algida', 'carte dor', 'nogger', 'twister',
        'golf dondurma', 'marash', 'maras dondurmasi',
      ],
      offTags: ['en:ice-creams', 'en:ice-creams-and-sorbets'],
    ),

    // ── KİŞİSEL BAKIM ──
    _WeightedRule(
      categoryId: 'kisisel_bakim',
      subCategory: 'Şampuan & Saç Bakımı',
      weight: 150,
      exactPhrases: [
        'sampuan', 'sac kremi', 'sac maskesi', 'sac spreyi', 'sac kopugu',
        'head shoulders', 'elidor', 'pantene', 'clear', 'blendax', 'gliss',
        'elseve', 'bioblas', 'restorex', 'syoss', 'dp sampuan', 'dalin',
      ],
      wholeWords: ['sampuan', 'shampoo'],
      offTags: ['en:shampoos', 'en:hair-conditioners', 'en:hair-care'],
    ),
    _WeightedRule(
      categoryId: 'kisisel_bakim',
      subCategory: 'Ağız & Diş Bakımı',
      weight: 155,
      exactPhrases: [
        'dis macunu', 'dis fircasi', 'agiz suyu', 'dis ipi', 'gargara',
        'colgate', 'signal', 'sensodyne', 'ipana', 'oral b', 'listerine', 'paradontax',
      ],
      offTags: ['en:toothpastes', 'en:oral-hygiene'],
    ),
    _WeightedRule(
      categoryId: 'kisisel_bakim',
      subCategory: 'Bebek Bezi & Bakım',
      weight: 155,
      exactPhrases: [
        'bebek bezi', 'islak mendil', 'islak havlu', 'pisik kremi', 'bebek sampuani',
        'prima', 'sleepy', 'molfix', 'baby turco', 'canbebe', 'uni baby', 'komili bebe',
      ],
      offTags: ['en:diapers', 'en:baby-wipes', 'en:baby-care'],
    ),
    _WeightedRule(
      categoryId: 'kisisel_bakim',
      subCategory: 'Deodorant & Parfüm',
      weight: 150,
      exactPhrases: [
        'deodorant', 'roll on', 'roll-on', 'parfum', 'kolonya', 'vucut spreyi',
        'rexona', 'axe', 'nivea men', 'emotion', 'blade', 'jagler', 'eyup sabri tuncer',
      ],
      wholeWords: ['deodorant', 'parfum', 'kolonya'],
      offTags: ['en:deodorants', 'en:perfumes'],
    ),
    _WeightedRule(
      categoryId: 'kisisel_bakim',
      subCategory: 'Tıraş & Hijyen',
      weight: 150,
      exactPhrases: [
        'tiras bicagi', 'tiras kopugu', 'tiras jeli', 'hijyenik ped', 'gunluk ped',
        'orkid', 'kotex', 'molped', 'gillette', 'arko', 'derby', 'pamuk', 'kulak cubugu',
      ],
      offTags: ['en:shaving', 'en:sanitary-pads'],
    ),
    _WeightedRule(
      categoryId: 'kisisel_bakim',
      subCategory: 'Duş Jeli & Sabun',
      weight: 145,
      exactPhrases: [
        'dus jeli', 'sivi sabun', 'kalip sabun', 'el sabunu', 'el kremi', 'vucut losyonu',
        'dove', 'palmolive', 'duru sabun', 'haci sakir', 'nivea', 'fa dus', 'protex', 'activex',
      ],
      wholeWords: ['sabun', 'soap', 'lotion'],
      offTags: ['en:shower-gels', 'en:soaps', 'en:body-washes'],
    ),

    // ── EVCİL HAYVAN ──
    _WeightedRule(
      categoryId: 'evcil_hayvan',
      subCategory: 'Kedi Maması',
      weight: 155,
      exactPhrases: [
        'kedi mamasi', 'yas kedi', 'kuru kedi', 'kedi odul', 'whiskas', 'felix',
        'gourmet gold', 'purina one kedi', 'pro plan kedi', 'reflex kedi',
      ],
      offTags: ['en:cat-food', 'en:cat-foods'],
    ),
    _WeightedRule(
      categoryId: 'evcil_hayvan',
      subCategory: 'Köpek Maması',
      weight: 155,
      exactPhrases: [
        'kopek mamasi', 'pedigree', 'chappi', 'reflex kopek', 'pro plan kopek',
      ],
      offTags: ['en:dog-food', 'en:dog-foods'],
    ),
    _WeightedRule(
      categoryId: 'evcil_hayvan',
      subCategory: 'Kedi Kumu & Aksesuar',
      weight: 155,
      exactPhrases: ['kedi kumu', 'bentonit kum', 'kristal kum', 'ever clean'],
    ),

    // ── İÇECEKLER ──
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Alkollü İçecekler (18+)',
      weight: 150,
      exactPhrases: [
        'efes pilsen', 'efes malt', 'tuborg gold', 'bomonti', 'carlsberg', 'heineken',
        'miller bira', 'beck\'s', 'yeni raki', 'tekirdag raki', 'efe raki',
        'kirmizi sarap', 'beyaz sarap', 'chivas', 'jack daniels', 'absolut votka',
        'smirnoff', 'gordon gin', 'beefeater gin', 'alkollu',
      ],
      wholeWords: ['bira', 'sarap', 'raki', 'viski', 'votka', 'beer', 'wine', 'whisky', 'vodka', 'gin'],
      offTags: ['en:alcoholic-beverages', 'en:beers', 'en:wines', 'en:spirits'],
      isAlcohol: true,
    ),
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Gazlı İçecekler',
      weight: 145,
      exactPhrases: [
        'coca cola', 'coca-cola', 'pepsi', 'fanta', 'sprite', 'yedigun', 'fruko',
        'schweppes', 'uludag gazoz', 'nigde gazozu', 'camlica gazoz', 'zafer gazoz',
        'cola turka', 'le cola', 'gazli icecek', 'meyveli soda', 'limonlu gazoz',
        'portakalli gazoz',
      ],
      wholeWords: ['kola', 'cola', 'gazoz', 'fanta', 'sprite', 'pepsi'],
      offTags: ['en:carbonated-drinks', 'en:sodas', 'en:colas'],
    ),
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Su & Maden Suyu',
      weight: 145,
      exactPhrases: [
        'maden suyu', 'dogal kaynak suyu', 'icme suyu', 'damacana su', 'erikli',
        'saka su', 'hayat su', 'sirma su', 'pinar su', 'hamidiye su', 'beypazari',
        'kizilay maden', 'uludag maden', 'sarıkiz', 'sarikiz', 'avsar maden',
      ],
      wholeWords: ['damacana', 'soda'],
      offTags: ['en:waters', 'en:mineral-waters', 'en:spring-waters', 'en:sparkling-waters'],
    ),
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Meyve Suyu',
      weight: 145,
      exactPhrases: [
        'meyve suyu', 'meyve nektari', 'visne suyu', 'seftali suyu', 'portakal suyu',
        'elma suyu', 'kayisi suyu', 'nar suyu', 'karisik meyve', 'cappy', 'dimes',
        'tamek', 'juss', 'aromel', 'meysu',
      ],
      wholeWords: ['nektar', 'juice'],
      offTags: ['en:fruit-juices', 'en:fruit-nectars'],
    ),
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Soğuk Çay & Kahve',
      weight: 145,
      exactPhrases: [
        'ice tea', 'fuse tea', 'lipton ice', 'didi', 'soguk cay', 'soguk kahve',
        'nescafe xpress', 'starbucks doubleshot', 'obsesso', 'iced coffee', 'iced tea',
      ],
      offTags: ['en:iced-teas', 'en:iced-coffees'],
    ),
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Enerji & Spor İçecekleri',
      weight: 145,
      exactPhrases: [
        'enerji icecegi', 'red bull', 'monster', 'burn enerji', 'black bruin',
        'powerade', 'gatorade', 'hell energy',
      ],
      offTags: ['en:energy-drinks', 'en:sports-drinks'],
    ),
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Çay & Kahve (Sıcak)',
      weight: 140,
      exactPhrases: [
        'turk kahvesi', 'filtre kahve', 'granul kahve', 'hazir kahve', '3u 1 arada',
        '3\'u 1 arada', '2si 1 arada', 'caykur', 'rize turist', 'tiryaki cay',
        'dogus cay', 'dogadan', 'lipton yellow', 'kurukahveci mehmet efendi',
        'nescafe', 'jacobs', 'tchibo', 'kahve dunyasi', 'bitki cayi', 'ihlamur',
        'yesil cay', 'papatya cayi', 'salep', 'sicak cikolata',
      ],
      wholeWords: ['cay', 'kahve', 'espresso', 'cappuccino', 'latte'],
      offTags: ['en:teas', 'en:coffees', 'en:instant-coffees', 'en:black-teas'],
    ),
    _WeightedRule(
      categoryId: 'icecek',
      subCategory: 'Gazsız İçecekler',
      weight: 140,
      exactPhrases: [
        'salgam suyu', 'salgam', 'limonata', 'boza', 'ayran', 'kefir',
        'doganay', 'turnib', 'eker ayran', 'sutas ayran', 'altinkilic kefir',
      ],
      wholeWords: ['ayran', 'kefir', 'limonata', 'salgam'],
      offTags: ['en:ayran', 'en:kefir', 'en:lemonades'],
    ),

    // ── KAHVALTILIK ──
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Peynir Çeşitleri',
      weight: 140,
      exactPhrases: [
        'beyaz peynir', 'kasar peyniri', 'taze kasar', 'eski kasar', 'suzme peynir',
        'tulum peyniri', 'lor peyniri', 'labne peynir', 'krem peynir', 'hellim',
        'orgu peynir', 'cecil peynir', 'dil peyniri', 'ezine peynir',
        'icim peynir', 'sutas peynir', 'pinar labne', 'muratbey', 'tahsildaroglu',
      ],
      wholeWords: ['peynir', 'kasar', 'labne', 'hellim', 'cheese'],
      offTags: ['en:cheeses', 'en:white-cheeses', 'en:cream-cheeses'],
    ),
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Zeytin Çeşitleri',
      weight: 135,
      exactPhrases: [
        'siyah zeytin', 'yesil zeytin', 'gemlik zeytin', 'kirma zeytin',
        'cizik zeytin', 'biberli zeytin', 'marmarabirlik', 'foraze',
      ],
      wholeWords: ['zeytin', 'olives'],
      offTags: ['en:olives', 'en:black-olives', 'en:green-olives'],
    ),
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Süt & Yoğurt',
      weight: 135,
      exactPhrases: [
        'tam yagli sut', 'yarim yagli sut', 'laktozsuz sut', 'uht sut', 'gunluk sut',
        'muzlu sut', 'cilekli sut', 'kakaolu sut', 'cikolatali sut', 'suzme yogurt',
        'kaymakli yogurt', 'meyveli yogurt', 'tava yogurdu', 'puding', 'danone',
        'activia', 'sutas sut', 'pinar sut', 'icim sut', 'sek sut', 'torku sut',
        'eker yogurt', 'krema', 'kaymak',
      ],
      wholeWords: ['sut', 'yogurt', 'kaymak', 'krema', 'milk', 'yogurt'],
      offTags: ['en:milks', 'en:yogurts', 'en:dairy-desserts', 'en:dairies'],
    ),
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Tereyağı & Margarin',
      weight: 145,
      exactPhrases: [
        'tereyagi', 'yayik tereyagi', 'margarin', 'kase margarin', 'paket margarin',
        'becel', 'sana', 'teremyag', 'bizim yag', 'luna margarin', 'kebir tereyagi',
      ],
      wholeWords: ['tereyag', 'margarin', 'butter'],
      offTags: ['en:butters', 'en:margarines'],
    ),
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Yumurta',
      weight: 145,
      exactPhrases: ['koy yumurtasi', 'gezen tavuk yumurta', 'organik yumurta', 'yumurta'],
      wholeWords: ['yumurta', 'eggs'],
      offTags: ['en:eggs'],
    ),
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Bal, Reçel & Tahin',
      weight: 140,
      exactPhrases: [
        'cicek bali', 'cam bali', 'suzme bal', 'petek bal', 'balparmak',
        'cilek receli', 'visne receli', 'kayisi receli', 'incir receli',
        'tahin', 'uzum pekmezi', 'keciboynuzu pekmezi', 'tahin helvasi', 'helva',
        'findik kremasi', 'kakaolu findik', 'nutella', 'sarelle', 'torku banada',
        'fistik ezmesi', 'koska', 'seyidoglu',
      ],
      wholeWords: ['bal', 'recel', 'tahin', 'pekmez', 'helva', 'nutella', 'honey', 'jam'],
      offTags: ['en:honeys', 'en:jams', 'en:chocolate-spreads', 'en:hazelnut-spreads', 'en:tahini'],
    ),
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Şarküteri (Sucuk/Salam)',
      weight: 145,
      exactPhrases: [
        'dana sucuk', 'fermente sucuk', 'kasap sucuk', 'macar salam', 'fistikli salam',
        'dana sosis', 'pilic sosis', 'pastirma', 'jambon', 'kavurma',
        'cumhuriyet sucuk', 'sahin sucuk', 'namet', 'polonez', 'apikoglu', 'maret',
      ],
      wholeWords: ['sucuk', 'salam', 'sosis', 'pastirma', 'jambon', 'kavurma'],
      offTags: ['en:sausages', 'en:cured-meats', 'en:salamis'],
    ),
    _WeightedRule(
      categoryId: 'kahvaltilik',
      subCategory: 'Kahvaltılık Gevrek',
      weight: 145,
      exactPhrases: [
        'kahvaltilik gevrek', 'misir gevregi', 'yulaf ezmesi', 'granola', 'musli',
        'nesquik gevrek', 'nesfit', 'kelloggs', 'crunch gevrek', 'eti lifalif',
      ],
      wholeWords: ['gevrek', 'granola', 'musli', 'yulaf'],
      offTags: ['en:breakfast-cereals', 'en:oats', 'en:mueslis'],
    ),

    // ── FIRIN & PASTANE ──
    _WeightedRule(
      categoryId: 'firin',
      subCategory: 'Ekmek Çeşitleri',
      weight: 140,
      exactPhrases: [
        'somun ekmek', 'tam bugday ekmek', 'cavdar ekmek', 'kepekli ekmek',
        'baget ekmek', 'ekmek', 'uno ekmek', 'untad',
      ],
      wholeWords: ['ekmek', 'somun', 'baget', 'bread'],
      offTags: ['en:breads'],
    ),
    _WeightedRule(
      categoryId: 'firin',
      subCategory: 'Lavaş & Tost Ekmeği',
      weight: 145,
      exactPhrases: ['tost ekmegi', 'hamburger ekmegi', 'lavas', 'tortilla', 'bazlama', 'pide'],
      wholeWords: ['lavas', 'tortilla', 'bazlama', 'pide'],
    ),
    _WeightedRule(
      categoryId: 'firin',
      subCategory: 'Simit & Poğaça',
      weight: 145,
      exactPhrases: ['simit', 'pogaca', 'acma', 'kruvasan', 'galeta', 'grissini'],
      wholeWords: ['simit', 'pogaca', 'acma', 'kruvasan'],
      offTags: ['en:croissants', 'en:pastries'],
    ),
    _WeightedRule(
      categoryId: 'firin',
      subCategory: 'Börek & Yufka',
      weight: 140,
      exactPhrases: ['yufka', 'borek', 'baklava', 'kadayif', 'milfoy', 'pasta tabani'],
      wholeWords: ['yufka', 'borek', 'baklava', 'kadayif'],
    ),

    // ── ET, TAVUK & BALIK ──
    _WeightedRule(
      categoryId: 'et_tavuk',
      subCategory: 'Kırmızı Et',
      weight: 140,
      exactPhrases: ['dana kiyma', 'dana kusbasi', 'kuzu kusbasi', 'antrikot', 'bonfile', 'pirzola'],
      wholeWords: ['kiyma', 'kusbasi', 'antrikot', 'bonfile', 'pirzola'],
      offTags: ['en:beef', 'en:lamb', 'en:red-meats'],
      defaultUnit: 'Kg',
    ),
    _WeightedRule(
      categoryId: 'et_tavuk',
      subCategory: 'Tavuk & Hindi',
      weight: 140,
      exactPhrases: [
        'butun tavuk', 'tavuk gogus', 'tavuk baget', 'tavuk kanat', 'tavuk pirzola',
        'pilic', 'hindi fume', 'banvit', 'senpilic', 'erpilic', 'gedik pilic', 'beypilic',
      ],
      wholeWords: ['tavuk', 'pilic', 'hindi', 'chicken'],
      offTags: ['en:poultries', 'en:chickens'],
    ),
    _WeightedRule(
      categoryId: 'et_tavuk',
      subCategory: 'Balık & Deniz Ürünleri',
      weight: 140,
      exactPhrases: ['ton baligi', 'dardanel', 'superfresh ton', 'somon', 'hamsi', 'levrek', 'cipura'],
      wholeWords: ['balik', 'somon', 'hamsi', 'levrek', 'cipura', 'tuna'],
      offTags: ['en:fishes', 'en:tunas', 'en:seafood'],
    ),

    // ── TEMEL GIDA ──
    _WeightedRule(
      categoryId: 'temel_gida',
      subCategory: 'Makarna & Erişte',
      weight: 145,
      exactPhrases: [
        'burgu makarna', 'kalem makarna', 'spagetti', 'fiyonk makarna', 'sehriye',
        'arpa sehriye', 'tel sehriye', 'kuskus', 'eriste', 'noodle', 'indomie',
        'filiz makarna', 'barilla', 'pastavilla', 'ankara makarna', 'oba makarna', 'mutlu makarna',
      ],
      wholeWords: ['makarna', 'spagetti', 'sehriye', 'eriste', 'noodle', 'kuskus', 'pasta'],
      offTags: ['en:pastas', 'en:noodles', 'en:spaghetti'],
    ),
    _WeightedRule(
      categoryId: 'temel_gida',
      subCategory: 'Bakliyat & Pirinç',
      weight: 140,
      exactPhrases: [
        'baldo pirinc', 'osmancik pirinc', 'pilavlik bulgur', 'koftelik bulgur',
        'kirmizi mercimek', 'yesil mercimek', 'kuru fasulye', 'nohut', 'barbunya',
        'yayla bakliyat', 'duru bulgur', 'reis bakliyat', 'tat bakliyat',
      ],
      wholeWords: ['pirinc', 'bulgur', 'mercimek', 'nohut', 'barbunya', 'bakliyat', 'rice'],
      offTags: ['en:rices', 'en:lentils', 'en:chickpeas', 'en:legumes'],
    ),
    _WeightedRule(
      categoryId: 'temel_gida',
      subCategory: 'Un, Şeker & Tuz',
      weight: 140,
      exactPhrases: [
        'bugday unu', 'toz seker', 'kup seker', 'pudra sekeri', 'sofra tuzu',
        'kaya tuzu', 'iyotlu tuz', 'kabartma tozu', 'vanilin', 'kuru maya', 'instant maya',
        'soke un', 'sinangil', 'torku seker', 'billur tuz', 'dr oetker', 'pakmaya',
      ],
      wholeWords: ['un', 'seker', 'tuz', 'maya', 'nisasta', 'irmik', 'flour', 'sugar', 'salt'],
      offTags: ['en:flours', 'en:sugars', 'en:salts'],
    ),
    _WeightedRule(
      categoryId: 'temel_gida',
      subCategory: 'Baharatlar & Çeşniler',
      weight: 140,
      exactPhrases: [
        'pul biber', 'karabiber', 'kimyon', 'kekik', 'sumak', 'nane baharat',
        'kirmizi toz biber', 'zerdecal', 'tarcin', 'isot', 'corek otu', 'susam',
        'bagdat baharat', 'arifoğlu', 'arifoglu',
      ],
      wholeWords: ['karabiber', 'kimyon', 'kekik', 'sumak', 'isot', 'tarcin', 'baharat'],
      offTags: ['en:spices', 'en:herbs'],
    ),

    // ── HAZIR & DONUK ──
    _WeightedRule(
      categoryId: 'dondurulmus',
      subCategory: 'Pizza & Börek',
      weight: 145,
      exactPhrases: ['dondurulmus pizza', 'superfresh pizza', 'dr oetker pizza', 'dondurulmus borek', 'milfoy hamuru'],
      wholeWords: ['pizza'],
      offTags: ['en:frozen-pizzas', 'en:frozen-foods'],
    ),
    _WeightedRule(
      categoryId: 'dondurulmus',
      subCategory: 'Patates & Kroket',
      weight: 145,
      exactPhrases: ['dondurulmus patates', 'parmak patates', 'elma dilim patates', 'kroket', 'sogan halkasi', 'nugget', 'snitzel'],
      wholeWords: ['kroket', 'nugget', 'snitzel'],
    ),
    _WeightedRule(
      categoryId: 'dondurulmus',
      subCategory: 'Mantı & Köfte',
      weight: 145,
      exactPhrases: ['kayseri mantisi', 'dondurulmus manti', 'icli kofte', 'hazir kofte', 'inegol kofte'],
      wholeWords: ['manti'],
    ),

    // ── MANAV (En düşük öncelik: Sadece GERÇEK taze meyve/sebze/kuruyemiş!) ──
    _WeightedRule(
      categoryId: 'manav',
      subCategory: 'Kuruyemiş & Kuru Meyve',
      weight: 130,
      exactPhrases: [
        'ay cekirdegi', 'kabak cekirdegi', 'antep fistigi', 'yer fistigi', 'kavrulmus findik',
        'cig badem', 'kaju', 'leblebi', 'karisik kuruyemis', 'kuru uzum', 'kuru kayisi',
        'kuru incir', 'hurma', 'tadim', 'peyman', 'master nut',
      ],
      wholeWords: ['cekirdek', 'leblebi', 'kaju', 'kuruyemis', 'hurma', 'ceviz', 'badem', 'findik', 'fistik'],
      offTags: ['en:nuts', 'en:dried-fruits', 'en:sunflower-seeds'],
    ),
    _WeightedRule(
      categoryId: 'manav',
      subCategory: 'Taze Meyve',
      weight: 105,
      exactPhrases: ['taze meyve', 'yerli elma', 'ithal muz', 'washington portakal'],
      wholeWords: [
        'elma', 'muz', 'portakal', 'mandalina', 'cilek', 'karpuz', 'kavun',
        'uzum', 'armut', 'kiraz', 'seftali', 'nar', 'kivi', 'avokado', 'limon',
        'kayisi', 'erik', 'ayva', 'incir',
      ],
      offTags: ['en:fresh-fruits'],
      defaultUnit: 'Kg',
    ),
    _WeightedRule(
      categoryId: 'manav',
      subCategory: 'Taze Sebze',
      weight: 105,
      exactPhrases: ['salkim domates', 'cengeloy salatalik', 'taze fasulye', 'carliston biber', 'kapya biber'],
      wholeWords: [
        'domates', 'salatalik', 'biber', 'patates', 'sogan', 'patlican',
        'kabak', 'havuc', 'brokoli', 'ispanak', 'sarimsak', 'karnabahar', 'lahana', 'pirasa',
      ],
      offTags: ['en:fresh-vegetables'],
      defaultUnit: 'Kg',
    ),
    _WeightedRule(
      categoryId: 'manav',
      subCategory: 'Yeşillikler & Otlar',
      weight: 110,
      wholeWords: ['maydanoz', 'dereotu', 'roka', 'marul', 'tere', 'kivircik', 'yesillik'],
      defaultUnit: 'Demet',
    ),
  ];

  /// Yapay Zeka Ağırlıklı Türkçe Sınıflandırıcı:
  /// - Türkçe aroma eklerini (-lı/-li/-lu/-lü: çilekli, elmalı, sütlü, fındıklı, limonlu...)
  ///   taze meyve/sebze/süt ile karıştırmaz!
  /// - Bileşik ürün adlarını ("çamaşır suyu", "zeytinyağı", "eti cin", "domates salçası") kesin tanır.
  /// - OpenFoodFacts/BeautyFacts/ProductsFacts taksonomi etiketlerini de puanlar.
  /// - En güçlü eşleşme + en iyi 3 alternatif kategori önerisi + güven yüzdesi döndürür.
  BarcodeLookupResult classifyProductByText(
    String text, {
    String brandHint = '',
    String quantityHint = '',
    List<String> externalTags = const [],
    String? domainHint,
  }) {
    final fullLower = _trLower('$brandHint $text');
    final folded = _asciiFold('$brandHint $text');

    // Kelime tokenları (noktalama & sayılardan arındırılmış tam kelimeler)
    final tokens = folded
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 2)
        .toSet();

    // 1. Birim & Miktar tespiti (örn: 6x200 ml, 1.5 L, 500 g, 330 ml, 2 kg, 16'lı)
    String unitType = 'Adet';
    String unitQty = '1';

    final unitSearch = _trLower('$quantityHint $fullLower');
    final multiPackMatch =
        RegExp(r'(\d+)\s*[x×*]\s*(\d+(?:[.,]\d+)?)\s*(ml|l|lt|g|gr)\b')
            .firstMatch(unitSearch);
    final mlMatch = RegExp(r'(\d+(?:[.,]\d+)?)\s*(ml|mililitre)\b')
        .firstMatch(unitSearch);
    final lMatch = RegExp(r'(\d+(?:[.,]\d+)?)\s*(lt|l|litre)\b')
        .firstMatch(unitSearch);
    final kgMatch = RegExp(r'(\d+(?:[.,]\d+)?)\s*(kg|kilo|kilogram)\b')
        .firstMatch(unitSearch);
    final gMatch = RegExp(r'(\d+(?:[.,]\d+)?)\s*(gr|g|gram)\b')
        .firstMatch(unitSearch);
    final packMatch = RegExp(r"(\d+)\s*(li|lı|lu|lü|'lı|'li|paket|adet)\b")
        .firstMatch(unitSearch);

    if (multiPackMatch != null) {
      unitType = 'Paket';
      unitQty = multiPackMatch.group(1)!;
    } else if (mlMatch != null) {
      unitType = 'Mililitre (ml)';
      unitQty = mlMatch.group(1)!.replaceAll(',', '.');
    } else if (lMatch != null) {
      unitType = 'Litre (L)';
      unitQty = lMatch.group(1)!.replaceAll(',', '.');
    } else if (kgMatch != null) {
      unitType = 'Kg';
      unitQty = kgMatch.group(1)!.replaceAll(',', '.');
    } else if (gMatch != null) {
      unitType = 'Gram (g)';
      unitQty = gMatch.group(1)!.replaceAll(',', '.');
    } else if (packMatch != null) {
      unitType = 'Paket';
      unitQty = packMatch.group(1)!;
    }

    // 2. Ağırlıklı Kategori & Alt Kategori Skorlama
    final tagSet = externalTags.map((e) => e.toLowerCase().trim()).toSet();
    final scores = <String, ({int score, _WeightedRule rule})>{};

    for (final rule in _rules) {
      int score = 0;

      // A) Tam bileşik ifade eşleşmesi (en güçlü sinyal)
      for (final phrase in rule.exactPhrases) {
        if (folded.contains(phrase)) {
          score += rule.weight;
        }
      }

      // B) Tam kelime eşleşmesi (aroma ekli sıfatları örn: "elmali", "cilekli", "sutlu", "findikli" HARİÇ tutar!)
      for (final word in rule.wholeWords) {
        if (tokens.contains(word)) {
          score += (rule.weight * 0.82).round();
        }
      }

      // C) OpenFoodFacts / BeautyFacts / ProductsFacts resmi kategori taksonomisi
      for (final tag in rule.offTags) {
        if (tagSet.contains(tag)) {
          score += 95;
        }
      }

      // D) Veritabanı kaynak alanı (domainHint) desteği
      if (domainHint == 'beauty' && rule.categoryId == 'kisisel_bakim') {
        score += 45;
      } else if (domainHint == 'products' && rule.categoryId == 'temizlik') {
        score += 45;
      } else if (domainHint == 'pet' && rule.categoryId == 'evcil_hayvan') {
        score += 55;
      }

      if (score > 0) {
        final key = '${rule.categoryId}|${rule.subCategory}';
        final prev = scores[key];
        if (prev == null || score > prev.score) {
          scores[key] = (score: score, rule: rule);
        }
      }
    }

    // Skorlara göre sırala
    final ranked = scores.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    String cat = 'temel_gida';
    String sub = 'Bakliyat & Pirinç';
    bool isAlcohol = false;
    double confidence = 0.35;

    if (ranked.isNotEmpty) {
      final top = ranked.first;
      cat = top.rule.categoryId;
      sub = top.rule.subCategory;
      isAlcohol = top.rule.isAlcohol;
      if (unitType == 'Adet' && top.rule.defaultUnit != null) {
        unitType = top.rule.defaultUnit!;
      }
      // Güven skoru hesabı
      final secondScore = ranked.length > 1 ? ranked[1].score : 0;
      if (top.score >= 150 && (top.score - secondScore) >= 30) {
        confidence = 0.96;
      } else if (top.score >= 110) {
        confidence = 0.86;
      } else {
        confidence = 0.72;
      }
    } else if (domainHint == 'beauty') {
      cat = 'kisisel_bakim';
      sub = 'Duş Jeli & Sabun';
      confidence = 0.65;
    } else if (domainHint == 'products') {
      cat = 'temizlik';
      sub = 'Yüzey & Banyo Temizleyici';
      confidence = 0.65;
    } else if (domainHint == 'pet') {
      cat = 'evcil_hayvan';
      sub = 'Kedi Maması';
      confidence = 0.65;
    }

    final alternatives = ranked
        .take(3)
        .map((r) => CategorySuggestion(
              categoryId: r.rule.categoryId,
              subCategory: r.rule.subCategory,
              score: r.score,
            ))
        .toList();

    final catObj = findMarketCategory(cat);
    final desc =
        '${catObj?.name ?? 'Market'} • $sub reyonundan özenle seçilmiş ürün ($unitQty ${shortUnitLabel(unitType)}).';

    return BarcodeLookupResult(
      barcode: '',
      name: text.trim(),
      brand: brandHint,
      categoryId: cat,
      subCategory: sub,
      unitType: unitType,
      unitQuantity: unitQty,
      imageUrl: '',
      description: desc,
      isAlcohol: isAlcohol,
      found: ranked.isNotEmpty,
      source: 'Yapay Zeka v2',
      confidence: confidence,
      alternatives: alternatives,
    );
  }

  /// Yapay Zeka Müşteri Alışveriş Listesi / Tarif Çözümleyici
  List<AiShoppingMatch> matchShoppingPrompt(
    String prompt,
    List<MarketProduct> inventory,
  ) {
    final available = inventory.where((p) => p.isInStock).toList();
    if (available.isEmpty) return [];

    final lower = _trLower(prompt.trim());

    List<String> requestedTokens = [];
    if (lower.contains('kahvalt')) {
      requestedTokens = [
        'peynir',
        'zeytin',
        'yumurta',
        'süt',
        'ekmek',
        'domates',
        'tereyağ',
        'bal'
      ];
    } else if (lower.contains('makarna')) {
      requestedTokens = ['makarna', 'salça', 'sıvı yağ', 'yoğurt', 'peynir'];
    } else if (lower.contains('misafir') ||
        lower.contains('film') ||
        lower.contains('maç')) {
      requestedTokens = [
        'cips',
        'kola',
        'çikolata',
        'bisküvi',
        'kuruyemiş',
        'maden suyu'
      ];
    } else if (lower.contains('temizlik')) {
      requestedTokens = [
        'deterjan',
        'bulaşık',
        'tuvalet kağıdı',
        'yüzey',
        'çamaşır suyu'
      ];
    } else if (lower.contains('menemen')) {
      requestedTokens = ['domates', 'biber', 'yumurta', 'ekmek', 'peynir'];
    } else if (lower.contains('temel') ||
        lower.contains('mutfak') ||
        lower.contains('bütçe')) {
      requestedTokens = [
        'ekmek',
        'süt',
        'yumurta',
        'makarna',
        'pirinç',
        'sıvı yağ',
        'su',
        'domates'
      ];
    } else {
      requestedTokens = lower
          .split(RegExp(r'[,\n;]+|\bve\b'))
          .map((e) => e.trim())
          .where((e) => e.length >= 2)
          .toList();
    }

    final results = <AiShoppingMatch>[];
    final usedIds = <String>{};

    for (final token in requestedTokens) {
      int qty = 1;
      String cleanQuery = token;
      final qtyPrefix = RegExp(r'^(\d+)\s*(adet|tane|kg|kilo|lt|paket)?\s+(.+)$')
          .firstMatch(token);
      if (qtyPrefix != null) {
        qty = (int.tryParse(qtyPrefix.group(1) ?? '1') ?? 1).clamp(1, 20);
        cleanQuery = qtyPrefix.group(3)!.trim();
      }

      MarketProduct? best;
      int bestScore = 0;

      for (final prod in available) {
        if (usedIds.contains(prod.id)) continue;
        final hay = _trLower(
            '${prod.name} ${prod.brand} ${prod.subCategory} ${prod.categoryId} ${prod.tags.join(' ')}');
        int score = 0;
        if (_trLower(prod.name).contains(cleanQuery)) score += 100;
        if (hay.contains(cleanQuery)) score += 60;
        for (final word in cleanQuery.split(' ')) {
          if (word.length >= 3 && hay.contains(word)) {
            score += 25;
          }
        }
        if (prod.hasDiscount) score += 5;
        if (score > bestScore) {
          bestScore = score;
          best = prod;
        }
      }

      if (best != null && bestScore >= 25) {
        usedIds.add(best.id);
        results.add(AiShoppingMatch(
          requestedText: token,
          suggestedQuantity: qty,
          matchedProduct: best,
        ));
      } else {
        results.add(AiShoppingMatch(
          requestedText: token,
          suggestedQuantity: qty,
          matchedProduct: null,
        ));
      }
    }

    return results;
  }

  /// Sepetteki ürünlere göre "Bunları Unutmuş Olabilirsin" AI önerileri
  List<MarketProduct> recommendComplementary(
    List<MarketCartItem> cartItems,
    List<MarketProduct> inventory,
  ) {
    final inCartIds = cartItems.map((e) => e.product.id).toSet();
    final inCartCats = cartItems.map((e) => e.product.categoryId).toSet();
    final candidates =
        inventory.where((p) => p.isInStock && !inCartIds.contains(p.id)).toList();

    candidates.sort((a, b) {
      int score(MarketProduct p) {
        int s = 0;
        if (p.hasDiscount) s += 30;
        if (inCartCats.contains('kahvaltilik') &&
            (p.categoryId == 'firin' || p.categoryId == 'icecek')) s += 40;
        if (inCartCats.contains('atistirmalik') && p.categoryId == 'icecek') {
          s += 45;
        }
        if (inCartCats.contains('temel_gida') && p.categoryId == 'manav') {
          s += 35;
        }
        if (p.subCategory.contains('Su')) s += 20;
        s += p.salesCount;
        return s;
      }

      return score(b).compareTo(score(a));
    });

    return candidates.take(6).toList();
  }
}
