import 'dart:convert';
import 'package:http/http.dart' as http;
import '../market_categories.dart';
import '../models/market_models.dart';

class BarcodeLookupResult {
  final String barcode;
  final String name;
  final String brand;
  final String categoryId;
  final String subCategory;
  final String unitType;
  final String unitQuantity;
  final String imageUrl;
  final String description;
  final bool isAlcohol;
  final bool found;
  final String source;

  const BarcodeLookupResult({
    required this.barcode,
    required this.name,
    required this.brand,
    required this.categoryId,
    required this.subCategory,
    required this.unitType,
    required this.unitQuantity,
    required this.imageUrl,
    required this.description,
    required this.isAlcohol,
    required this.found,
    required this.source,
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

/// Yapay Zeka & Barkod Tanıma Servisi
///
/// 1. Open Food Facts TR + Global API üzerinden gerçek EAN-13/EAN-8/UPC barkodlarını tanır.
/// 2. Türkiye'deki en popüler 869 barkodlarını anında çözer.
/// 3. Ürün adından otomatik kategori, alt kategori, birim (Kg/Litre/ml/g/Adet) ve açıklama üretir.
/// 4. Müşteri tarafında "Yapay Zeka Market Asistanı" ile serbest metin/tarif listesini
///    marketin canlı stoktaki ürünleriyle eşleştirir.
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

  /// Barkod numarasından ürünü otomatik tanı (Yerel + OpenFoodFacts TR + Global)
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

    // 1. Hızlı yerel TR barkod tablosu
    final local = _localTrBarcodes[code];
    if (local != null) {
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
        imageUrl: '',
        description: '$brand kalitesiyle $name.',
        isAlcohol: false,
        found: true,
        source: 'TR Katalog',
      );
    }

    // 2. Open Food Facts TR & World API
    final urls = [
      'https://tr.openfoodfacts.org/api/v2/product/$code.json?fields=product_name,product_name_tr,brands,quantity,categories_tags,image_front_url,image_url,generic_name_tr',
      'https://world.openfoodfacts.org/api/v2/product/$code.json?fields=product_name,product_name_tr,brands,quantity,categories_tags,image_front_url,image_url',
    ];

    for (final url in urls) {
      try {
        final resp = await http
            .get(Uri.parse(url), headers: {'User-Agent': 'PazarcikPortalMarket/1.0'})
            .timeout(const Duration(seconds: 7));
        if (resp.statusCode == 200) {
          final json = jsonDecode(resp.body) as Map<String, dynamic>;
          if (json['status'] == 1 && json['product'] is Map<String, dynamic>) {
            final p = json['product'] as Map<String, dynamic>;
            final rawName = (p['product_name_tr'] ??
                    p['product_name'] ??
                    p['generic_name_tr'] ??
                    '')
                .toString()
                .trim();
            final brand = (p['brands'] ?? '').toString().split(',').first.trim();
            final qtyText = (p['quantity'] ?? '').toString().trim();
            final imageUrl =
                (p['image_front_url'] ?? p['image_url'] ?? '').toString().trim();
            final catTags = (p['categories_tags'] is List)
                ? (p['categories_tags'] as List).join(' ')
                : '';

            if (rawName.isNotEmpty) {
              final fullTitle = brand.isNotEmpty &&
                      !rawName.toLowerCase().contains(brand.toLowerCase())
                  ? '$brand $rawName'
                  : rawName;
              final parsed = classifyProductByText(
                '$fullTitle $qtyText $catTags',
                quantityHint: qtyText,
              );
              return BarcodeLookupResult(
                barcode: code,
                name: qtyText.isNotEmpty &&
                        !fullTitle.toLowerCase().contains(qtyText.toLowerCase())
                    ? '$fullTitle $qtyText'
                    : fullTitle,
                brand: brand,
                categoryId: parsed.categoryId,
                subCategory: parsed.subCategory,
                unitType: parsed.unitType,
                unitQuantity: parsed.unitQuantity,
                imageUrl: imageUrl,
                description: parsed.description,
                isAlcohol: parsed.isAlcohol,
                found: true,
                source: 'OpenFoodFacts AI',
              );
            }
          }
        }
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
    );
  }

  /// Yapay Zeka Akıllı Sınıflandırıcı: Ürün adından kategori, alt kategori, birim & miktar tahmin eder
  BarcodeLookupResult classifyProductByText(
    String text, {
    String quantityHint = '',
  }) {
    final lower = text.toLowerCase();

    // 1. Birim & Miktar tespiti (örn: 1.5 L, 500 g, 330 ml, 2 kg, 6'lı)
    String unitType = 'Adet';
    String unitQty = '1';

    final unitSearch = '${quantityHint.toLowerCase()} $lower';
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

    if (mlMatch != null) {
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

    // 2. Kategori & Alt Kategori tespiti
    String cat = 'temel_gida';
    String sub = 'Bakliyat & Pirinç';
    bool isAlcohol = false;

    bool hasAny(List<String> keys) => keys.any((k) => lower.contains(k));

    if (hasAny(['bira', 'şarap', 'sarap', 'rakı', 'raki', 'viski', 'votka', 'cin', 'alkol', 'beer', 'wine', 'efes', 'tuborg', 'bomonti'])) {
      cat = 'icecek';
      sub = 'Alkollü İçecekler (18+)';
      isAlcohol = true;
    } else if (hasAny(['kola', 'cola', 'fanta', 'sprite', 'gazoz', 'pepsi', 'yedigün', 'schweppes', 'fruko', 'uludağ'])) {
      cat = 'icecek';
      sub = 'Gazlı İçecekler';
    } else if (hasAny(['maden suyu', 'soda', 'su ', ' su', 'erikli', 'saka', 'hayat su', 'beypazarı', 'kızılay', 'damacana'])) {
      cat = 'icecek';
      sub = 'Su & Maden Suyu';
    } else if (hasAny(['meyve suyu', 'vişne', 'şeftali suyu', 'portakal suyu', 'cappy', 'dimes', 'tamek'])) {
      cat = 'icecek';
      sub = 'Meyve Suyu';
    } else if (hasAny(['ice tea', 'fuse tea', 'lipton', 'soğuk çay', 'soğuk kahve', 'nescafe xpress', 'did'])) {
      cat = 'icecek';
      sub = 'Soğuk Çay & Kahve';
    } else if (hasAny(['red bull', 'monster', 'burn', 'enerji', 'powerade'])) {
      cat = 'icecek';
      sub = 'Enerji & Spor İçecekleri';
    } else if (hasAny(['çaykur', 'çay ', 'kahve', 'türk kahvesi', 'nescafe', 'jacobs'])) {
      cat = 'icecek';
      sub = 'Çay & Kahve (Sıcak)';
    } else if (hasAny(['şalgam', 'salgam', 'ayran', 'kefir', 'limonata', 'gazsız'])) {
      cat = 'icecek';
      sub = 'Gazsız İçecekler';
    } else if (hasAny(['elma', 'muz', 'portakal', 'mandalina', 'çilek', 'cilek', 'karpuz', 'kavun', 'üzüm', 'armut', 'kiraz', 'şeftali', 'nar', 'kivi', 'avokado', 'limon'])) {
      cat = 'manav';
      sub = 'Taze Meyve';
      if (unitType == 'Adet') unitType = 'Kg';
    } else if (hasAny(['domates', 'salatalık', 'salatalik', 'biber', 'patates', 'soğan', 'sogan', 'patlıcan', 'kabak', 'havuç', 'brokoli', 'ıspanak', 'sarımsak', 'fasulye'])) {
      cat = 'manav';
      sub = 'Taze Sebze';
      if (unitType == 'Adet') unitType = 'Kg';
    } else if (hasAny(['maydanoz', 'dereotu', 'roka', 'marul', 'nane', 'tere', 'yeşillik', 'kıvırcık'])) {
      cat = 'manav';
      sub = 'Yeşillikler & Otlar';
      if (unitType == 'Adet') unitType = 'Demet';
    } else if (hasAny(['fıstık', 'fındık', 'badem', 'ceviz', 'çekirdek', 'leblebi', 'kaju', 'kuruyemiş'])) {
      cat = 'manav';
      sub = 'Kuruyemiş & Kuru Meyve';
    } else if (hasAny(['peynir', 'kaşar', 'kasar', 'beyaz peynir', 'lor', 'labne', 'tulum', 'hellim', 'süzme'])) {
      cat = 'kahvaltilik';
      sub = 'Peynir Çeşitleri';
    } else if (hasAny(['zeytin', 'siyah zeytin', 'yeşil zeytin', 'marmarabirlik'])) {
      cat = 'kahvaltilik';
      sub = 'Zeytin Çeşitleri';
    } else if (hasAny(['süt', 'sut', 'yoğurt', 'yogurt', 'kaymak', 'krema', 'milk'])) {
      cat = 'kahvaltilik';
      sub = 'Süt & Yoğurt';
    } else if (hasAny(['tereyağ', 'tereyag', 'margarin', 'becel', 'sana'])) {
      cat = 'kahvaltilik';
      sub = 'Tereyağı & Margarin';
    } else if (hasAny(['yumurta', 'egg'])) {
      cat = 'kahvaltilik';
      sub = 'Yumurta';
    } else if (hasAny(['bal', 'reçel', 'recel', 'tahin', 'pekmez', 'nutella', 'sarelle', 'fındık kreması'])) {
      cat = 'kahvaltilik';
      sub = 'Bal, Reçel & Tahin';
    } else if (hasAny(['sucuk', 'salam', 'sosis', 'pastırma', 'jambon', 'kavurma'])) {
      cat = 'kahvaltilik';
      sub = 'Şarküteri (Sucuk/Salam)';
    } else if (hasAny(['ekmek', 'somun', 'baget', 'tost ekmeği', 'lavaş', 'pide'])) {
      cat = 'firin';
      sub = 'Ekmek Çeşitleri';
    } else if (hasAny(['simit', 'poğaça', 'açma', 'kruvasan'])) {
      cat = 'firin';
      sub = 'Simit & Poğaça';
    } else if (hasAny(['börek', 'yufka', 'baklava', 'pasta', 'tatlı'])) {
      cat = 'firin';
      sub = 'Börek & Yufka';
    } else if (hasAny(['kıyma', 'kuşbaşı', 'bonfile', 'antrikot', 'dana', 'kuzu'])) {
      cat = 'et_tavuk';
      sub = 'Kırmızı Et';
      if (unitType == 'Adet') unitType = 'Kg';
    } else if (hasAny(['tavuk', 'piliç', 'baget', 'kanat', 'göğüs', 'hindi', 'banvit', 'şenpiliç'])) {
      cat = 'et_tavuk';
      sub = 'Tavuk & Hindi';
    } else if (hasAny(['balık', 'somon', 'hamsi', 'levrek', 'çipura', 'ton balığı'])) {
      cat = 'et_tavuk';
      sub = 'Balık & Deniz Ürünleri';
    } else if (hasAny(['makarna', 'spagetti', 'erişte', 'noodle', 'filiz', 'barilla'])) {
      cat = 'temel_gida';
      sub = 'Makarna & Erişte';
    } else if (hasAny(['ayçiçek', 'zeytinyağı', 'sıvı yağ', 'yudum', 'komili', 'orkide'])) {
      cat = 'temel_gida';
      sub = 'Sıvı Yağ & Zeytinyağı';
    } else if (hasAny(['pirinç', 'bulgur', 'mercimek', 'nohut', 'kuru fasulye', 'yayla', 'duru'])) {
      cat = 'temel_gida';
      sub = 'Bakliyat & Pirinç';
    } else if (hasAny(['un ', 'şeker', 'seker', 'tuz'])) {
      cat = 'temel_gida';
      sub = 'Un, Şeker & Tuz';
    } else if (hasAny(['salça', 'ketçap', 'mayonez', 'konserve', 'turşu', 'sirke', 'nar ekşisi'])) {
      cat = 'temel_gida';
      sub = 'Salça, Sos & Konserve';
    } else if (hasAny(['çikolata', 'gofret', 'tadelle', 'albeni', 'metro', 'snickers', 'kinder', 'milka'])) {
      cat = 'atistirmalik';
      sub = 'Çikolata & Gofret';
    } else if (hasAny(['bisküvi', 'kek', 'browni', 'halley', 'petibör', 'oreo', 'burçak', 'pötibör'])) {
      cat = 'atistirmalik';
      sub = 'Bisküvi & Kek';
    } else if (hasAny(['cips', 'doritos', 'lays', 'ruffles', 'pringles', 'kraker', 'çubuk'])) {
      cat = 'atistirmalik';
      sub = 'Cips & Kraker';
    } else if (hasAny(['dondurma', 'magnum', 'cornetto', 'algida'])) {
      cat = 'atistirmalik';
      sub = 'Dondurma';
    } else if (hasAny(['deterjan', 'omo', 'ariel', 'persil', 'yumuşatıcı', 'vernel', 'yumoş'])) {
      cat = 'temizlik';
      sub = 'Çamaşır Deterjanı';
    } else if (hasAny(['fairy', 'pril', 'finish', 'bulaşık'])) {
      cat = 'temizlik';
      sub = 'Bulaşık Bakım';
    } else if (hasAny(['tuvalet kağıdı', 'kağıt havlu', 'peçete', 'selpak', 'solo', 'papia', 'familia'])) {
      cat = 'temizlik';
      sub = 'Kağıt Ürünleri (Peçete/Havlu)';
    } else if (hasAny(['çamaşır suyu', 'domestos', 'cif', 'porçöz', 'yüzey', 'temizleyici'])) {
      cat = 'temizlik';
      sub = 'Yüzey & Banyo Temizleyici';
    } else if (hasAny(['şampuan', 'sampuan', 'head', 'elidor', 'pantene', 'clear', 'saç kremi'])) {
      cat = 'kisisel_bakim';
      sub = 'Şampuan & Saç Bakımı';
    } else if (hasAny(['diş macunu', 'diş fırçası', 'colgate', 'signal', 'sensodyne'])) {
      cat = 'kisisel_bakim';
      sub = 'Ağız & Diş Bakımı';
    } else if (hasAny(['bebek bezi', 'prima', 'sleepy', 'molfix', 'ıslak mendil'])) {
      cat = 'kisisel_bakim';
      sub = 'Bebek Bezi & Bakım';
    } else if (hasAny(['sabun', 'duş jeli', 'dove', 'duru', 'nivea', 'deodorant', 'rexona'])) {
      cat = 'kisisel_bakim';
      sub = 'Duş Jeli & Sabun';
    } else if (hasAny(['kedi', 'köpek', 'mama', 'whiskas', 'felix', 'pedigree'])) {
      cat = 'evcil_hayvan';
      sub = lower.contains('köpek') ? 'Köpek Maması' : 'Kedi Maması';
    } else if (hasAny(['dondurulmuş', 'pizza', 'kroket', 'patates kızartma', 'superfresh'])) {
      cat = 'dondurulmus';
      sub = 'Pizza & Börek';
    }

    final catObj = findMarketCategory(cat);
    final desc =
        '${catObj?.name ?? 'Market'} • $sub reyonundan taze ve güvenilir ürün ($unitQty ${shortUnitLabel(unitType)}).';

    return BarcodeLookupResult(
      barcode: '',
      name: text.trim(),
      brand: '',
      categoryId: cat,
      subCategory: sub,
      unitType: unitType,
      unitQuantity: unitQty,
      imageUrl: '',
      description: desc,
      isAlcohol: isAlcohol,
      found: true,
      source: 'Yapay Zeka Sınıflandırıcı',
    );
  }

  /// Yapay Zeka Müşteri Alışveriş Listesi / Tarif Çözümleyici
  /// Örn: "2 ekmek, süt, domates, yumurta" veya "kahvaltı hazırla"
  List<AiShoppingMatch> matchShoppingPrompt(
    String prompt,
    List<MarketProduct> inventory,
  ) {
    final available = inventory.where((p) => p.isInStock).toList();
    if (available.isEmpty) return [];

    final lower = prompt.toLowerCase().trim();

    // Hazır senaryo / tarif kısayolları
    List<String> requestedTokens = [];
    if (lower.contains('kahvalt')) {
      requestedTokens = ['peynir', 'zeytin', 'yumurta', 'süt', 'ekmek', 'domates', 'tereyağ', 'bal'];
    } else if (lower.contains('makarna')) {
      requestedTokens = ['makarna', 'salça', 'sıvı yağ', 'yoğurt', 'peynir'];
    } else if (lower.contains('misafir') || lower.contains('film') || lower.contains('maç')) {
      requestedTokens = ['cips', 'kola', 'çikolata', 'bisküvi', 'kuruyemiş', 'maden suyu'];
    } else if (lower.contains('temizlik')) {
      requestedTokens = ['deterjan', 'bulaşık', 'tuvalet kağıdı', 'yüzey', 'çamaşır suyu'];
    } else if (lower.contains('menemen')) {
      requestedTokens = ['domates', 'biber', 'yumurta', 'ekmek', 'peynir'];
    } else if (lower.contains('temel') || lower.contains('mutfak') || lower.contains('bütçe')) {
      requestedTokens = ['ekmek', 'süt', 'yumurta', 'makarna', 'pirinç', 'sıvı yağ', 'su', 'domates'];
    } else {
      // Kullanıcının virgül / yeni satır / "ve" ile ayırdığı liste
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
        final hay =
            '${prod.name} ${prod.brand} ${prod.subCategory} ${prod.categoryId} ${prod.tags.join(' ')}'
                .toLowerCase();
        int score = 0;
        if (prod.name.toLowerCase().contains(cleanQuery)) score += 100;
        if (hay.contains(cleanQuery)) score += 60;
        for (final word in cleanQuery.split(' ')) {
          if (word.length >= 3 && hay.contains(word)) {
            score += 25;
          }
        }
        if (prod.hasDiscount) score += 5; // İndirimli olana hafif öncelik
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

    // Tamamlayıcı kategori skorlaması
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
