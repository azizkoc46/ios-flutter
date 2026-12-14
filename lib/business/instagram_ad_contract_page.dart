import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../admin/admin_notification_service.dart';
import '../market_sistemi/widgets/market_promo_packages_sheet.dart';
import 'merchant_ad_service.dart';

/// Seçilebilir ücretli reklam paketi özeti (Esnaf Reklam Paketleri Firestore verisiyle canlı senkronize).
class _SelectablePaidPackage {
  final String id;
  final String category; // 'Dönemsel Esnaf Paketi' | 'Market Fırsat & Öne Çıkan' | 'Restoran & Kafe Paketi' | 'Tekil / Modüler Hizmet'
  final String name;
  final String badge;
  final bool isPopular;
  final String periodLabel;
  final double netPrice;
  final int vatRate;
  final String description;
  final String recommendedFor;
  final int? dailyStories;
  final int? weeklyPosts;
  final int? pushNotifications;
  final List<String> deliverables;
  final int? marketExtraQuota;

  const _SelectablePaidPackage({
    required this.id,
    required this.category,
    required this.name,
    required this.badge,
    this.isPopular = false,
    required this.periodLabel,
    required this.netPrice,
    required this.vatRate,
    required this.description,
    this.recommendedFor = '',
    this.dailyStories,
    this.weeklyPosts,
    this.pushNotifications,
    required this.deliverables,
    this.marketExtraQuota,
  });

  double get vatAmount => vatRate > 0 ? netPrice * vatRate / 100.0 : 0.0;
  double get totalWithVat => netPrice + vatAmount;
}

/// Pazarcık Portal — Instagram Reklam & İş Birliği Resmi Sözleşme Sayfası
///
/// - Sekme 1: Ücretsiz 30 Günlük İş Birliği (01.01.2027'ye kadar geçerli, #işbirliği/#reklam zorunlu, 400 TL/gönderi-hikaye cayma bedeli)
/// - Sekme 2: Ücretli Reklam Paketleri (sistemdeki tüm hazır paketler + 1+3=250₺ / 1+5=500₺ market vitrin paketleri)
/// - Her iki sekmede de Instagram kullanıcı adı, işletme bilgisi ve sonuna kadar okunmadan onaylanamayan resmi Türk Hukuku sözleşme pop-up'ı yer alır.
class InstagramAdContractPage extends StatefulWidget {
  final int initialTab; // 0: Ücretsiz 30 Gün, 1: Ücretli Paketler

  const InstagramAdContractPage({super.key, this.initialTab = 0});

  @override
  State<InstagramAdContractPage> createState() =>
      _InstagramAdContractPageState();
}

class _InstagramAdContractPageState extends State<InstagramAdContractPage>
    with SingleTickerProviderStateMixin {
  static const Color _igPink = Color(0xFFE1306C);
  static const Color _igPurple = Color(0xFF5851DB);
  static const Color _igOrange = Color(0xFFF77737);

  late final TabController _tabController;

  // Ortak Form Kontrolcüleri
  final _businessNameCtrl = TextEditingController();
  final _contactNameCtrl = TextEditingController();
  final _instagramCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _sectorCtrl = TextEditingController();
  final _taxNoCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  AdPeriod _selectedPeriod = AdPeriod.oneMonth;
  String? _selectedPaidPackageId;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    MerchantAdService.instance.initializeDefaultConfigInFirestore();
    _prefillUser();
  }

  Future<void> _prefillUser() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _contactNameCtrl.text = user.displayName ?? '';
    _phoneCtrl.text = user.phoneNumber ?? '';
    try {
      final doc = await FirebaseFirestore.instance
          .collection('customers')
          .doc(user.uid)
          .get();
      if (!mounted || !doc.exists || doc.data() == null) return;
      final d = doc.data()!;
      setState(() {
        if (_contactNameCtrl.text.trim().isEmpty) {
          _contactNameCtrl.text =
              (d['fullname'] ?? d['fullName'] ?? d['name'] ?? '').toString();
        }
        if (_phoneCtrl.text.trim().isEmpty) {
          _phoneCtrl.text = (d['phone'] ?? d['phoneNumber'] ?? '').toString();
        }
        final bName = (d['restaurantName'] ??
                d['storeName'] ??
                d['businessName'] ??
                '')
            .toString()
            .trim();
        if (bName.isNotEmpty && _businessNameCtrl.text.trim().isEmpty) {
          _businessNameCtrl.text = bName;
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _tabController.dispose();
    _businessNameCtrl.dispose();
    _contactNameCtrl.dispose();
    _instagramCtrl.dispose();
    _phoneCtrl.dispose();
    _sectorCtrl.dispose();
    _taxNoCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _normalizeInstagram(String raw) {
    var clean = raw.trim();
    clean = clean.replaceAll(
        RegExp(r'^https?://(www\.)?instagram\.com/', caseSensitive: false), '');
    clean = clean.split('?').first.replaceAll('/', '').trim();
    if (clean.isEmpty) return '';
    return clean.startsWith('@') ? clean : '@$clean';
  }

  List<_SelectablePaidPackage> _buildPaidPackages(AdConfigModel config) {
    final discount = config.getDiscount(_selectedPeriod);
    final list = <_SelectablePaidPackage>[];

    // 1) Dönemsel Esnaf Paketleri (Esnaf Reklam Paketleri Firestore verisiyle canlı senkronize)
    for (final p in config.packages) {
      final total = p.getTotalPrice(_selectedPeriod, discount);
      list.add(_SelectablePaidPackage(
        id: 'pkg_${p.id}_${_selectedPeriod.months}m',
        category: 'Dönemsel Esnaf Paketi',
        name: p.name,
        badge: p.badge,
        isPopular: p.isPopular,
        periodLabel: _selectedPeriod.label,
        netPrice: total,
        vatRate: config.vatRate,
        description: p.subtitle,
        recommendedFor: p.recommendedFor,
        dailyStories: p.dailyStories,
        weeklyPosts: p.weeklyPosts,
        pushNotifications: p.pushNotifications,
        deliverables: p.perks,
      ));
    }

    // 2) Online Market Fırsat & Öne Çıkan Paketleri (YALNIZCA 1+3=250₺ ve 1+5=500₺)
    for (final mp in kMarketPromoPackages) {
      list.add(_SelectablePaidPackage(
        id: mp.id,
        category: 'Market Fırsat & Öne Çıkan',
        name: mp.title,
        badge: mp.badge,
        periodLabel: '1 Aylık (${mp.totalMonthlyQuota} Ürün Hakkı)',
        netPrice: mp.monthlyPrice,
        vatRate: 0,
        description: mp.subtitle,
        deliverables: mp.features,
        marketExtraQuota: mp.extraQuota,
      ));
    }

    // 3) Restoran & Kafe Yıllık Paketi
    final rest = config.restaurantPackage;
    if (rest != null) {
      list.add(_SelectablePaidPackage(
        id: 'rest_${rest.id}',
        category: 'Restoran & Kafe Paketi',
        name: rest.name,
        badge: rest.badge,
        periodLabel: '1 Yıllık',
        netPrice: rest.yearlyPrice,
        vatRate: config.vatRate,
        description: rest.subtitle,
        deliverables: rest.perks,
      ));
    }

    // 4) Tekil / Modüler Hizmetler
    for (final s in config.singleServices) {
      list.add(_SelectablePaidPackage(
        id: 'single_${s.id}',
        category: 'Tekil / Modüler Hizmet',
        name: s.title,
        badge: s.badge.isNotEmpty ? s.badge : s.unit,
        periodLabel: s.unit,
        netPrice: s.price,
        vatRate: config.vatRate,
        description: s.description,
        deliverables: [
          s.description,
          if (s.highlight.isNotEmpty) s.highlight,
        ],
      ));
    }

    return list;
  }

  bool _validateCommonFields() {
    final ig = _normalizeInstagram(_instagramCtrl.text);
    if (_businessNameCtrl.text.trim().length < 2) {
      _snack('Lütfen işletme / esnaf adını girin.', isError: true);
      return false;
    }
    if (_contactNameCtrl.text.trim().length < 2) {
      _snack('Lütfen yetkili ad soyad bilgisini girin.', isError: true);
      return false;
    }
    if (ig.length < 3 || ig.contains(' ')) {
      _snack(
          'Lütfen geçerli bir Instagram kullanıcı adı girin (Örn: @isletmeadiniz).',
          isError: true);
      return false;
    }
    if (_phoneCtrl.text.replaceAll(RegExp(r'[^0-9]'), '').length < 10) {
      _snack('Lütfen geçerli bir telefon numarası girin.', isError: true);
      return false;
    }
    return true;
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red : const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openAndSignContract({
    required bool isFreeTier,
    _SelectablePaidPackage? paidPackage,
    required AdConfigModel config,
  }) async {
    if (_submitting) return;
    if (!_validateCommonFields()) return;
    final promo = config.resolvedFreeInstagramPromo;
    if (isFreeTier && !promo.isCurrentlyActive) {
      _snack(
        'Ücretsiz Instagram kampanya süresi sona erdi veya şu an kapalı. Ücretli paketleri seçebilirsiniz.',
        isError: true,
      );
      return;
    }
    if (!isFreeTier && paidPackage == null) {
      _snack('Lütfen önce bir ücretli reklam paketi seçin.', isError: true);
      return;
    }

    final igHandle = _normalizeInstagram(_instagramCtrl.text);
    final now = DateTime.now();
    final freeEndDate = promo.endDate;
    final durationDays = promo.contractDurationDays;
    final penaltyTry = promo.penaltyPerContentTry;
    final periodLater = now.add(Duration(days: durationDays));
    final effectiveEndDate = isFreeTier && periodLater.isAfter(freeEndDate)
        ? freeEndDate
        : periodLater;

    final contractRefCode =
        '${isFreeTier ? 'IG-UCRSZ' : 'IG-PAKET'}-${now.year}-${Random().nextInt(9000) + 1000}';

    final signedResult = await showDialog<_InstagramContractSignResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InstagramLegalContractDialog(
        contractRefCode: contractRefCode,
        isFreeTier: isFreeTier,
        businessName: _businessNameCtrl.text.trim(),
        contactName: _contactNameCtrl.text.trim(),
        instagramUsername: igHandle,
        phone: _phoneCtrl.text.trim(),
        sector: _sectorCtrl.text.trim(),
        portalInstagram: '@${config.instagramUsername.replaceAll('@', '')}',
        paidPackage: paidPackage,
        signedDate: now,
        validUntilDate: effectiveEndDate,
        freeCampaignEndDateStr: promo.formattedEndDate,
        contractDurationDays: durationDays,
        penaltyPerContentTry: penaltyTry,
      ),
    );

    if (signedResult == null || !mounted) return;

    setState(() => _submitting = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      final contractData = <String, dynamic>{
        'contractCode': contractRefCode,
        'contractType': isFreeTier ? 'free_30_day' : 'paid_package',
        'contractVersion': 'IG-TR-6502-TBK179-v2026.2',
        'userId': user?.uid ?? '',
        'userEmail': user?.email ?? '',
        'businessName': _businessNameCtrl.text.trim(),
        'contactName': _contactNameCtrl.text.trim(),
        'instagramUsername': igHandle,
        'phone': _phoneCtrl.text.trim(),
        'sector': _sectorCtrl.text.trim(),
        'taxNo': _taxNoCtrl.text.trim(),
        'note': _noteCtrl.text.trim(),
        'packageId': isFreeTier ? 'free_${durationDays}d' : paidPackage!.id,
        'packageCategory':
            isFreeTier ? 'Ücretsiz İş Birliği' : paidPackage!.category,
        'packageName': isFreeTier
            ? 'Ücretsiz $durationDays Günlük Instagram İş Birliği (${promo.formattedEndDate}\'e Kadar)'
            : paidPackage!.name,
        'periodLabel': isFreeTier
            ? '$durationDays Gün (${promo.formattedEndDate} sınırı)'
            : paidPackage!.periodLabel,
        'netPrice': isFreeTier ? 0.0 : paidPackage!.netPrice,
        'vatRate': isFreeTier ? 0 : paidPackage!.vatRate,
        'totalWithVat': isFreeTier ? 0.0 : paidPackage!.totalWithVat,
        'penaltyPerContentTry': penaltyTry,
        'contractDurationDays': durationDays,
        'mandatoryHashtags': ['#işbirliği', '#reklam'],
        'portalInstagram': '@${config.instagramUsername.replaceAll('@', '')}',
        'freeCampaignEndDate': promo.formattedEndDate,
        'validUntil': Timestamp.fromDate(effectiveEndDate),
        'contractAccepted': true,
        'scrolledToBottom': signedResult.scrolledToBottom,
        'readDurationSeconds': signedResult.readDurationSeconds,
        'status': 'active', // active | pending | completed | cancelled_penalty
        'acceptedAtClientIso': signedResult.acceptedAt.toIso8601String(),
        'createdAt': FieldValue.serverTimestamp(),
      };

      // 1) Değiştirilemez Instagram Sözleşme Arşivine Kaydet
      await FirebaseFirestore.instance
          .collection('instagram_ad_contracts')
          .doc(contractRefCode)
          .set(contractData);

      // 2) Reklam Talepleri Listesine de Yansıt (Yönetici tek merkezden takip etsin)
      await FirebaseFirestore.instance.collection('ad_package_requests').add({
        'userId': user?.uid ?? '',
        'userEmail': user?.email ?? '',
        'businessName': _businessNameCtrl.text.trim(),
        'contactName': _contactNameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'instagramUsername': igHandle,
        'taxNo': _taxNoCtrl.text.trim(),
        'requestType': isFreeTier
            ? 'instagram_free_contract'
            : (paidPackage?.marketExtraQuota != null
                ? 'market_promo'
                : 'instagram_paid_contract'),
        if (paidPackage?.marketExtraQuota != null) ...{
          'marketId': user?.uid ?? '',
          'extraQuota': paidPackage!.marketExtraQuota,
        },
        'contractCode': contractRefCode,
        'itemName': contractData['packageName'],
        'periodLabel': contractData['periodLabel'],
        'netPrice': contractData['netPrice'],
        'vatRate': contractData['vatRate'],
        'vatAmount': isFreeTier ? 0.0 : paidPackage!.vatAmount,
        'totalPrice': contractData['netPrice'],
        'totalWithVat': contractData['totalWithVat'],
        'note':
            'Instagram: $igHandle • Sözleşme No: $contractRefCode • Okuma: ${signedResult.readDurationSeconds}sn${_noteCtrl.text.trim().isNotEmpty ? ' • Not: ${_noteCtrl.text.trim()}' : ''}',
        'contractApproved': true,
        'contractVersion': 'IG-TR-6502-TBK179-v2026.1',
        'status': isFreeTier ? 'approved' : 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      // 3) Yöneticiye Anlık Bildirim Gönder
      try {
        await AdminNotificationService.instance.notifyAdmin(
          title: isFreeTier
              ? '📸 Yeni Ücretsiz Instagram Sözleşmesi Onaylandı'
              : '💎 Yeni Ücretli Instagram Paket Sözleşmesi',
          body:
              '${_businessNameCtrl.text.trim()} ($igHandle) • ${contractData['packageName']} • Ref: $contractRefCode',
          type: 'ad_package_request',
          docId: contractRefCode,
          extra: {
            'instagram': igHandle,
            'phone': _phoneCtrl.text.trim(),
            'contractCode': contractRefCode,
          },
        );
      } catch (_) {}

      if (!mounted) return;
      _showSignedSuccessDialog(
        contractCode: contractRefCode,
        isFreeTier: isFreeTier,
        instagramUsername: igHandle,
        businessName: _businessNameCtrl.text.trim(),
        packageName: contractData['packageName'].toString(),
        totalText: isFreeTier
            ? 'Ücretsiz (${promo.formattedEndDate} tarihine kadar / $durationDays Gün)'
            : '₺${paidPackage!.totalWithVat.toStringAsFixed(2)} (${paidPackage.vatRate > 0 ? 'KDV Dahil' : 'Net'})',
        whatsappPhone: config.whatsappPhone,
        durationDays: durationDays,
        penaltyTry: penaltyTry.toInt(),
      );
    } catch (e) {
      _snack('Sözleşme kaydedilemedi: $e', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showSignedSuccessDialog({
    required String contractCode,
    required bool isFreeTier,
    required String instagramUsername,
    required String businessName,
    required String packageName,
    required String totalText,
    required String whatsappPhone,
    int durationDays = 30,
    int penaltyTry = 400,
  }) {
    final summaryText = 'Merhaba Pazarcık Portal,\n'
        'Instagram Reklam ve İş Birliği Sözleşmesini okudum ve dijital olarak onayladım.\n\n'
        '• Sözleşme No: $contractCode\n'
        '• İşletme: $businessName\n'
        '• Instagram: $instagramUsername\n'
        '• Paket/Tür: $packageName\n'
        '• Tutar/Dönem: $totalText\n'
        '• #işbirliği ve #reklam zorunluluğunu, $durationDays günlük süreyi ve gönderi/hikaye başına $penaltyTry TL cayma bedelini onaylıyorum.';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.verified_rounded,
                  color: Color(0xFF059669), size: 42),
            ),
            const SizedBox(height: 10),
            Text(
              'Sözleşme Dijital Olarak Onaylandı!',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900, fontSize: 16.5),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sözleşme Kodu: $contractCode',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          color: _igPurple)),
                  const SizedBox(height: 4),
                  Text('İşletme: $businessName',
                      style: const TextStyle(fontSize: 12.5)),
                  Text('Instagram: $instagramUsername',
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.w700)),
                  Text('Kapsam: $packageName',
                      style: const TextStyle(fontSize: 12)),
                  Text('Bedel/Süre: $totalText',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF059669))),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Sözleşme kaydınız zaman damgasıyla arşivlendi ve Pazarcık Portal yönetimine iletildi. Dilerseniz onay özetini kopyalayabilir veya WhatsApp üzerinden hemen paylaşabilirsiniz.',
              style: TextStyle(fontSize: 12, color: Colors.black54, height: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: summaryText));
              _snack('📋 Onay metni kopyalandı!');
            },
            icon: const Icon(CupertinoIcons.doc_on_doc, size: 16),
            label: const Text('Metni Kopyala'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              MerchantAdService.instance.openWhatsApp(
                context: context,
                whatsappNumber: whatsappPhone,
                message: summaryText,
              );
            },
            icon: const Icon(CupertinoIcons.chat_bubble_2_fill, size: 16),
            label: const Text('WhatsApp\'tan Gönder',
                style: TextStyle(fontWeight: FontWeight.w800)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0B0F19) : const Color(0xFFF5F6FA);

    return StreamBuilder<AdConfigModel>(
      stream: MerchantAdService.instance.streamConfig(),
      builder: (context, snap) {
        final config = snap.data ??
            const AdConfigModel(
              whatsappPhone: '0546 466 4646',
              supportPhone: '0546 466 4646',
              instagramUsername: 'pazarcikportal',
              vatRate: 18,
              periodDiscounts: {1: 0, 3: 15, 6: 25, 12: 35},
              packages: MerchantAdService.defaultPackages,
              restaurantPackage: MerchantAdService.defaultRestaurantPackage,
              singleServices: MerchantAdService.defaultSingleServices,
              policyTitle: 'Adil ve Şeffaf Reklam Politikası',
              policyText: '',
            );

        final freePromo = config.resolvedFreeInstagramPromo;
        final freeActive = freePromo.isCurrentlyActive;
        final paidPackages = _buildPaidPackages(config);
        if (_selectedPaidPackageId == null && paidPackages.isNotEmpty) {
          _selectedPaidPackageId = paidPackages.first.id;
        }
        final selectedPaid = paidPackages.firstWhere(
          (p) => p.id == _selectedPaidPackageId,
          orElse: () => paidPackages.first,
        );

        return Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: isDark ? const Color(0xFF131B2E) : Colors.white,
            foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
            elevation: 0.5,
            title: Text(
              'Instagram Reklam Sözleşmesi',
              style:
                  GoogleFonts.inter(fontWeight: FontWeight.w900, fontSize: 16.5),
            ),
            actions: [
              IconButton(
                tooltip: 'Sözleşme Linkini Kopyala',
                icon: const Icon(CupertinoIcons.share, color: _igPink),
                onPressed: () {
                  const url =
                      'https://pazarcik-portal-7faf2.web.app/instagram-sozlesme';
                  Clipboard.setData(const ClipboardData(text: url));
                  _snack('🔗 Instagram Sözleşme bağlantısı kopyalandı:\n$url');
                },
              ),
            ],
            bottom: freeActive
                ? TabBar(
                    controller: _tabController,
                    indicatorColor: _igPink,
                    indicatorWeight: 3,
                    labelColor: _igPink,
                    unselectedLabelColor:
                        isDark ? Colors.white60 : Colors.black54,
                    labelStyle: GoogleFonts.inter(
                        fontWeight: FontWeight.w900, fontSize: 13),
                    tabs: [
                      Tab(
                        icon: const Icon(Icons.card_giftcard_rounded, size: 19),
                        text:
                            'Ücretsiz (${freePromo.contractDurationDays} Gün)',
                      ),
                      const Tab(
                        icon: Icon(Icons.workspace_premium_rounded, size: 19),
                        text: 'Ücretli Paket Sözleşmesi',
                      ),
                    ],
                  )
                : null,
          ),
          body: freeActive
              ? TabBarView(
                  controller: _tabController,
                  children: [
                    _buildFreeTab(context, config, isDark),
                    _buildPaidTab(
                        context, config, paidPackages, selectedPaid, isDark),
                  ],
                )
              // Yönetici ücretsiz kampanyayı kapattıysa veya süresi dolduysa ücretsiz sekme tamamen kaybolur!
              : _buildPaidTab(
                  context, config, paidPackages, selectedPaid, isDark),
        );
      },
    );
  }

  Widget _buildFreeTab(
      BuildContext context, AdConfigModel config, bool isDark) {
    final portalIg = '@${config.instagramUsername.replaceAll('@', '')}';
    final promo = config.resolvedFreeInstagramPromo;
    final endStr = promo.formattedEndDate;
    final days = promo.contractDurationDays;
    final penalty = promo.penaltyPerContentTry.toInt();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Hero Banner
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_igPurple, _igPink, _igOrange],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '$endStr TARİHİNE KADAR ÜCRETSİZ • $days GÜNLÜK İŞ BİRLİĞİ',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Instagram Ücretsiz Esnaf Tanıtım & İş Birliği Sözleşmesi',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'İşletmenizi $portalIg hesabında ücretsiz tanıtalım! Aşağıdaki 5 temel kuralı inceleyin, bilgilerinizi girip resmi sözleşmeyi dijital olarak onaylayın.',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 5 Temel Şart Özeti Kartı (Yönetici ayarlarıyla canlı güncellenir)
            _card(
              isDark: isDark,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '📋 Ücretsiz İş Birliği Temel Şartları',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w900,
                      fontSize: 14.5,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _termBullet(
                    '📅',
                    'Ücretsiz Dönem ve Süre ($endStr)',
                    'Paylaşımlarımız $endStr tarihine kadar ücretsizdir. Bugün yapılan anlaşmalar da $endStr tarihine kadar geçerlidir ve kalan süre bazında işlem görür.',
                    isDark,
                  ),
                  _termBullet(
                    '💼',
                    'Sonraki Dönem Politikası',
                    '$endStr sonrasında uygulanacak fiyat politikası henüz oluşturulmamıştır; dönem sonunda ayrıca duyurulacaktır.',
                    isDark,
                  ),
                  _termBullet(
                    '🤝',
                    '$days Günlük Onay ve Etiketleme Zorunluluğu',
                    'Taraflar arasında $days günlük onay/işleyiş anlaşması sağlanır. Bu $days gün içinde yapılan paylaşımlarda $portalIg hesabını iş birliği (Collab) veya etiket olarak eklemeniz ve yayında tutmanız gerekir.',
                    isDark,
                  ),
                  _termBullet(
                    '⚖️',
                    'Ticaret Bakanlığı Yasal Zorunluluğu (#işbirliği ve #reklam)',
                    'T.C. Ticaret Bakanlığı Reklam Kurulu düzenlemeleri ve Sosyal Medya Etkileyicileri Kılavuzu gereği tüm paylaşımlara görünür şekilde #işbirliği ve #reklam etiketlerinin eklenmesi zorunludur.',
                    isDark,
                  ),
                  _termBullet(
                    '🚨',
                    'İptal ve Cayma Bedeli ($penalty TL / İçerik)',
                    '$days günlük süre dolmadan tek taraflı iptal edilen, kaldırılan, arşivlenen veya etiketi silinen her bir gönderi veya hikaye başına $penalty TL cayma bedeli / cezai şart uygulanır (6098 sy. TBK m. 179).',
                    isDark,
                    highlightRed: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // İşletme & Instagram Bilgileri Formu
            _buildCommonFormCard(isDark: isDark, includeTaxField: false),
            const SizedBox(height: 14),

            // Onay Butonu
            SizedBox(
              height: 54,
              child: ElevatedButton.icon(
                onPressed: _submitting
                    ? null
                    : () => _openAndSignContract(
                          isFreeTier: true,
                          config: config,
                        ),
                icon: _submitting
                    ? const CupertinoActivityIndicator(color: Colors.white)
                    : const Icon(Icons.gavel_rounded),
                label: Text(
                  _submitting
                      ? 'Kaydediliyor...'
                      : 'Ücretsiz $days Günlük Sözleşmeyi Oku ve İmzala',
                  style: GoogleFonts.inter(
                      fontWeight: FontWeight.w900, fontSize: 13.5),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _igPink,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
            const SizedBox(height: 22),

            // Kullanıcının Kendi İmzaladığı Sözleşmeler
            _buildMySignedContractsSection(isDark),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildPaidTab(
    BuildContext context,
    AdConfigModel config,
    List<_SelectablePaidPackage> paidPackages,
    _SelectablePaidPackage selectedPaid,
    bool isDark,
  ) {
    final grouped = <String, List<_SelectablePaidPackage>>{};
    for (final p in paidPackages) {
      grouped.putIfAbsent(p.category, () => []).add(p);
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Ücretli Paket Başlık Bannerı
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E1B4B), Color(0xFF4F46E5)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '💎 Ücretli Reklam & Vitrin Paketleri Sözleşmesi',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16.5,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'Sistemde hazır bulunan tüm reklam, hikaye/gönderi ve Market Vitrin (1+3 / 1+5) paketlerinden dilediğinizi seçin, Instagram hesabınızı girin ve resmi sözleşmeyi anında onaylayın.',
                    style: TextStyle(
                        color: Colors.white70, fontSize: 12.2, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Dönem Seçici (Dönemsel Esnaf Paketleri için)
            _card(
              isDark: isDark,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '1. Adım — Süre Seçimi (Dönemsel Paketler)',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AdPeriod.values.map((period) {
                      final active = _selectedPeriod == period;
                      final disc = config.getDiscount(period);
                      return ChoiceChip(
                        selected: active,
                        selectedColor: _igPurple,
                        label: Text(
                          disc > 0
                              ? '${period.label} (%$disc İndirim)'
                              : period.label,
                          style: TextStyle(
                            color: active
                                ? Colors.white
                                : (isDark ? Colors.white70 : Colors.black87),
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                        onSelected: (_) {
                          setState(() {
                            _selectedPeriod = period;
                            final updated = _buildPaidPackages(config);
                            if (!updated
                                .any((e) => e.id == _selectedPaidPackageId)) {
                              _selectedPaidPackageId = updated.first.id;
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Adım: Paket Seçimi
            Text(
              '2. Adım — Reklam / Vitrin Paketi Seçin',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w900,
                fontSize: 14,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 10),

            ...grouped.entries.map((entry) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 6, top: 4),
                    child: Text(
                      entry.key.toUpperCase(),
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                        color: _igPurple,
                      ),
                    ),
                  ),
                  ...entry.value.map((pkg) {
                    final isSelected = pkg.id == selectedPaid.id;
                    final visibleDeliverables = isSelected
                        ? pkg.deliverables
                        : pkg.deliverables.take(3).toList();
                    final remainingCount =
                        pkg.deliverables.length - visibleDeliverables.length;

                    return GestureDetector(
                      onTap: () =>
                          setState(() => _selectedPaidPackageId = pkg.id),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? _igPurple.withValues(alpha: isDark ? 0.22 : 0.06)
                              : (isDark
                                  ? const Color(0xFF131B2E)
                                  : Colors.white),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isSelected
                                ? _igPurple
                                : (isDark
                                    ? Colors.white12
                                    : Colors.grey.shade200),
                            width: isSelected ? 2 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black
                                  .withValues(alpha: isSelected ? 0.06 : 0.025),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Üst Satır: Seçim İkonu + Rozet + İsim + Fiyat
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    isSelected
                                        ? CupertinoIcons.checkmark_circle_fill
                                        : CupertinoIcons.circle,
                                    color: isSelected ? _igPurple : Colors.grey,
                                    size: 23,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (pkg.badge.isNotEmpty)
                                        Container(
                                          margin:
                                              const EdgeInsets.only(bottom: 5),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: pkg.isPopular
                                                ? const Color(0xFFFF6B00)
                                                    .withValues(alpha: 0.14)
                                                : _igPurple.withValues(
                                                    alpha: 0.12),
                                            borderRadius:
                                                BorderRadius.circular(7),
                                          ),
                                          child: Text(
                                            pkg.badge,
                                            style: GoogleFonts.inter(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w900,
                                              color: pkg.isPopular
                                                  ? const Color(0xFFEA580C)
                                                  : _igPurple,
                                            ),
                                          ),
                                        ),
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              pkg.name,
                                              style: GoogleFonts.inter(
                                                fontWeight: FontWeight.w900,
                                                fontSize: 14.5,
                                                color: isDark
                                                    ? Colors.white
                                                    : const Color(0xFF0F172A),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              Text(
                                                '₺${pkg.netPrice.toStringAsFixed(0)}',
                                                style: GoogleFonts.inter(
                                                  fontWeight: FontWeight.w900,
                                                  fontSize: 18,
                                                  color: _igPurple,
                                                ),
                                              ),
                                              Text(
                                                pkg.periodLabel,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: isDark
                                                      ? Colors.white60
                                                      : Colors.black54,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        pkg.vatRate > 0
                                            ? 'Net ₺${pkg.netPrice.toStringAsFixed(0)} + %${pkg.vatRate} KDV = Toplam ₺${pkg.totalWithVat.toStringAsFixed(0)}'
                                            : 'Toplam Net Fiyat: ₺${pkg.totalWithVat.toStringAsFixed(0)}',
                                        style: TextStyle(
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? Colors.white60
                                              : const Color(0xFF059669),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            if (pkg.description.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                pkg.description,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: isDark
                                      ? Colors.white70
                                      : const Color(0xFF475569),
                                ),
                              ),
                            ],

                            // Hikaye / Gönderi / Bildirim Hızlı Özet Rozetleri (Dönemsel Esnaf Paketleri)
                            if (pkg.dailyStories != null &&
                                pkg.weeklyPosts != null) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _metricPill(
                                    '📸 Günde ${pkg.dailyStories} Hikaye',
                                    isDark,
                                  ),
                                  _metricPill(
                                    '🖼️ Haftada ${pkg.weeklyPosts} Gönderi',
                                    isDark,
                                  ),
                                  if ((pkg.pushNotifications ?? 0) > 0)
                                    _metricPill(
                                      '🔔 ${pkg.pushNotifications} Toplu Bildirim',
                                      isDark,
                                    ),
                                ],
                              ),
                            ],

                            // Canlı Paket Detay Maddeleri (Esnaf Reklam Paketleri'nden doğrudan çekilir)
                            if (visibleDeliverables.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Divider(
                                height: 1,
                                color: isDark
                                    ? Colors.white12
                                    : Colors.black.withValues(alpha: 0.06),
                              ),
                              const SizedBox(height: 9),
                              Text(
                                'Paket İçeriği ve Haklar (${pkg.deliverables.length} Madde):',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              const SizedBox(height: 6),
                              ...visibleDeliverables.map(
                                (item) => Padding(
                                  padding: const EdgeInsets.only(bottom: 5),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Padding(
                                        padding: EdgeInsets.only(top: 1),
                                        child: Icon(
                                          CupertinoIcons.check_mark_circled_solid,
                                          size: 15,
                                          color: Color(0xFF10B981),
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          item,
                                          style: TextStyle(
                                            fontSize: 11.8,
                                            height: 1.38,
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? Colors.white70
                                                : const Color(0xFF334155),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (remainingCount > 0)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    '+$remainingCount madde daha • Tüm detayları görmek ve seçmek için dokunun ↓',
                                    style: const TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w800,
                                      color: _igPurple,
                                    ),
                                  ),
                                ),
                            ],

                            if (isSelected &&
                                pkg.recommendedFor.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 7),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.06)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '🎯 Kimler İçin İdeal: ${pkg.recommendedFor}',
                                  style: TextStyle(
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? Colors.white70
                                        : Colors.black54,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 6),
                ],
              );
            }),

            // 3. Adım: İşletme & Instagram Bilgileri
            _buildCommonFormCard(isDark: isDark, includeTaxField: true),
            const SizedBox(height: 14),

            // Seçili Paket Özeti & Sözleşmeyi Oku Butonu
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _igPurple.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Seçili Paket: ${selectedPaid.name} (${selectedPaid.periodLabel})',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: isDark ? Colors.white : const Color(0xFF1E1B4B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    selectedPaid.vatRate > 0
                        ? 'Net: ₺${selectedPaid.netPrice.toStringAsFixed(2)} + %${selectedPaid.vatRate} KDV = Toplam ₺${selectedPaid.totalWithVat.toStringAsFixed(2)}'
                        : 'Toplam Bedel: ₺${selectedPaid.totalWithVat.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: _igPurple,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            SizedBox(
              height: 54,
              child: ElevatedButton.icon(
                onPressed: _submitting
                    ? null
                    : () => _openAndSignContract(
                          isFreeTier: false,
                          paidPackage: selectedPaid,
                          config: config,
                        ),
                icon: _submitting
                    ? const CupertinoActivityIndicator(color: Colors.white)
                    : const Icon(Icons.verified_user_rounded),
                label: Text(
                  _submitting
                      ? 'Kaydediliyor...'
                      : 'Seçili Paket Sözleşmesini Oku ve İmzala',
                  style: GoogleFonts.inter(
                      fontWeight: FontWeight.w900, fontSize: 13.5),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _igPurple,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
            const SizedBox(height: 22),

            _buildMySignedContractsSection(isDark),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildCommonFormCard({
    required bool isDark,
    required bool includeTaxField,
  }) {
    return _card(
      isDark: isDark,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'İşletme & Instagram Hesap Bilgileri',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w900,
              fontSize: 14.5,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          _field(_businessNameCtrl, 'İşletme / Esnaf Adı *',
              CupertinoIcons.building_2_fill, isDark),
          const SizedBox(height: 10),
          _field(_contactNameCtrl, 'Yetkili Adı Soyadı *',
              CupertinoIcons.person_fill, isDark),
          const SizedBox(height: 10),
          _field(
            _instagramCtrl,
            'Instagram Kullanıcı Adı * (Örn: @isletmeniz)',
            CupertinoIcons.at,
            isDark,
          ),
          const SizedBox(height: 10),
          _field(
            _phoneCtrl,
            'Telefon Numarası * (05XX XXX XX XX)',
            CupertinoIcons.phone_fill,
            isDark,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 10),
          _field(_sectorCtrl, 'Sektör / İşletme Türü (Örn: Butik, Restoran)',
              CupertinoIcons.tag_fill, isDark),
          if (includeTaxField) ...[
            const SizedBox(height: 10),
            _field(_taxNoCtrl, 'Vergi No / TCKN (Resmi Fatura İçin - Opsiyonel)',
                CupertinoIcons.doc_plaintext, isDark),
          ],
          const SizedBox(height: 10),
          _field(_noteCtrl, 'Paylaşım / Kampanya Notu (Opsiyonel)',
              CupertinoIcons.text_bubble, isDark,
              maxLines: 2),
        ],
      ),
    );
  }

  Widget _buildMySignedContractsSection(bool isDark) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return const SizedBox.shrink();

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('instagram_ad_contracts')
          .where('userId', isEqualTo: uid)
          .limit(20)
          .snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? [];
        if (docs.isEmpty) return const SizedBox.shrink();

        return _card(
          isDark: isDark,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '📄 İmzaladığım Instagram Sözleşmeleri (${docs.length})',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 10),
              ...docs.map((d) {
                final m = d.data() as Map<String, dynamic>;
                final isFree = m['contractType'] == 'free_30_day';
                final ig = (m['instagramUsername'] ?? '').toString();
                final pkgName = (m['packageName'] ?? '').toString();
                final code = (m['contractCode'] ?? d.id).toString();
                DateTime? validUntil;
                if (m['validUntil'] is Timestamp) {
                  validUntil = (m['validUntil'] as Timestamp).toDate();
                }
                final daysLeft = validUntil != null
                    ? validUntil.difference(DateTime.now()).inDays
                    : null;

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: isDark ? Colors.white12 : Colors.grey.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: (isFree ? _igPink : _igPurple)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isFree ? 'ÜCRETSİZ 30 GÜN' : 'ÜCRETLİ PAKET',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: isFree ? _igPink : _igPurple,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            code,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white60 : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '$ig • ${m['businessName'] ?? ''}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      Text(
                        pkgName,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                      if (daysLeft != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            daysLeft >= 0
                                ? '⏳ 30 günlük süre kalan: $daysLeft gün • Cayma bedeli: 400 TL/içerik'
                                : '✅ 30 günlük süre tamamlandı',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: daysLeft >= 0
                                  ? const Color(0xFF059669)
                                  : Colors.grey,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Widget _card({required bool isDark, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131B2E) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: isDark ? Colors.white12 : Colors.grey.shade200),
      ),
      child: child,
    );
  }

  Widget _metricPill(String label, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: isDark ? Colors.white : const Color(0xFF1E293B),
        ),
      ),
    );
  }

  Widget _termBullet(
    String emoji,
    String title,
    String body,
    bool isDark, {
    bool highlightRed = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: highlightRed
            ? const Color(0xFFFEF2F2)
            : (isDark
                ? Colors.white.withValues(alpha: 0.04)
                : const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlightRed
              ? const Color(0xFFFECACA)
              : (isDark ? Colors.white10 : Colors.grey.shade200),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 17)),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w900,
                    fontSize: 12.2,
                    color: highlightRed
                        ? const Color(0xFF991B1B)
                        : (isDark ? Colors.white : Colors.black87),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 11.7,
                    height: 1.4,
                    color: highlightRed
                        ? const Color(0xFF7F1D1D)
                        : (isDark ? Colors.white70 : Colors.black87),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label,
    IconData icon,
    bool isDark, {
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      style: TextStyle(
          fontSize: 13.5, color: isDark ? Colors.white : Colors.black87),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
            fontSize: 12.5, color: isDark ? Colors.white60 : Colors.black54),
        prefixIcon: Icon(icon, size: 18, color: _igPink),
        filled: true,
        fillColor:
            isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
              color: isDark ? Colors.white12 : Colors.grey.shade300),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
              color: isDark ? Colors.white12 : Colors.grey.shade300),
        ),
      ),
    );
  }
}

class _InstagramContractSignResult {
  final bool scrolledToBottom;
  final int readDurationSeconds;
  final DateTime acceptedAt;

  const _InstagramContractSignResult({
    required this.scrolledToBottom,
    required this.readDurationSeconds,
    required this.acceptedAt,
  });
}

/// Sonuna kadar kaydırılıp okunmadan onaylanamayan resmi Instagram Reklam & İş Birliği Sözleşmesi
class _InstagramLegalContractDialog extends StatefulWidget {
  final String contractRefCode;
  final bool isFreeTier;
  final String businessName;
  final String contactName;
  final String instagramUsername;
  final String phone;
  final String sector;
  final String portalInstagram;
  final _SelectablePaidPackage? paidPackage;
  final DateTime signedDate;
  final DateTime validUntilDate;
  final String freeCampaignEndDateStr;
  final int contractDurationDays;
  final double penaltyPerContentTry;

  const _InstagramLegalContractDialog({
    required this.contractRefCode,
    required this.isFreeTier,
    required this.businessName,
    required this.contactName,
    required this.instagramUsername,
    required this.phone,
    required this.sector,
    required this.portalInstagram,
    required this.paidPackage,
    required this.signedDate,
    required this.validUntilDate,
    required this.freeCampaignEndDateStr,
    required this.contractDurationDays,
    required this.penaltyPerContentTry,
  });

  @override
  State<_InstagramLegalContractDialog> createState() =>
      _InstagramLegalContractDialogState();
}

class _InstagramLegalContractDialogState
    extends State<_InstagramLegalContractDialog> {
  final ScrollController _scrollCtrl = ScrollController();
  late final DateTime _openedAt;
  double _progress = 0.0;
  bool _reachedBottom = false;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _openedAt = DateTime.now();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients &&
          _scrollCtrl.position.maxScrollExtent <= 10) {
        setState(() {
          _progress = 1.0;
          _reachedBottom = true;
        });
      }
    });
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final max = _scrollCtrl.position.maxScrollExtent;
    if (max <= 0) {
      if (!_reachedBottom) {
        setState(() {
          _progress = 1.0;
          _reachedBottom = true;
        });
      }
      return;
    }
    final pct = (_scrollCtrl.position.pixels / max).clamp(0.0, 1.0);
    final atEnd = _scrollCtrl.position.pixels >= max - 28;
    if ((pct - _progress).abs() > 0.015 || (atEnd && !_reachedBottom)) {
      setState(() {
        if (pct > _progress) _progress = pct;
        if (atEnd) {
          _progress = 1.0;
          _reachedBottom = true;
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _fmtDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year}';
  }

  String _fmtDateTime(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxH = media.size.height * 0.89;
    final maxW = media.size.width > 640 ? 610.0 : media.size.width * 0.94;
    final pctInt = (_progress * 100).round();
    final penalty = widget.penaltyPerContentTry.toInt();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH, maxWidth: maxW),
        child: Column(
          children: [
            // Header + okuma çubuğu
            Container(
              padding: const EdgeInsets.fromLTRB(18, 15, 12, 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.isFreeTier
                      ? const [Color(0xFF831843), Color(0xFFBE185D)]
                      : const [Color(0xFF1E1B4B), Color(0xFF4338CA)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.gavel_rounded,
                          color: Color(0xFFFDE047), size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.isFreeTier
                                  ? 'Instagram Ücretsiz İş Birliği Sözleşmesi'
                                  : 'Instagram Ücretli Reklam & Hizmet Sözleşmesi',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 14.5,
                              ),
                            ),
                            Text(
                              '6502 sy. TKHK • Ticaret Bakanlığı Kılavuzu • 6098 sy. TBK m. 179',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 10.8,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context, null),
                        icon: const Icon(Icons.close_rounded,
                            color: Colors.white70),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _reachedBottom
                        ? '✅ Sözleşmenin tamamı okundu — onaylayabilirsiniz.'
                        : 'Sözleşmeyi sonuna kadar okuyup kaydırın (%$pctInt)',
                    style: TextStyle(
                      color: _reachedBottom
                          ? const Color(0xFF6EE7B7)
                          : const Color(0xFFFEF08A),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: _progress,
                      minHeight: 6,
                      backgroundColor: Colors.white.withValues(alpha: 0.2),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _reachedBottom
                            ? const Color(0xFF10B981)
                            : const Color(0xFFFACC15),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Scrollable Legal Contract Content
            Expanded(
              child: Scrollbar(
                controller: _scrollCtrl,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Taraf & Paket Özeti
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'TARAFLAR VE SÖZLEŞME KÜNYESİ',
                              style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w900, fontSize: 12),
                            ),
                            const Divider(height: 14),
                            _row('Sözleşme Kodu', widget.contractRefCode),
                            _row('Düzenleme Tarihi',
                                _fmtDateTime(widget.signedDate)),
                            _row('Yayıncı / Platform',
                                'Pazarcık Portal (${widget.portalInstagram})'),
                            _row('İşletme / Esnaf', widget.businessName),
                            _row('Yetkili Ad Soyad', widget.contactName),
                            _row('İşletme Instagram', widget.instagramUsername,
                                highlight: true),
                            _row('Telefon', widget.phone),
                            if (widget.sector.isNotEmpty)
                              _row('Sektör', widget.sector),
                            if (widget.isFreeTier) ...[
                              _row('Sözleşme Türü',
                                  'Ücretsiz ${widget.contractDurationDays} Günlük İş Birliği'),
                              _row('Ücretsiz Dönem Sınırı',
                                  widget.freeCampaignEndDateStr),
                              _row('${widget.contractDurationDays} Günlük Bitiş',
                                  _fmtDate(widget.validUntilDate)),
                            ] else if (widget.paidPackage != null) ...[
                              _row('Seçili Paket', widget.paidPackage!.name,
                                  highlight: true),
                              _row('Paket Süresi',
                                  widget.paidPackage!.periodLabel),
                              _row(
                                'Toplam Bedel',
                                widget.paidPackage!.vatRate > 0
                                    ? '₺${widget.paidPackage!.totalWithVat.toStringAsFixed(2)} (Net ₺${widget.paidPackage!.netPrice.toStringAsFixed(2)} + %${widget.paidPackage!.vatRate} KDV)'
                                    : '₺${widget.paidPackage!.totalWithVat.toStringAsFixed(2)} (Net)',
                                highlight: true,
                              ),
                            ],
                            _row('Cayma / Erken İptal Bedeli',
                                'Gönderi veya Hikaye başına $penalty TL',
                                red: true),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Resmi Hukuki Maddeler
                      _article(
                        'MADDE 1 — TARAFLAR VE AMAÇ',
                        'İşbu Dijital Tanıtım, Sosyal Medya Reklam ve İş Birliği Sözleşmesi ("Sözleşme"); bir tarafta Pazarcık Portal Dijital Platformu ve resmi Instagram hesabı (${widget.portalInstagram}) ("Platform") ile diğer tarafta ${widget.businessName} adına hareket eden yetkili ${widget.contactName} (Instagram: ${widget.instagramUsername}) ("İşletme") arasında, işletmenin sosyal medya ve dijital mecralarda tanıtılmasına ilişkin karşılıklı hak, yükümlülük ve yaptırımları belirlemek üzere elektronik ortamda kurulmuştur.',
                      ),
                      if (widget.isFreeTier)
                        _article(
                          'MADDE 2 — ÜCRETSİZ DÖNEM, ${widget.freeCampaignEndDateStr} SINIRI VE SONRAKİ DÖNEM',
                          '1) Ücretsiz Dönem: İşbu sözleşme kapsamındaki tanıtım paylaşımları ${widget.freeCampaignEndDateStr} tarihine kadar ÜCRETSİZ olarak gerçekleştirilir. Bugün (${_fmtDate(widget.signedDate)}) onaylanan anlaşma ${widget.contractDurationDays} gün süreyle ve en fazla ${widget.freeCampaignEndDateStr} tarihine kadar kalan süre bazında geçerlidir.\n\n'
                          '2) Sonraki Dönem Fiyat Politikası: ${widget.freeCampaignEndDateStr} sonrasında uygulanacak ücretlendirme ve fiyat politikası henüz oluşturulmamıştır. Bu tarih sonrasında ücretsiz paylaşım taahhüdü kendiliğinden sona erer ve yeni dönem koşulları taraflarca ayrıca belirlenir.',
                        )
                      else
                        _article(
                          'MADDE 2 — SEÇİLEN ÜCRETLİ PAKET, KAPSAM VE BEDEL',
                          'İşletme, Pazarcık Portal tarafından sunulan "${widget.paidPackage!.name}" (${widget.paidPackage!.periodLabel}) paketini seçmiş olup, toplam ₺${widget.paidPackage!.totalWithVat.toStringAsFixed(2)} tutarındaki hizmet bedelini onaylamıştır.\n\n'
                          'Paket Kapsamı:\n${widget.paidPackage!.deliverables.map((e) => '• $e').join('\n')}\n\n'
                          'Hizmetin ifasına başlanması ve reklam/vitrin yayınının devreye alınması ile birlikte, 6502 sayılı Kanun ve Mesafeli Sözleşmeler Yönetmeliği m. 15/1-(h) uyarınca tüketicinin/işletmenin onayıyla ifasına başlanan dijital reklam hizmetlerinde keyfi cayma ve bedel iadesi yapılamaz.',
                        ),
                      _article(
                        'MADDE 3 — ${widget.contractDurationDays} GÜNLÜK YAYIN, İŞ BİRLİĞİ (COLLAB) VE ETİKETLEME YÜKÜMLÜLÜĞÜ',
                        'Taraflar arasında ${widget.contractDurationDays} günlük onay ve işleyiş süresi kararlaştırılmıştır. İşletme (${widget.instagramUsername}), bu ${widget.contractDurationDays} günlük süre boyunca sözleşme kapsamında yapılan ortak veya yönlendirilen tüm paylaşımlarda Pazarcık Portal\'ı (${widget.portalInstagram}) iş birliği (Instagram Collab) veya görünür etiket olarak eklemeyi, kabul edilen ortak gönderilerden ayrılmamayı ve paylaşımları süre dolmadan yayından kaldırmamayı/arşivlememeyi taahhüt eder.',
                      ),
                      _article(
                        'MADDE 4 — TİCARET BAKANLIĞI YASAL ZORUNLULUĞU (#işbirliği ve #reklam)',
                        '6502 sayılı Tüketicinin Korunması Hakkında Kanun\'un 61, 62 ve 63. maddeleri, Ticari Reklam ve Haksız Ticari Uygulamalar Yönetmeliği ile T.C. Ticaret Bakanlığı Reklam Kurulu\'nun "Sosyal Medya Etkileyicileri Tarafından Yapılan Ticari Reklam ve Haksız Ticari Uygulamalar Hakkında Kılavuzu" gereğince; işbu sözleşme kapsamında yayınlanan tüm gönderi, Reels ve hikayelerde ilk bakışta açık ve anlaşılır biçimde "#işbirliği" ve "#reklam" etiketlerinin yer alması YASAL ZORUNLULUKTUR.\n\n'
                        'İşletme; bu etiketlerin kaldırılmasını, gizlenmesini veya örtülü reklam yapılmasını talep edemez. İşletmenin bu kurala aykırı hareket ederek paylaşım yapması veya etiketi kaldırması sebebiyle Reklam Kurulu tarafından uygulanabilecek her türlü idari para cezası ve yaptırımdan doğan sorumluluk kusurlu tarafa rücu edilir.',
                      ),
                      _article(
                        'MADDE 5 — ERKEN İPTAL, KALDIRMA VE CAYMA BEDELİ / CEZAİ ŞART (6098 SY. TBK m. 179-182 & 6102 SY. TTK m. 22)',
                        '1) ${widget.contractDurationDays} günlük anlaşma süresi dolmadan İşletme tarafından haklı bir yasal sebep olmaksızın sözleşmenin tek taraflı iptal edilmesi, yayınlanan ortak gönderinin (Post/Reels) veya hikayenin (Story) silinmesi, arşivlenmesi, iş birliğinden (Collab) çıkılması yahut ${widget.portalInstagram} etiketinin kaldırılması hâlinde CAYMA BEDELİ (CEZAİ ŞART) uygulanır.\n\n'
                        '2) Cayma Bedeli Tutarı: İhlal edilen, erken kaldırılan veya iptal edilen HER BİR GÖNDERİ VEYA HİKAYE BAŞINA $penalty TL cezai şart ödenmesi taraflarca kabul edilmiştir.\n\n'
                        '3) İşbu cezai şart 6098 sayılı Türk Borçlar Kanunu m. 179-182 ve ticari işletmeler bakımından 6102 sayılı Türk Ticaret Kanunu m. 22 hükümleri kapsamında geçerli ve bağlayıcıdır. Ödenmemesi hâlinde 2004 sayılı İcra ve İflas Kanunu uyarınca ilamsız icra takibi başlatılabilir.',
                      ),
                      _article(
                        'MADDE 6 — FİKRİ MÜLKİYET VE İÇERİK SORUMLULUĞU',
                        'İşletme, tanıtım amacıyla ilettiği görsel, video, logo, marka ve fiyat bilgilerinin gerçeğe uygun, yasal mevzuata uyumlu ve üçüncü kişilerin telif/marka haklarını ihlal etmediğini beyan eder. Paylaşımlarda kullanılan ürün/fiyat vaatlerinden doğrudan İşletme sorumludur.',
                      ),
                      _article(
                        'MADDE 7 — ELEKTRONİK DELİL SÖZLEŞMESİ (6100 SY. HMK m. 193), KVKK VE YETKİLİ MAHKEME',
                        '1) İşbu Sözleşmenin İşletme yetkilisi tarafından sonuna kadar kaydırılarak okunduğuna, dijital olarak onaylandığına ilişkin Pazarcık Portal sunucu kayıtları, okuma süresi, Instagram kullanıcı adı (${widget.instagramUsername}), telefon numarası ve zaman damgalı `instagram_ad_contracts` arşiv kaydı 6100 sayılı HMK m. 193 gereğince kesin ve bağlayıcı delildir.\n\n'
                        '2) Kişisel ve ticari veriler 6698 sayılı KVKK m. 5/2-(c) uyarınca sözleşmenin ifası amacıyla saklanır. Uyuşmazlıklarda Kahramanmaraş / Pazarcık Mahkemeleri ve İcra Daireleri yetkilidir.',
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Alt Onay Alanı
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Colors.grey.shade200)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: _reachedBottom
                        ? () => setState(() => _checked = !_checked)
                        : null,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: !_reachedBottom
                            ? Colors.grey.shade100
                            : (_checked
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFFFFBEB)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: !_reachedBottom
                              ? Colors.grey.shade300
                              : (_checked
                                  ? const Color(0xFF10B981)
                                  : Colors.amber),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: _checked,
                              activeColor: const Color(0xFF059669),
                              onChanged: _reachedBottom
                                  ? (v) =>
                                      setState(() => _checked = v ?? false)
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _reachedBottom
                                  ? 'Sözleşmeyi sonuna kadar okudum; #işbirliği ve #reklam zorunluluğunu, ${widget.contractDurationDays} günlük süreyi, gönderi/hikaye başına $penalty TL cayma bedelini ve tüm hukuki şartları "Onaylıyorum" iradesiyle kabul ediyorum.'
                                  : 'Onaylamak için sözleşme metnini sonuna kadar okuyup kaydırın.',
                              style: TextStyle(
                                fontSize: 11.6,
                                fontWeight: FontWeight.w700,
                                color: _reachedBottom
                                    ? Colors.black87
                                    : Colors.black45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context, null),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('Vazgeç'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 5,
                        child: ElevatedButton.icon(
                          onPressed: (_reachedBottom && _checked)
                              ? () {
                                  final now = DateTime.now();
                                  final dur =
                                      now.difference(_openedAt).inSeconds;
                                  Navigator.pop(
                                    context,
                                    _InstagramContractSignResult(
                                      scrolledToBottom: true,
                                      readDurationSeconds: dur < 1 ? 1 : dur,
                                      acceptedAt: now,
                                    ),
                                  );
                                }
                              : null,
                          icon: const Icon(Icons.check_circle_rounded,
                              size: 18),
                          label: const Text(
                            'Onaylıyorum & Dijital İmzala',
                            style: TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            disabledBackgroundColor: Colors.grey.shade300,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String k, String v,
      {bool highlight = false, bool red = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 138,
            child: Text('$k:',
                style: const TextStyle(
                    fontSize: 11.4,
                    color: Colors.black54,
                    fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(
              v,
              style: TextStyle(
                fontSize: 11.8,
                fontWeight:
                    (highlight || red) ? FontWeight.w900 : FontWeight.w700,
                color: red
                    ? const Color(0xFFDC2626)
                    : (highlight ? const Color(0xFF4338CA) : Colors.black87),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _article(String title, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 12.4,
              fontWeight: FontWeight.w900,
              color: const Color(0xFF1E1B4B),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            body,
            style: const TextStyle(
              fontSize: 12.3,
              height: 1.5,
              color: Color(0xFF1F2937),
            ),
          ),
        ],
      ),
    );
  }
}
