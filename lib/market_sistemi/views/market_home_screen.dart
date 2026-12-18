// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:convex_bottom_bar/convex_bottom_bar.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../main.dart';
import '../../profil/profile.dart';
import '../market_categories.dart';
import '../models/market_models.dart';
import '../providers/market_cart_provider.dart';
import 'market_application_page.dart';
import 'market_cart_checkout_screen.dart';
import 'market_order_tracking_screen.dart';
import 'market_seller_dashboard.dart';
import 'market_store_screen.dart';
import '../widgets/market_review_sheet.dart';

/// Getir Market / Yemeksepeti Market tarzı Online Market Ana Ekranı
class MarketHomeScreen extends StatefulWidget {
  final VoidCallback? onReturnToPortal;

  const MarketHomeScreen({super.key, this.onReturnToPortal});

  @override
  State<MarketHomeScreen> createState() => _MarketHomeScreenState();
}

class _MarketHomeScreenState extends State<MarketHomeScreen> {
  static const Color _brandPurple = Color(0xFF5D3EBC);
  static const Color _brandViolet = Color(0xFF7C3AED);
  static const Color _accentYellow = Color(0xFFFFD300);

  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';
  String? _selectedCategoryFilter;
  int _bottomNavIndex = 0; // 0: Market, 1: Sepet, 2: Ana Sayfa, 3: Siparişler, 4: Profil

  void _returnToPortalHome() {
    if (widget.onReturnToPortal != null) {
      widget.onReturnToPortal!();
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const PazarcikAnaEkran()),
      (route) => false,
    );
  }

  void _onBottomTabSelected(int index) {
    if (index == 2) {
      _returnToPortalHome();
      return;
    }
    setState(() => _bottomNavIndex = index);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openMyOrdersOrActiveOrder() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Siparişlerinizi görmek için giriş yapmalısınız.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MarketMyOrdersSheet(uid: uid),
    );
  }

  Future<void> _handleMerchantAction() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Market başvurusu / paneli için önce giriş yapın.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // Yemek sistemi gibi: Sadece yönetici tarafından ONAYLANMIŞ aktif marketi olan esnaflar panele girer.
    // Onaysız herkes (yeni başvuru veya beklemedeki başvuru) MarketApplicationPage'e yönlendirilir.
    try {
      final marketDoc = await FirebaseFirestore.instance
          .collection('markets')
          .doc(user.uid)
          .get();
      if (!mounted) return;
      if (marketDoc.exists &&
          (marketDoc.data()?['status'] ?? '') == 'active') {
        Navigator.push(
          context,
          CupertinoPageRoute(
            builder: (_) => MarketSellerDashboard(marketId: user.uid),
          ),
        );
        return;
      }
    } catch (_) {}

    if (!mounted) return;
    Navigator.push(
      context,
      CupertinoPageRoute(builder: (_) => const MarketApplicationPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cart = context.watch<MarketCartProvider>();

    Widget activeBody;
    switch (_bottomNavIndex) {
      case 1:
        activeBody = MarketCartCheckoutScreen(
          onBrowseMarkets: () => setState(() => _bottomNavIndex = 0),
        );
        break;
      case 3:
        activeBody = _MarketOrdersTabView(
          isDark: isDark,
          onBrowseMarkets: () => setState(() => _bottomNavIndex = 0),
        );
        break;
      case 4:
        activeBody = const ProfileScreen();
        break;
      default:
        activeBody = Stack(
          children: [
            _buildMarketFeed(isDark, cart),
            if (!cart.isEmpty)
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: _buildFloatingMiniCartBar(cart),
              ),
          ],
        );
        break;
    }

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF5F6FA),
      body: activeBody,
      bottomNavigationBar: ConvexAppBar(
        key: ValueKey('market_nav_${_bottomNavIndex}_${cart.totalItemCount}'),
        backgroundColor: isDark ? const Color(0xFF131B2E) : Colors.white,
        activeColor: _brandPurple,
        color: isDark ? Colors.white54 : Colors.grey.shade500,
        initialActiveIndex: _bottomNavIndex,
        elevation: 15,
        height: 65,
        top: -25,
        curveSize: 85,
        style: TabStyle.fixedCircle,
        items: [
          const TabItem(
            icon: Icons.local_grocery_store_rounded,
            title: 'Market',
          ),
          TabItem(
            icon: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.shopping_bag_rounded,
                  color: _bottomNavIndex == 1
                      ? _brandPurple
                      : (isDark ? Colors.white54 : Colors.grey.shade500),
                ),
                if (!cart.isEmpty)
                  Positioned(
                    right: -8,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: _accentYellow,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _brandPurple, width: 1.2),
                      ),
                      child: Text(
                        '${cart.totalItemCount}',
                        style: const TextStyle(
                          color: _brandPurple,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            title: 'Sepet',
          ),
          // Merkezdeki Ana Sayfa Dönüş Butonu (Yemek sistemiyle aynı ergonomi)
          TabItem(
            icon: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_brandPurple, _brandViolet],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: _brandPurple.withOpacity(0.45),
                    blurRadius: 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: const Center(
                child: Icon(
                  Icons.home_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ),
            title: 'Ana Sayfa',
          ),
          const TabItem(
            icon: Icons.receipt_long_rounded,
            title: 'Siparişler',
          ),
          const TabItem(
            icon: Icons.person_rounded,
            title: 'Profil',
          ),
        ],
        onTap: _onBottomTabSelected,
      ),
    );
  }

  Widget _buildFloatingMiniCartBar(MarketCartProvider cart) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _bottomNavIndex = 1),
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [_brandPurple, _brandViolet],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: _brandPurple.withOpacity(0.38),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _accentYellow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${cart.totalItemCount}',
                  style: const TextStyle(
                    color: _brandPurple,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sepete Git',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                    if (cart.activeStore != null)
                      Text(
                        cart.activeStore!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 10.5),
                      ),
                  ],
                ),
              ),
              Text(
                '${cart.total.toStringAsFixed(2)} ₺',
                style: GoogleFonts.inter(
                  color: _accentYellow,
                  fontWeight: FontWeight.w900,
                  fontSize: 15.5,
                ),
              ),
              const SizedBox(width: 6),
              const Icon(CupertinoIcons.chevron_right,
                  color: Colors.white, size: 17),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMarketFeed(bool isDark, MarketCartProvider cart) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
          // ── Getir/Yemeksepeti Market Hero Header ──
          SliverToBoxAdapter(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [_brandPurple, _brandViolet],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius:
                    BorderRadius.vertical(bottom: Radius.circular(26)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (widget.onReturnToPortal != null)
                        GestureDetector(
                          onTap: widget.onReturnToPortal,
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            margin: const EdgeInsets.only(right: 10),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(CupertinoIcons.home,
                                color: Colors.white, size: 19),
                          ),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Pazarcık ',
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _accentYellow,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'MARKET',
                                    style: GoogleFonts.inter(
                                      color: _brandPurple,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '⚡ Dakikalar içinde kapında • Yapay Zeka Destekli',
                              style: GoogleFonts.inter(
                                color: Colors.white.withOpacity(0.88),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Siparişlerim & Canlı Sıra Butonu
                      IconButton(
                        tooltip: 'Market Siparişlerim & Sıra Takibi',
                        onPressed: _openMyOrdersOrActiveOrder,
                        icon: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(CupertinoIcons.cube_box_fill,
                              color: Colors.white, size: 19),
                        ),
                      ),
                      // Market Esnaf Paneli / Başvuru
                      IconButton(
                        tooltip: 'Market Paneli / Başvuru',
                        onPressed: _handleMerchantAction,
                        icon: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _accentYellow,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.storefront_rounded,
                              color: _brandPurple, size: 19),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Arama Çubuğu
                  Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.12),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) =>
                          setState(() => _search = v.toLowerCase().trim()),
                      style: GoogleFonts.inter(
                          fontSize: 13.5, color: Colors.black87),
                      decoration: InputDecoration(
                        hintText: 'Market veya ürün ara (süt, meyve, kola...)',
                        hintStyle: GoogleFonts.inter(
                            fontSize: 13, color: Colors.black45),
                        prefixIcon: const Icon(CupertinoIcons.search,
                            color: _brandPurple, size: 20),
                        suffixIcon: _search.isNotEmpty
                            ? IconButton(
                                icon: const Icon(CupertinoIcons.clear_circled,
                                    size: 18, color: Colors.black38),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _search = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Öne Çıkan Özellik Şeritleri ──
          SliverToBoxAdapter(
            child: SizedBox(
              height: 104,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                children: [
                  _promoBanner(
                    colors: const [Color(0xFF10B981), Color(0xFF059669)],
                    emoji: '🤖',
                    title: 'Yapay Zeka Alışveriş',
                    subtitle: 'Listeni yaz, sepetin tek tıkla dolsun',
                  ),
                  _promoBanner(
                    colors: const [Color(0xFFF59E0B), Color(0xFFEA580C)],
                    emoji: '🔢',
                    title: 'Canlı Sıra Sistemi',
                    subtitle: 'Sipariş sıranı ve kuryeni anlık gör',
                  ),
                  _promoBanner(
                    colors: const [Color(0xFF2563EB), Color(0xFF4F46E5)],
                    emoji: '🏦',
                    title: 'Nakit • Kart • IBAN',
                    subtitle: 'Kişiye özel kodla kolay ödeme',
                  ),
                ],
              ),
            ),
          ),

          // ── ⭐ Teslim Edilmiş Değerlendirme Bekleyen Sipariş Hatırlatıcısı ──
          SliverToBoxAdapter(
            child: _buildPendingReviewPrompt(),
          ),

          // ── ⚡ Market Fırsatları & 🌟 Öne Çıkanlar (İndirimler Öncelikli) ──
          SliverToBoxAdapter(
            child: _buildDealsAndFeaturedShowcase(isDark),
          ),

          // ── Geniş Market Kategorileri Izgarası ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Row(
                children: [
                  Text(
                    'Kategoriler',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const Spacer(),
                  if (_selectedCategoryFilter != null)
                    GestureDetector(
                      onTap: () =>
                          setState(() => _selectedCategoryFilter = null),
                      child: Text(
                        'Filtreyi Temizle',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _brandPurple,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 98,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                itemCount: kMarketCategories.length,
                itemBuilder: (context, index) {
                  final cat = kMarketCategories[index];
                  final selected = _selectedCategoryFilter == cat.id;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _selectedCategoryFilter = selected ? null : cat.id;
                    }),
                    child: Container(
                      width: 82,
                      margin: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? _brandPurple
                            : (isDark
                                ? const Color(0xFF1A1F2B)
                                : Colors.white),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: selected
                              ? _brandPurple
                              : (isDark
                                  ? Colors.white.withOpacity(0.08)
                                  : Colors.grey.shade200),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(cat.emoji, style: const TextStyle(fontSize: 26)),
                          const SizedBox(height: 5),
                          Text(
                            cat.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? Colors.white
                                  : (isDark
                                      ? Colors.white70
                                      : const Color(0xFF1E293B)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          // ── Marketler Başlığı ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Text(
                    'Pazarcık Marketleri',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _handleMerchantAction,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      foregroundColor: _brandPurple,
                    ),
                    icon: const Icon(Icons.add_business_rounded, size: 16),
                    label: const Text('Market Aç / Yönet',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ),

          // ── Canlı Marketler Listesi ──
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('markets')
                .limit(100)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CupertinoActivityIndicator(radius: 14)),
                  ),
                );
              }

              var stores = (snapshot.data?.docs ?? [])
                  .map((d) => MarketStore.fromDoc(d))
                  .where((s) => s.status == 'active')
                  .toList();

              if (_search.isNotEmpty) {
                stores = stores
                    .where((s) =>
                        s.name.toLowerCase().contains(_search) ||
                        s.description.toLowerCase().contains(_search) ||
                        s.address.toLowerCase().contains(_search))
                    .toList();
              }

              // Açık marketler üstte
              stores.sort((a, b) {
                if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
                return b.rating.compareTo(a.rating);
              });

              if (stores.isEmpty) {
                return SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1A1F2B) : Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withOpacity(0.08)
                              : Colors.grey.shade200,
                        ),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: _brandPurple.withOpacity(0.1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.local_grocery_store_rounded,
                                size: 42, color: _brandPurple),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _search.isNotEmpty
                                ? 'Aramanıza uygun market bulunamadı'
                                : 'Online Market Sistemi Hazır!',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pazarcık\'ta market, bakkal, manav veya şarküteri işletiyorsanız hemen ücretsiz mağazanızı açıp barkod okuyucu ile ürün eklemeye başlayın.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: isDark ? Colors.white60 : Colors.black54,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton.icon(
                              onPressed: _handleMerchantAction,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _brandPurple,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.storefront_rounded,
                                  size: 18),
                              label: const Text(
                                'Marketimi Ücretsiz Aç / Panele Gir',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return SliverPadding(
                padding: EdgeInsets.fromLTRB(
                    14, 0, 14, cart.isEmpty ? 40 : 96),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _MarketStoreCard(
                      store: stores[index],
                      isDark: isDark,
                      initialCategoryId: _selectedCategoryFilter,
                    ),
                    childCount: stores.length,
                  ),
                ),
              );
            },
          ),
        ],
      );
  }

  Widget _buildPendingReviewPrompt() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('orders')
          .where('customerId', isEqualTo: uid)
          .limit(30)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final now = DateTime.now();
        QueryDocumentSnapshot? eligible;

        for (final doc in snap.data!.docs) {
          final d = doc.data() as Map<String, dynamic>;
          if (d['orderType'] != 'market') continue;
          if ((d['status'] ?? '').toString() != 'Teslim Edildi') continue;
          if (d['isReviewed'] == true) continue;

          // Teslimattan 1 saat geçtiyse veya bildirim gönderildiyse öne çıkar
          final delivered = d['deliveredAt'] ?? d['lastUpdate'];
          final deliveredAt = delivered is Timestamp ? delivered.toDate() : null;
          if (deliveredAt != null &&
              now.difference(deliveredAt).inMinutes >= 60) {
            eligible = doc;
            break;
          }
        }

        if (eligible == null) return const SizedBox.shrink();
        final data = eligible.data() as Map<String, dynamic>;
        final orderId = eligible.id;
        final marketId =
            (data['marketId'] ?? data['sellerId'] ?? '').toString();
        final marketName = (data['storeName'] ?? 'Market').toString();
        final orderNumber =
            (data['orderNumber'] ?? orderId.substring(0, 6)).toString();

        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFF59E0B), Color(0xFFEA580C)],
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.orange.withOpacity(0.3),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                const Text('⭐', style: TextStyle(fontSize: 28)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$marketName Siparişinizi Puanlayın!',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                        ),
                      ),
                      const Text(
                        'İsminizi gizleyerek tek seferlik yorum yapabilirsiniz.',
                        style: TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  onPressed: () => MarketReviewSheet.show(
                    context,
                    orderId: orderId,
                    marketId: marketId,
                    marketName: marketName,
                    orderNumber: orderNumber,
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFEA580C),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Yorum Yap',
                      style: TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openProductStore(MarketProduct p) async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('markets')
          .doc(p.marketId)
          .get();
      if (!mounted || !doc.exists) return;
      final store = MarketStore.fromDoc(doc);
      Navigator.push(
        context,
        CupertinoPageRoute(
          builder: (_) => MarketStoreScreen(
            store: store,
            initialCategoryId: p.categoryId,
          ),
        ),
      );
    } catch (_) {}
  }

  Widget _buildDealsAndFeaturedShowcase(bool isDark) {
    // Önce yalnızca AKTİF marketleri çek; silinmiş veya duraklatılmış marketlerin ürünleri asla görünmesin
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('markets')
          .where('status', isEqualTo: 'active')
          .limit(100)
          .snapshots(),
      builder: (context, mSnap) {
        if (!mSnap.hasData || mSnap.data!.docs.isEmpty) {
          return const SizedBox.shrink();
        }
        final activeMarkets = <String, MarketStore>{};
        for (final doc in mSnap.data!.docs) {
          final st = MarketStore.fromDoc(doc);
          activeMarkets[st.id] = st;
          if (st.ownerId.isNotEmpty) activeMarkets[st.ownerId] = st;
        }

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('market_products')
              .limit(120)
              .snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) return const SizedBox.shrink();
            final all = snap.data!.docs
                .map((d) => MarketProduct.fromDoc(d))
                .where((p) =>
                    p.isInStock && activeMarkets.containsKey(p.marketId))
                .toList();
            if (all.isEmpty) return const SizedBox.shrink();

            // 1. Market Fırsatları (açık marketler üstte, en yüksek indirim en başta!)
            final deals = all.where((p) => p.isDeal || p.hasDiscount).toList()
              ..sort((a, b) {
                final aOpen = activeMarkets[a.marketId]?.isOpen ?? false;
                final bOpen = activeMarkets[b.marketId]?.isOpen ?? false;
                if (aOpen != bOpen) return aOpen ? -1 : 1;
                if (a.hasDiscount != b.hasDiscount) return a.hasDiscount ? -1 : 1;
                if (a.discountPercent != b.discountPercent) {
                  return b.discountPercent.compareTo(a.discountPercent);
                }
                if (a.isDeal != b.isDeal) return a.isDeal ? -1 : 1;
                return b.salesCount.compareTo(a.salesCount);
              });

            // 2. Öne Çıkanlar (açık marketler üstte, indirimliler öncelikli)
            final featured = List<MarketProduct>.from(all)
              ..sort((a, b) {
                final aOpen = activeMarkets[a.marketId]?.isOpen ?? false;
                final bOpen = activeMarkets[b.marketId]?.isOpen ?? false;
                if (aOpen != bOpen) return aOpen ? -1 : 1;
                int score(MarketProduct p) {
                  int s = 0;
                  if (p.hasDiscount) s += 100 + p.discountPercent;
                  if (p.isFeatured) s += 60;
                  if (p.isDeal) s += 40;
                  s += p.salesCount;
                  return s;
                }

                return score(b).compareTo(score(a));
              });

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (deals.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFEF4444), Color(0xFFF97316)],
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '⚡ FIRSATLAR',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Market Fırsatları',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const Text(
                          'İndirimler Öncelikli',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.deepOrange,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 186,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      itemCount: deals.take(12).length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, i) {
                        final prod = deals[i];
                        final open =
                            activeMarkets[prod.marketId]?.isOpen ?? false;
                        return _dealProductCard(prod, isDark,
                            highlightDeal: true, isMarketOpen: open);
                      },
                    ),
                  ),
                ],

                // 🌟 Öne Çıkan Ürünler
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Row(
                    children: [
                      Text(
                        '🌟 Öne Çıkan Market Ürünleri',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 178,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: featured.take(12).length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final prod = featured[i];
                      final open =
                          activeMarkets[prod.marketId]?.isOpen ?? false;
                      return _dealProductCard(prod, isDark, isMarketOpen: open);
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _dealProductCard(MarketProduct p, bool isDark,
      {bool highlightDeal = false, bool isMarketOpen = true}) {
    final cat = findMarketCategory(p.categoryId);
    final badgeText = !isMarketOpen
        ? 'KAPALI'
        : (p.hasDiscount
            ? '-%${p.discountPercent} İNDİRİM'
            : (p.dealLabel.isNotEmpty
                ? p.dealLabel
                : (p.isDeal ? 'Fırsat' : 'Öne Çıkan')));

    return Opacity(
      opacity: isMarketOpen ? 1.0 : 0.56,
      child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openProductStore(p),
      child: Container(
        width: 144,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1A1F2B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: highlightDeal && p.hasDiscount
                ? Colors.deepOrange.withOpacity(0.45)
                : (isDark
                    ? Colors.white.withOpacity(0.08)
                    : Colors.grey.shade200),
            width: highlightDeal && p.hasDiscount ? 1.4 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  height: 90,
                  width: double.infinity,
                  margin: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF111622)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: p.imageUrl.isNotEmpty
                        ? Image.network(p.imageUrl,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Center(
                                  child: Text(cat?.emoji ?? '🛒',
                                      style: const TextStyle(fontSize: 34)),
                                ))
                        : Center(
                            child: Text(cat?.emoji ?? '🛒',
                                style: const TextStyle(fontSize: 34)),
                          ),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: p.hasDiscount
                          ? Colors.redAccent
                          : const Color(0xFF5D3EBC),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '${p.effectivePrice.toStringAsFixed(2)} ₺',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          color: _brandPurple,
                          fontSize: 13.5,
                        ),
                      ),
                      if (p.hasDiscount) ...[
                        const SizedBox(width: 4),
                        Text(
                          '${p.price.toStringAsFixed(0)}₺',
                          style: const TextStyle(
                            fontSize: 10,
                            decoration: TextDecoration.lineThrough,
                            color: Colors.black38,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    p.formattedUnit,
                    style: TextStyle(
                      fontSize: 10,
                      color: isDark ? Colors.white54 : Colors.black45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _promoBanner({
    required List<Color> colors,
    required String emoji,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: 235,
      margin: const EdgeInsets.only(right: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: colors.first.withOpacity(0.28),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.22),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(emoji, style: const TextStyle(fontSize: 22)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: Colors.white.withOpacity(0.9),
                    fontSize: 10.5,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MarketStoreCard extends StatelessWidget {
  final MarketStore store;
  final bool isDark;
  final String? initialCategoryId;

  const _MarketStoreCard({
    required this.store,
    required this.isDark,
    this.initialCategoryId,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        Navigator.push(
          context,
          CupertinoPageRoute(
            builder: (_) => MarketStoreScreen(
              store: store,
              initialCategoryId: initialCategoryId,
            ),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1A1F2B) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark
                ? Colors.white.withOpacity(0.08)
                : Colors.grey.shade200,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Kapak Görseli & Açık/Kapalı + Canlı Sıra Rozeti
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
              child: Stack(
                children: [
                  ColorFiltered(
                    colorFilter: store.isOpen
                        ? const ColorFilter.mode(
                            Colors.transparent, BlendMode.dst)
                        : const ColorFilter.matrix(<double>[
                            0.2126, 0.7152, 0.0722, 0, 0,
                            0.2126, 0.7152, 0.0722, 0, 0,
                            0.2126, 0.7152, 0.0722, 0, 0,
                            0, 0, 0, 1, 0,
                          ]),
                    child: SizedBox(
                      height: 126,
                      width: double.infinity,
                      child: store.coverUrl.isNotEmpty
                          ? Image.network(
                              store.coverUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _defaultCover(),
                            )
                          : _defaultCover(),
                    ),
                  ),
                  if (!store.isOpen)
                    Positioned.fill(
                      child: Container(
                        color: Colors.black.withOpacity(0.45),
                        alignment: Alignment.center,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.78),
                            borderRadius: BorderRadius.circular(99),
                            border:
                                Border.all(color: Colors.white30, width: 1),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.lock_fill,
                                  color: Colors.redAccent, size: 14),
                              SizedBox(width: 6),
                              Text(
                                'ŞU AN KAPALI • Sipariş Alınmıyor',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  // Açık / Kapalı rozeti
                  Positioned(
                    top: 10,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: store.isOpen
                            ? const Color(0xFF10B981)
                            : Colors.grey.shade700,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        store.isOpen ? '● AÇIK' : '● KAPALI',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                  // Canlı Sipariş Sırası Rozeti (KVKK uyumlu: markets.activeQueueIds)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: StreamBuilder<DocumentSnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('markets')
                          .doc(store.id)
                          .snapshots(),
                      builder: (context, snap) {
                        final m =
                            snap.data?.data() as Map<String, dynamic>? ?? {};
                        final q = m['activeQueueIds'];
                        final activeCount = q is List ? q.length : 0;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.72),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            activeCount == 0
                                ? '⚡ Sıra Yok • Hemen Hazır'
                                : '🔢 $activeCount Sipariş Sırada',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (store.logoUrl.isNotEmpty)
                        Container(
                          width: 42,
                          height: 42,
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade200),
                            image: DecorationImage(
                              image: NetworkImage(store.logoUrl),
                              fit: BoxFit.cover,
                            ),
                          ),
                        )
                      else
                        Container(
                          width: 42,
                          height: 42,
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF5D3EBC).withOpacity(0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.local_grocery_store_rounded,
                              color: Color(0xFF5D3EBC), size: 22),
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.name,
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              store.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.amber.withOpacity(0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded,
                                color: Colors.amber, size: 15),
                            const SizedBox(width: 2),
                            Text(
                              store.rating.toStringAsFixed(1),
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                                color: isDark
                                    ? Colors.amber.shade200
                                    : Colors.amber.shade900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _infoChip(
                        CupertinoIcons.clock_fill,
                        '${store.deliveryTimeMin}-${store.deliveryTimeMax} dk',
                        const Color(0xFF5D3EBC),
                      ),
                      _infoChip(
                        CupertinoIcons.bag_fill,
                        'Min ${store.minOrderAmount.toInt()} ₺',
                        const Color(0xFF0EA5E9),
                      ),
                      _infoChip(
                        CupertinoIcons.car_detailed,
                        store.deliveryFee <= 0
                            ? 'Ücretsiz Teslimat'
                            : '${store.deliveryFee.toInt()} ₺ (${store.freeDeliveryOver.toInt()}₺+ Ücretsiz)',
                        const Color(0xFF10B981),
                      ),
                      if (store.hasValidIban)
                        _infoChip(
                          Icons.account_balance_rounded,
                          'IBAN',
                          const Color(0xFFF59E0B),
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

  Widget _defaultCover() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF4C1D95), Color(0xFF7C3AED), Color(0xFF10B981)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text('🥬', style: TextStyle(fontSize: 32)),
            SizedBox(width: 10),
            Text('🧀', style: TextStyle(fontSize: 32)),
            SizedBox(width: 10),
            Text('🥤', style: TextStyle(fontSize: 32)),
            SizedBox(width: 10),
            Text('🥖', style: TextStyle(fontSize: 32)),
          ],
        ),
      ),
    );
  }

  Widget _infoChip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Kullanıcının Market Siparişlerini Listeleyen Alt Çekmece
class _MarketMyOrdersSheet extends StatelessWidget {
  final String uid;
  const _MarketMyOrdersSheet({required this.uid});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 10),
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: [
                const Icon(CupertinoIcons.cube_box_fill,
                    color: Color(0xFF5D3EBC), size: 22),
                const SizedBox(width: 10),
                Text(
                  'Market Siparişlerim',
                  style: GoogleFonts.inter(
                      fontSize: 17, fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('orders')
                  .where('customerId', isEqualTo: uid)
                  .limit(50)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CupertinoActivityIndicator());
                }
                final docs = snap.data!.docs.where((d) {
                  final m = d.data() as Map<String, dynamic>;
                  return m['orderType'] == 'market';
                }).toList();

                docs.sort((a, b) {
                  final am = a.data() as Map<String, dynamic>;
                  final bm = b.data() as Map<String, dynamic>;
                  final at = (am['orderDate'] ?? am['createdAt']);
                  final bt = (bm['orderDate'] ?? bm['createdAt']);
                  final ad = at is Timestamp
                      ? at.toDate()
                      : DateTime.fromMillisecondsSinceEpoch(0);
                  final bd = bt is Timestamp
                      ? bt.toDate()
                      : DateTime.fromMillisecondsSinceEpoch(0);
                  return bd.compareTo(ad);
                });

                if (docs.isEmpty) {
                  return const Center(
                    child: Text(
                      'Henüz market siparişiniz bulunmuyor.',
                      style: TextStyle(
                          color: Colors.black45, fontWeight: FontWeight.w600),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final doc = docs[i];
                    final d = doc.data() as Map<String, dynamic>;
                    final orderNumber =
                        (d['orderNumber'] ?? doc.id.substring(0, 6)).toString();
                    final storeName = (d['storeName'] ?? 'Market').toString();
                    final status = (d['status'] ?? 'Onay Bekliyor').toString();
                    final total =
                        ((d['totalAmount'] ?? d['totalPrice'] ?? 0) as num)
                            .toDouble();
                    final payment = (d['paymentMethod'] ?? '').toString();

                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          CupertinoPageRoute(
                            builder: (_) =>
                                MarketOrderTrackingScreen(orderId: doc.id),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color:
                                    const Color(0xFF5D3EBC).withOpacity(0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                  Icons.local_grocery_store_rounded,
                                  color: Color(0xFF5D3EBC)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$storeName • #$orderNumber',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13.5),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '$status • $payment',
                                    style: const TextStyle(
                                        fontSize: 11.5, color: Colors.black54),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${total.toStringAsFixed(2)} ₺',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF5D3EBC),
                                      fontSize: 14),
                                ),
                                const Text(
                                  'Takip Et ➔',
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF10B981)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
        ),
      ),
    );
  }
}


/// Market Alt Barı → "Siparişler" Sekmesi (Aktif & Geçmiş Market Siparişleri)
class _MarketOrdersTabView extends StatelessWidget {
  final bool isDark;
  final VoidCallback onBrowseMarkets;

  const _MarketOrdersTabView({
    required this.isDark,
    required this.onBrowseMarkets,
  });

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final bg = isDark ? const Color(0xFF0B0F19) : const Color(0xFFF5F6FA);
    final cardBg = isDark ? const Color(0xFF131B2E) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: cardBg,
        elevation: 0,
        centerTitle: true,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.cube_box_fill,
                color: Color(0xFF5D3EBC), size: 20),
            const SizedBox(width: 8),
            Text(
              'Market Siparişlerim',
              style: GoogleFonts.inter(
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: textPrimary,
              ),
            ),
          ],
        ),
      ),
      body: uid == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(CupertinoIcons.person_crop_circle_badge_exclam,
                        size: 56, color: Color(0xFF5D3EBC)),
                    const SizedBox(height: 12),
                    Text(
                      'Siparişlerinizi görmek için giriş yapın',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('orders')
                  .where('customerId', isEqualTo: uid)
                  .limit(50)
                  .snapshots(),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting &&
                    !snap.hasData) {
                  return const Center(child: CupertinoActivityIndicator());
                }
                final docs = (snap.data?.docs ?? []).where((d) {
                  final m = d.data() as Map<String, dynamic>;
                  return m['orderType'] == 'market';
                }).toList();

                docs.sort((a, b) {
                  final am = a.data() as Map<String, dynamic>;
                  final bm = b.data() as Map<String, dynamic>;
                  final at = (am['orderDate'] ?? am['createdAt']);
                  final bt = (bm['orderDate'] ?? bm['createdAt']);
                  final ad = at is Timestamp
                      ? at.toDate()
                      : DateTime.fromMillisecondsSinceEpoch(0);
                  final bd = bt is Timestamp
                      ? bt.toDate()
                      : DateTime.fromMillisecondsSinceEpoch(0);
                  return bd.compareTo(ad);
                });

                if (docs.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color:
                                  const Color(0xFF5D3EBC).withOpacity(0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.local_grocery_store_rounded,
                              size: 46,
                              color: Color(0xFF5D3EBC),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Henüz Market Siparişiniz Yok',
                            style: GoogleFonts.inter(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pazarcık\'taki yerel marketlerden sipariş verdiğinizde anlık sıra ve kurye takibini buradan yapabilirsiniz.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark ? Colors.white60 : Colors.black54,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 18),
                          ElevatedButton.icon(
                            onPressed: onBrowseMarkets,
                            icon: const Icon(Icons.storefront_rounded,
                                size: 18),
                            label: const Text(
                              'Marketlere Göz At',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF5D3EBC),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 22, vertical: 12),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final doc = docs[i];
                    final d = doc.data() as Map<String, dynamic>;
                    final orderNumber =
                        (d['orderNumber'] ?? doc.id.substring(0, 6)).toString();
                    final storeName = (d['storeName'] ?? 'Market').toString();
                    final status = (d['status'] ?? 'Onay Bekliyor').toString();
                    final total =
                        ((d['totalAmount'] ?? d['totalPrice'] ?? 0) as num)
                            .toDouble();
                    final payment = (d['paymentMethod'] ?? '').toString();
                    final isDone = status == 'Teslim Edildi';
                    final isCancelled = status.contains('İptal');

                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Navigator.push(
                          context,
                          CupertinoPageRoute(
                            builder: (_) =>
                                MarketOrderTrackingScreen(orderId: doc.id),
                          ),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark
                                ? Colors.white10
                                : Colors.grey.shade200,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: (isCancelled
                                        ? Colors.red
                                        : isDone
                                            ? const Color(0xFF10B981)
                                            : const Color(0xFF5D3EBC))
                                    .withOpacity(0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                isCancelled
                                    ? Icons.cancel_rounded
                                    : isDone
                                        ? Icons.check_circle_rounded
                                        : Icons.local_grocery_store_rounded,
                                color: isCancelled
                                    ? Colors.red
                                    : isDone
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFF5D3EBC),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$storeName • #$orderNumber',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                      color: textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '$status • $payment',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: isDark
                                          ? Colors.white60
                                          : Colors.black54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${total.toStringAsFixed(2)} ₺',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF5D3EBC),
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isDone ? 'Detay / Yorum ➔' : 'Takip Et ➔',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
