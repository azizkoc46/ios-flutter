import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../admin/admin_notification_service.dart';
import '../../business/merchant_ad_service.dart';
import '../models/market_models.dart';

/// Market Fırsat & Öne Çıkanlar için tanımlı YALNIZCA 2 adet ek ücretli paket.
class MarketPromoPackageOption {
  final String id;
  final String title;
  final String badge;
  final int extraQuota; // +3 veya +5
  final int totalMonthlyQuota; // 1+3=4 veya 1+5=6
  final double monthlyPrice; // 250 TL veya 500 TL
  final String subtitle;
  final List<String> features;

  const MarketPromoPackageOption({
    required this.id,
    required this.title,
    required this.badge,
    required this.extraQuota,
    required this.totalMonthlyQuota,
    required this.monthlyPrice,
    required this.subtitle,
    required this.features,
  });
}

/// Sistemde izin verilen YALNIZCA 2 adet Market Fırsat & Öne Çıkan paketi.
const List<MarketPromoPackageOption> kMarketPromoPackages = [
  MarketPromoPackageOption(
    id: 'market_promo_1_plus_3',
    title: '1+3 Aylık Fırsat & Öne Çıkan Paketi',
    badge: 'EKONOMİK • 1+3 HAK',
    extraQuota: 3,
    totalMonthlyQuota: 4,
    monthlyPrice: 250.0,
    subtitle: 'Ücretsiz 1 hakkınıza ek +3 hak (Aylık toplam 4 ürün)',
    features: [
      'Aylık 1 ücretsiz hak + 3 ek hak = Toplam 4 ürün',
      'Portal Anasayfa & Market Fırsatları vitrininde öncelikli görünüm',
      'İndirimli ürünlerde otomatik üst sıra avantajı',
      '30 gün boyunca geçerli, ek komisyon yok',
    ],
  ),
  MarketPromoPackageOption(
    id: 'market_promo_1_plus_5',
    title: '1+5 Aylık Fırsat & Öne Çıkan Paketi',
    badge: 'MAKSİMUM VİTRİN • 1+5 HAK',
    extraQuota: 5,
    totalMonthlyQuota: 6,
    monthlyPrice: 500.0,
    subtitle: 'Ücretsiz 1 hakkınıza ek +5 hak (Aylık toplam 6 ürün)',
    features: [
      'Aylık 1 ücretsiz hak + 5 ek hak = Toplam 6 ürün',
      'Portal Anasayfa & Market Fırsatları vitrininde en yüksek görünürlük',
      'Süper İndirim & Günün Fırsatı özel etiketleri',
      '30 gün boyunca geçerli, ek komisyon yok',
    ],
  ),
];

/// Market esnafı aylık 1 ücretsiz hakkını doldurduğunda veya hak artırmak istediğinde
/// açılan paket seçim ve başvuru sayfası.
class MarketPromoPackagesSheet extends StatefulWidget {
  final String marketId;
  final MarketStore? store;
  final int usedThisMonth;
  final String? limitWarningText;

  const MarketPromoPackagesSheet({
    super.key,
    required this.marketId,
    this.store,
    this.usedThisMonth = 0,
    this.limitWarningText,
  });

  static Future<void> show(
    BuildContext context, {
    required String marketId,
    MarketStore? store,
    int usedThisMonth = 0,
    String? limitWarningText,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MarketPromoPackagesSheet(
        marketId: marketId,
        store: store,
        usedThisMonth: usedThisMonth,
        limitWarningText: limitWarningText,
      ),
    );
  }

  @override
  State<MarketPromoPackagesSheet> createState() =>
      _MarketPromoPackagesSheetState();
}

class _MarketPromoPackagesSheetState extends State<MarketPromoPackagesSheet> {
  static const Color _brandPurple = Color(0xFF5D3EBC);
  int _selectedIdx = 0;
  bool _submitting = false;

  Future<void> _submitPackageRequest() async {
    final pkg = kMarketPromoPackages[_selectedIdx];
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() => _submitting = true);
    try {
      String storeName = widget.store?.name ?? 'Online Market';
      String storePhone = widget.store?.phone ?? (user.phoneNumber ?? '');
      String contactName = user.displayName ?? storeName;

      if (widget.store == null) {
        final mDoc = await FirebaseFirestore.instance
            .collection('markets')
            .doc(widget.marketId)
            .get();
        if (mDoc.exists && mDoc.data() != null) {
          storeName = (mDoc.data()!['name'] ?? storeName).toString();
          storePhone = (mDoc.data()!['phone'] ?? storePhone).toString();
        }
      }

      final docRef = await FirebaseFirestore.instance
          .collection('ad_package_requests')
          .add({
        'userId': user.uid,
        'userEmail': user.email ?? '',
        'marketId': widget.marketId,
        'businessName': storeName,
        'contactName': contactName,
        'phone': storePhone,
        'requestType': 'market_promo',
        'packageId': pkg.id,
        'extraQuota': pkg.extraQuota,
        'totalMonthlyQuota': pkg.totalMonthlyQuota,
        'itemName': pkg.title,
        'periodLabel': '1 Aylık (${pkg.totalMonthlyQuota} Hak)',
        'netPrice': pkg.monthlyPrice,
        'vatRate': 0,
        'vatAmount': 0,
        'totalPrice': pkg.monthlyPrice,
        'totalWithVat': pkg.monthlyPrice,
        'note':
            'Market Fırsat & Öne Çıkan ek hak talebi (${pkg.badge} - Aylık ${pkg.monthlyPrice.toInt()} ₺)',
        'contractApproved': true,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      try {
        await AdminNotificationService.instance.notifyAdmin(
          title: '🛒 Market Vitrin Paketi Talebi',
          body:
              '$storeName • ${pkg.title} (${pkg.monthlyPrice.toInt()} ₺/Ay)',
          type: 'ad_package_request',
          docId: docRef.id,
          extra: {
            'marketId': widget.marketId,
            'extraQuota': '${pkg.extraQuota}',
            'price': '${pkg.monthlyPrice.toInt()} ₺/Ay',
          },
        );
      } catch (_) {}

      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '✅ ${pkg.title} talebiniz yönetici onayına iletildi! Onaylandığında aylık ${pkg.totalMonthlyQuota} hakkınız anında açılır.'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Talep gönderilemedi: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openWhatsApp() async {
    final pkg = kMarketPromoPackages[_selectedIdx];
    final storeName = widget.store?.name ?? 'Online Marketim';
    await MerchantAdService.instance.openWhatsApp(
      context: context,
      whatsappNumber: '0546 466 4646',
      message:
          'Merhaba Pazarcık Portal, "$storeName" marketimiz için "${pkg.title}" (${pkg.monthlyPrice.toInt()} ₺/Ay - Aylık ${pkg.totalMonthlyQuota} Fırsat/Öne Çıkan Hakkı) paketini aktif etmek istiyoruz.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentLimit = widget.store?.monthlyPromoLimit ?? 1;
    final selected = kMarketPromoPackages[_selectedIdx];

    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 14, 10),
            child: Row(
              children: [
                const Text('⚡', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Market Fırsat & Öne Çıkan Paketleri',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w900, fontSize: 16),
                      ),
                      Text(
                        'Mevcut Aylık Hakkınız: ${widget.usedThisMonth} / $currentLimit Ürün',
                        style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.limitWarningText != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.orange.shade300),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_rounded,
                              color: Colors.deepOrange, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.limitWarningText!,
                              style: const TextStyle(
                                fontSize: 12.2,
                                color: Color(0xFF9A3412),
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Ücretsiz temel hak bilgisi
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.check_circle_rounded,
                            color: Color(0xFF10B981), size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Her onaylı markete aylık 1 adet Fırsat / Öne Çıkan ürün hakkı ÜCRETSİZ dahildir. Daha fazlası için yalnızca aşağıdaki 2 ek paketten birini seçebilirsiniz:',
                            style: TextStyle(
                                fontSize: 12,
                                color: Colors.black87,
                                fontWeight: FontWeight.w600,
                                height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Sadece 2 Ek Paket Kartı
                  ...List.generate(kMarketPromoPackages.length, (i) {
                    final pkg = kMarketPromoPackages[i];
                    final isSelected = _selectedIdx == i;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedIdx = i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? _brandPurple.withValues(alpha: 0.06)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isSelected
                                ? _brandPurple
                                : Colors.grey.shade300,
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: i == 1
                                        ? const Color(0xFFFFD300)
                                        : _brandPurple,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    pkg.badge,
                                    style: TextStyle(
                                      color:
                                          i == 1 ? _brandPurple : Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${pkg.monthlyPrice.toInt()} ₺',
                                  style: GoogleFonts.inter(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    color: _brandPurple,
                                  ),
                                ),
                                const Text(
                                  ' / Ay',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              pkg.title,
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w900,
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              pkg.subtitle,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54),
                            ),
                            const SizedBox(height: 10),
                            ...pkg.features.map(
                              (f) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.check_rounded,
                                        size: 16, color: Color(0xFF10B981)),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        f,
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: OutlinedButton.icon(
                          onPressed: _openWhatsApp,
                          icon: const Icon(CupertinoIcons.chat_bubble_2_fill,
                              size: 17, color: Color(0xFF16A34A)),
                          label: const Text('WhatsApp',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF16A34A))),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            side: const BorderSide(color: Color(0xFF16A34A)),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 4,
                        child: ElevatedButton.icon(
                          onPressed: _submitting ? null : _submitPackageRequest,
                          icon: _submitting
                              ? const CupertinoActivityIndicator(
                                  color: Colors.white)
                              : const Icon(Icons.rocket_launch_rounded,
                                  size: 18),
                          label: Text(
                            _submitting
                                ? 'Gönderiliyor...'
                                : 'Paketi Talep Et (${selected.monthlyPrice.toInt()} ₺/Ay)',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandPurple,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}
