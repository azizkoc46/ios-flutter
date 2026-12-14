import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class MarketCategory {
  final String id;
  final String name;
  final String emoji;
  final Color color;
  final IconData icon;
  final List<String> subCategories;

  const MarketCategory({
    required this.id,
    required this.name,
    required this.emoji,
    required this.color,
    required this.icon,
    required this.subCategories,
  });
}

const List<MarketCategory> kMarketCategories = [
  MarketCategory(
    id: 'icecek',
    name: 'İçecek',
    emoji: '🥤',
    color: Color(0xFF0EA5E9),
    icon: CupertinoIcons.drop_fill,
    subCategories: [
      'Gazlı İçecekler',
      'Gazsız İçecekler',
      'Su & Maden Suyu',
      'Meyve Suyu',
      'Soğuk Çay & Kahve',
      'Enerji & Spor İçecekleri',
      'Çay & Kahve (Sıcak)',
      'Alkollü İçecekler (18+)',
    ],
  ),
  MarketCategory(
    id: 'manav',
    name: 'Manav',
    emoji: '🥬',
    color: Color(0xFF10B981),
    icon: Icons.eco_rounded,
    subCategories: [
      'Taze Meyve',
      'Taze Sebze',
      'Yeşillikler & Otlar',
      'Kuruyemiş & Kuru Meyve',
      'Mevsim Sepetleri',
    ],
  ),
  MarketCategory(
    id: 'kahvaltilik',
    name: 'Kahvaltılık',
    emoji: '🧀',
    color: Color(0xFFF59E0B),
    icon: Icons.egg_alt_rounded,
    subCategories: [
      'Peynir Çeşitleri',
      'Zeytin Çeşitleri',
      'Süt & Yoğurt',
      'Tereyağı & Margarin',
      'Yumurta',
      'Bal, Reçel & Tahin',
      'Şarküteri (Sucuk/Salam)',
      'Kahvaltılık Gevrek',
    ],
  ),
  MarketCategory(
    id: 'firin',
    name: 'Fırın & Pastane',
    emoji: '🥖',
    color: Color(0xFFD97706),
    icon: Icons.bakery_dining_rounded,
    subCategories: [
      'Ekmek Çeşitleri',
      'Simit & Poğaça',
      'Börek & Yufka',
      'Pasta & Tatlı',
      'Lavaş & Tost Ekmeği',
    ],
  ),
  MarketCategory(
    id: 'et_tavuk',
    name: 'Et, Tavuk & Balık',
    emoji: '🥩',
    color: Color(0xFFEF4444),
    icon: Icons.set_meal_rounded,
    subCategories: [
      'Kırmızı Et',
      'Tavuk & Hindi',
      'Balık & Deniz Ürünleri',
      'Köfte & Hazır Et',
    ],
  ),
  MarketCategory(
    id: 'temel_gida',
    name: 'Temel Gıda',
    emoji: '🥫',
    color: Color(0xFFEA580C),
    icon: Icons.rice_bowl_rounded,
    subCategories: [
      'Bakliyat & Pirinç',
      'Makarna & Erişte',
      'Sıvı Yağ & Zeytinyağı',
      'Un, Şeker & Tuz',
      'Salça, Sos & Konserve',
      'Baharatlar & Çeşniler',
      'Çorba & Bulyon',
    ],
  ),
  MarketCategory(
    id: 'atistirmalik',
    name: 'Atıştırmalık',
    emoji: '🍫',
    color: Color(0xFF8B5CF6),
    icon: Icons.cookie_rounded,
    subCategories: [
      'Çikolata & Gofret',
      'Bisküvi & Kek',
      'Cips & Kraker',
      'Şekerleme & Sakız',
      'Dondurma',
    ],
  ),
  MarketCategory(
    id: 'dondurulmus',
    name: 'Hazır & Donuk',
    emoji: '❄️',
    color: Color(0xFF06B6D4),
    icon: CupertinoIcons.snow,
    subCategories: [
      'Pizza & Börek',
      'Patates & Kroket',
      'Hazır Yemek & Meze',
      'Mantı & Köfte',
    ],
  ),
  MarketCategory(
    id: 'temizlik',
    name: 'Temizlik & Ev',
    emoji: '🧴',
    color: Color(0xFF2563EB),
    icon: Icons.cleaning_services_rounded,
    subCategories: [
      'Çamaşır Deterjanı',
      'Bulaşık Bakım',
      'Yüzey & Banyo Temizleyici',
      'Kağıt Ürünleri (Peçete/Havlu)',
      'Çöp Poşeti & Mutfak Sarf',
    ],
  ),
  MarketCategory(
    id: 'kisisel_bakim',
    name: 'Kişisel Bakım',
    emoji: '🪥',
    color: Color(0xFFEC4899),
    icon: Icons.spa_rounded,
    subCategories: [
      'Şampuan & Saç Bakımı',
      'Duş Jeli & Sabun',
      'Ağız & Diş Bakımı',
      'Deodorant & Parfüm',
      'Bebek Bezi & Bakım',
      'Tıraş & Hijyen',
    ],
  ),
  MarketCategory(
    id: 'evcil_hayvan',
    name: 'Evcil Hayvan',
    emoji: '🐾',
    color: Color(0xFF14B8A6),
    icon: Icons.pets_rounded,
    subCategories: [
      'Kedi Maması',
      'Köpek Maması',
      'Kedi Kumu & Aksesuar',
      'Kuş & Balık Yemi',
    ],
  ),
];

MarketCategory? findMarketCategory(String idOrName) {
  final lower = idOrName.trim().toLowerCase();
  for (final cat in kMarketCategories) {
    if (cat.id.toLowerCase() == lower || cat.name.toLowerCase() == lower) {
      return cat;
    }
  }
  return null;
}

const List<String> kMarketUnits = [
  'Adet',
  'Kg',
  'Gram (g)',
  'Litre (L)',
  'Mililitre (ml)',
  'Paket',
  'Koli',
  'Demet',
  'Kavanoz',
  'Şişe',
  'Kutu',
];

String shortUnitLabel(String unitType) {
  switch (unitType) {
    case 'Gram (g)':
      return 'g';
    case 'Litre (L)':
      return 'L';
    case 'Mililitre (ml)':
      return 'ml';
    default:
      return unitType;
  }
}

const List<String> kTurkishBanks = [
  'Ziraat Bankası',
  'Türkiye İş Bankası',
  'Garanti BBVA',
  'VakıfBank',
  'Halkbank',
  'Yapı Kredi',
  'Akbank',
  'QNB Bank',
  'DenizBank',
  'TEB',
  'Enpara.com',
  'Kuveyt Türk',
  'Albaraka Türk',
  'Türkiye Finans',
  'ING Bank',
  'Şekerbank',
  'Papara',
  'Diğer Banka',
];
