// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../market_categories.dart';
import '../models/market_models.dart';
import '../providers/market_cart_provider.dart';
import '../services/barcode_ai_service.dart';
import '../widgets/market_review_sheet.dart';
import 'market_cart_checkout_screen.dart';

/// Getir Market / Yemeksepeti Market tarzı Mağaza & Ürünler Ekranı
///
/// - 2 kademeli Kategori & Alt Kategori çubuğu (İçecek -> Gazlı/Gazsız/Alkol, Manav -> Meyve/Sebze, Kahvaltılık -> Peynir/Zeytin/Süt...)
/// - Ürün kartı üzerinde anında + / - hızlı sepet kontrolü
/// - Yapay Zeka Alışveriş Asistanı ("Listeni yaz -> tek tıkla sepete ekle")
/// - Canlı stok durumu, indirim yüzdesi ve ücretsiz teslimat ilerleme çubuğu
class MarketStoreScreen extends StatefulWidget {
  final MarketStore store;
  final String? initialCategoryId;

  const MarketStoreScreen({
    super.key,
    required this.store,
    this.initialCategoryId,
  });

  @override
  State<MarketStoreScreen> createState() => _MarketStoreScreenState();
}

class _MarketStoreScreenState extends State<MarketStoreScreen> {
  static const Color _brandPurple = Color(0xFF5D3EBC);
  static const Color _accentYellow = Color(0xFFFFD300);

  late String _selectedCategoryId; // 'all' veya kategori id
  String _selectedSubCategory = 'Tümü';
  String _search = '';
  final TextEditingController _searchCtrl = TextEditingController();

  MarketStore? _liveStore;
  MarketStore get _currentStore => _liveStore ?? widget.store;
  bool get _isStoreOpenAndActive =>
      _currentStore.isOpen && _currentStore.status == 'active';

  @override
  void initState() {
    super.initState();
    _selectedCategoryId = widget.initialCategoryId ?? 'all';
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _addProduct(MarketProduct p) {
    final cart = context.read<MarketCartProvider>();
    if (!_isStoreOpenAndActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              '🔒 Bu market şu an kapalı veya duraklatılmıştır. Sipariş alınamıyor.'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (cart.isDifferentStore(_currentStore.id)) {
      showCupertinoDialog(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('Sepeti Sıfırla?'),
          content: Text(
              'Sepetinizde "${cart.activeStore?.name}" marketinden ürünler var. "${_currentStore.name}" marketinden devam etmek için sepet temizlensin mi?'),
          actions: [
            CupertinoDialogAction(
              child: const Text('Vazgeç'),
              onPressed: () => Navigator.pop(ctx),
            ),
            CupertinoDialogAction(
              isDestructiveAction: true,
              child: const Text('Temizle ve Ekle'),
              onPressed: () {
                Navigator.pop(ctx);
                cart.addProduct(_currentStore, p);
              },
            ),
          ],
        ),
      );
      return;
    }

    final ok = cart.addProduct(_currentStore, p);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '${p.name} için maksimum stok sınırına (${p.stockCount}) ulaştınız.'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openAiAssistant(List<MarketProduct> inventory) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AiMarketAssistantSheet(
        store: widget.store,
        inventory: inventory,
        onAddMatches: (matches) {
          final cart = context.read<MarketCartProvider>();
          int added = 0;
          for (final m in matches) {
            if (m.matchedProduct != null) {
              if (cart.addProduct(widget.store, m.matchedProduct!,
                  qty: m.suggestedQuantity)) {
                added++;
              }
            }
          }
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('🤖 Yapay Zeka $added ürünü sepetinize ekledi!'),
              backgroundColor: const Color(0xFF10B981),
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
      ),
    );
  }

  void _showProductDetail(MarketProduct p) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, _) {
          final cart = ctx.watch<MarketCartProvider>();
          final qty = cart.quantityOf(p.id);
          final cat = findMarketCategory(p.categoryId);

          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Center(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(18),
                                child: Container(
                                  height: 170,
                                  width: 170,
                                  color: const Color(0xFFF8FAFC),
                                  child: p.imageUrl.isNotEmpty
                                      ? Image.network(p.imageUrl,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, __, ___) => Center(
                                                child: Text(cat?.emoji ?? '🛒',
                                                    style: const TextStyle(
                                                        fontSize: 60)),
                                              ))
                                      : Center(
                                          child: Text(cat?.emoji ?? '🛒',
                                              style: const TextStyle(
                                                  fontSize: 60)),
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                if (cat != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: cat.color.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${cat.emoji} ${cat.name}${p.subCategory.isNotEmpty ? " • ${p.subCategory}" : ""}',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: cat.color),
                                    ),
                                  ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: p.isInStock
                                        ? Colors.green.shade50
                                        : Colors.red.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    !p.isInStock
                                        ? 'Tükendi'
                                        : (p.unlimitedStock
                                            ? 'Stokta Var'
                                            : 'Stok: ${p.stockCount}'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: p.isInStock
                                          ? Colors.green.shade700
                                          : Colors.red.shade700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              p.name,
                              style: GoogleFonts.inter(
                                  fontSize: 18, fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${p.brand.isNotEmpty ? "${p.brand} • " : ""}${p.formattedUnit}${p.barcode.isNotEmpty ? " • Barkod: ${p.barcode}" : ""}',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54),
                            ),
                            if (p.description.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                p.description,
                                style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.black87,
                                    height: 1.4),
                              ),
                            ],
                            if (p.isAlcohol) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text(
                                  '🔞 Bu ürün 18 yaş ve üzeri müşteriler için geçerlidir. Teslimatta kimlik kontrolü yapılabilir.',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.red),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (p.hasDiscount)
                          Text(
                            '${p.price.toStringAsFixed(2)} ₺',
                            style: const TextStyle(
                              fontSize: 13,
                              decoration: TextDecoration.lineThrough,
                              color: Colors.black38,
                            ),
                          ),
                        Text(
                          '${p.effectivePrice.toStringAsFixed(2)} ₺',
                          style: GoogleFonts.inter(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: _brandPurple,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    if (!p.isInStock)
                      ElevatedButton(
                        onPressed: null,
                        child: const Text('Stokta Yok'),
                      )
                    else if (qty == 0)
                      SizedBox(
                        height: 46,
                        child: ElevatedButton.icon(
                          onPressed: () => _addProduct(p),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandPurple,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 22),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(CupertinoIcons.cart_badge_plus,
                              size: 18),
                          label: const Text('Sepete Ekle',
                              style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: _brandPurple,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: () => cart.decrement(p.id),
                              icon: const Icon(CupertinoIcons.minus,
                                  color: Colors.white, size: 18),
                            ),
                            Text(
                              '$qty',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            IconButton(
                              onPressed: () => _addProduct(p),
                              icon: const Icon(CupertinoIcons.plus,
                                  color: Colors.white, size: 18),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cart = context.watch<MarketCartProvider>();
    final selectedCat = _selectedCategoryId == 'all'
        ? null
        : findMarketCategory(_selectedCategoryId);

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('markets')
          .doc(widget.store.id)
          .snapshots(),
      builder: (context, storeSnap) {
        if (storeSnap.hasData) {
          if (storeSnap.data!.exists) {
            _liveStore = MarketStore.fromDoc(storeSnap.data!);
          } else {
            return Scaffold(
              appBar: AppBar(title: Text(widget.store.name)),
              body: const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Bu market artık aktif değil veya kaldırılmıştır.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            );
          }
        }
        final isOpenNow = _isStoreOpenAndActive;

        return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF5F6FA),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('market_products')
            .where('marketId', isEqualTo: widget.store.id)
            .limit(400)
            .snapshots(),
        builder: (context, snapshot) {
          final allProducts = (snapshot.data?.docs ?? [])
              .map((d) => MarketProduct.fromDoc(d))
              .where((p) => p.isAvailable)
              .toList();

          var products = allProducts.where((p) {
            if (_selectedCategoryId != 'all' &&
                p.categoryId != _selectedCategoryId) {
              return false;
            }
            if (_selectedSubCategory != 'Tümü' &&
                p.subCategory != _selectedSubCategory) {
              return false;
            }
            if (_search.isNotEmpty) {
              final hay =
                  '${p.name} ${p.brand} ${p.subCategory} ${p.barcode} ${p.description}'
                      .toLowerCase();
              return hay.contains(_search);
            }
            return true;
          }).toList();

          // Stokta olanlar + indirimliler üstte
          products.sort((a, b) {
            if (a.isInStock != b.isInStock) return a.isInStock ? -1 : 1;
            if (a.hasDiscount != b.hasDiscount) return a.hasDiscount ? -1 : 1;
            return a.name.compareTo(b.name);
          });

          return SafeArea(
            child: Column(
              children: [
                // ── Üst Bar ──
                Container(
                  color: isOpenNow ? _brandPurple : const Color(0xFF475569),
                  padding: const EdgeInsets.fromLTRB(8, 8, 12, 12),
                  child: Column(
                    children: [
                      if (!isOpenNow)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: [
                              Icon(CupertinoIcons.lock_fill,
                                  color: Colors.white, size: 15),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'MARKET ŞU AN KAPALI • Ürünleri inceleyebilirsiniz ancak sipariş alınmamaktadır.',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(CupertinoIcons.back,
                                color: Colors.white),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.store.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                  ),
                                ),
                                Text(
                                  '⚡ ${widget.store.deliveryTimeMin}-${widget.store.deliveryTimeMax} dk • Min ${widget.store.minOrderAmount.toInt()} ₺',
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          // ⭐ Yorumlar Butonu
                          GestureDetector(
                            onTap: () => MarketReviewsListSheet.show(
                              context,
                              marketId: widget.store.id,
                              marketName: widget.store.name,
                              marketOwnerId: widget.store.ownerId,
                            ),
                            child: Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.18),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star_rounded,
                                      color: _accentYellow, size: 15),
                                  const SizedBox(width: 3),
                                  Text(
                                    widget.store.rating.toStringAsFixed(1),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // 🤖 Yapay Zeka Asistan Butonu
                          ElevatedButton.icon(
                            onPressed: () => _openAiAssistant(allProducts),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _accentYellow,
                              foregroundColor: _brandPurple,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Text('🤖',
                                style: TextStyle(fontSize: 14)),
                            label: const Text(
                              'AI Liste',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Mağaza İçi Arama
                      Container(
                        height: 40,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) =>
                              setState(() => _search = v.toLowerCase().trim()),
                          style: const TextStyle(
                              fontSize: 13, color: Colors.black87),
                          decoration: InputDecoration(
                            hintText: 'Ürün, marka veya barkod ara...',
                            hintStyle: const TextStyle(
                                fontSize: 12.5, color: Colors.black45),
                            prefixIcon: const Icon(CupertinoIcons.search,
                                size: 18, color: _brandPurple),
                            suffixIcon: _search.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(
                                        CupertinoIcons.clear_circled,
                                        size: 16,
                                        color: Colors.black38),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _search = '');
                                    },
                                  )
                                : null,
                            border: InputBorder.none,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 9),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ── 1. Kademe: Ana Kategoriler ──
                Container(
                  height: 48,
                  color: isDark ? const Color(0xFF141923) : Colors.white,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    children: [
                      _catPill(
                        label: 'Tümü (${allProducts.length})',
                        selected: _selectedCategoryId == 'all',
                        onTap: () => setState(() {
                          _selectedCategoryId = 'all';
                          _selectedSubCategory = 'Tümü';
                        }),
                      ),
                      ...kMarketCategories.map((cat) {
                        final count = allProducts
                            .where((p) => p.categoryId == cat.id)
                            .length;
                        return _catPill(
                          label:
                              '${cat.emoji} ${cat.name}${count > 0 ? " ($count)" : ""}',
                          selected: _selectedCategoryId == cat.id,
                          onTap: () => setState(() {
                            _selectedCategoryId = cat.id;
                            _selectedSubCategory = 'Tümü';
                          }),
                        );
                      }),
                    ],
                  ),
                ),

                // ── 2. Kademe: Alt Kategoriler (Örn: Gazlı, Gazsız, Alkol / Meyve, Sebze) ──
                if (selectedCat != null)
                  Container(
                    height: 40,
                    color: isDark
                        ? const Color(0xFF101520)
                        : const Color(0xFFF1F5F9),
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      children: [
                        _subPill(
                          label: 'Tümü',
                          selected: _selectedSubCategory == 'Tümü',
                          color: selectedCat.color,
                          onTap: () =>
                              setState(() => _selectedSubCategory = 'Tümü'),
                        ),
                        ...selectedCat.subCategories.map((sub) => _subPill(
                              label: sub,
                              selected: _selectedSubCategory == sub,
                              color: selectedCat.color,
                              onTap: () =>
                                  setState(() => _selectedSubCategory = sub),
                            )),
                      ],
                    ),
                  ),

                // ── Ürün Izgarası (Getir Tarzı 3'lü/2'li Responsive) ──
                Expanded(
                  child: snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData
                      ? const Center(child: CupertinoActivityIndicator())
                      : products.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(selectedCat?.emoji ?? '🛒',
                                        style: const TextStyle(fontSize: 48)),
                                    const SizedBox(height: 10),
                                    Text(
                                      'Bu reyonda henüz ürün bulunmuyor',
                                      style: GoogleFonts.inter(
                                        fontWeight: FontWeight.w800,
                                        color: isDark
                                            ? Colors.white70
                                            : Colors.black54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : LayoutBuilder(
                              builder: (context, constraints) {
                                final cols = constraints.maxWidth >= 520 ? 3 : 2;
                                return GridView.builder(
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 12, 12, 95),
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: cols,
                                    crossAxisSpacing: 10,
                                    mainAxisSpacing: 10,
                                    childAspectRatio: 0.70,
                                  ),
                                  itemCount: products.length,
                                  itemBuilder: (context, i) =>
                                      _buildProductCard(products[i], isDark, cart),
                                );
                              },
                            ),
                ),
              ],
            ),
          );
        },
      ),

      // ── Yapışkan Alt Sepet & Ücretsiz Teslimat Barı ──
      bottomNavigationBar:
          !cart.isEmpty && isOpenNow && cart.activeStore?.id == widget.store.id
          ? Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF141923) : Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.1),
                    blurRadius: 16,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.store.freeDeliveryOver > 0 &&
                          cart.subtotal < widget.store.freeDeliveryOver)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '🚚 Ücretsiz teslimat için ${(widget.store.freeDeliveryOver - cart.subtotal).toStringAsFixed(2)} ₺ daha ekleyin!',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF10B981),
                            ),
                          ),
                        ),
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.push(
                          context,
                          CupertinoPageRoute(
                            builder: (_) => const MarketCartCheckoutScreen(),
                          ),
                        ),
                        child: Container(
                          height: 50,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: BoxDecoration(
                            color: _brandPurple,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _accentYellow,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Text(
                                  '${cart.totalItemCount}',
                                  style: const TextStyle(
                                    color: _brandPurple,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'Sepeti Onayla & Öde',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Text(
                                '${cart.total.toStringAsFixed(2)} ₺',
                                style: const TextStyle(
                                  color: _accentYellow,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
        );
      },
    );
  }

  Widget _catPill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: selected ? _brandPurple : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Center(
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : const Color(0xFF334155),
            ),
          ),
        ),
      ),
    );
  }

  Widget _subPill({
    required String label,
    required bool selected,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: selected ? color : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : Colors.black87,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProductCard(
      MarketProduct p, bool isDark, MarketCartProvider cart) {
    final qty = cart.quantityOf(p.id);
    final cat = findMarketCategory(p.categoryId);

    return GestureDetector(
      onTap: () => _showProductDetail(p),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1A1F2B) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: qty > 0
                ? _brandPurple
                : (isDark
                    ? Colors.white.withOpacity(0.08)
                    : Colors.grey.shade200),
            width: qty > 0 ? 1.6 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ürün Görseli + Hızlı + / - Butonu
            Expanded(
              flex: 6,
              child: Stack(
                children: [
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF111622)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: p.imageUrl.isNotEmpty
                          ? Image.network(
                              p.imageUrl,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Center(
                                child: Text(cat?.emoji ?? '🛒',
                                    style: const TextStyle(fontSize: 38)),
                              ),
                            )
                          : Center(
                              child: Text(cat?.emoji ?? '🛒',
                                  style: const TextStyle(fontSize: 38)),
                            ),
                    ),
                  ),
                  if (p.hasDiscount)
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.redAccent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '-%${p.discountPercent}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  if (!p.isInStock)
                    Positioned.fill(
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.48),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: Text(
                            'TÜKENDİ',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (p.isInStock)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: qty == 0
                          ? GestureDetector(
                              onTap: () => _addProduct(p),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: _brandPurple.withOpacity(0.3)),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.1),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                                child: const Icon(CupertinoIcons.plus,
                                    color: _brandPurple, size: 18),
                              ),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                color: _brandPurple,
                                borderRadius: BorderRadius.circular(10),
                                boxShadow: [
                                  BoxShadow(
                                    color: _brandPurple.withOpacity(0.35),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  InkWell(
                                    onTap: () => _addProduct(p),
                                    child: const Padding(
                                      padding: EdgeInsets.all(5),
                                      child: Icon(CupertinoIcons.plus,
                                          color: Colors.white, size: 14),
                                    ),
                                  ),
                                  Text(
                                    '$qty',
                                    style: const TextStyle(
                                      color: _accentYellow,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12,
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => cart.decrement(p.id),
                                    child: const Padding(
                                      padding: EdgeInsets.all(5),
                                      child: Icon(CupertinoIcons.minus,
                                          color: Colors.white, size: 14),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                ],
              ),
            ),

            // Fiyat + İsim + Birim
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${p.effectivePrice.toStringAsFixed(2)} ₺',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            color: _brandPurple,
                          ),
                        ),
                        if (p.hasDiscount) ...[
                          const SizedBox(width: 5),
                          Text(
                            '${p.price.toStringAsFixed(0)}₺',
                            style: const TextStyle(
                              fontSize: 10.5,
                              decoration: TextDecoration.lineThrough,
                              color: Colors.black38,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      p.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Text(
                          p.formattedUnit,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white54 : Colors.black45,
                          ),
                        ),
                        const Spacer(),
                        if (!p.unlimitedStock && p.isInStock && p.stockCount <= 5)
                          Text(
                            'Son ${p.stockCount}',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.deepOrange,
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

/// 🤖 Yapay Zeka Market Alışveriş Asistanı Alt Sayfası
class _AiMarketAssistantSheet extends StatefulWidget {
  final MarketStore store;
  final List<MarketProduct> inventory;
  final ValueChanged<List<AiShoppingMatch>> onAddMatches;

  const _AiMarketAssistantSheet({
    required this.store,
    required this.inventory,
    required this.onAddMatches,
  });

  @override
  State<_AiMarketAssistantSheet> createState() =>
      _AiMarketAssistantSheetState();
}

class _AiMarketAssistantSheetState extends State<_AiMarketAssistantSheet> {
  final TextEditingController _promptCtrl = TextEditingController();
  List<AiShoppingMatch> _matches = [];
  bool _searched = false;

  static const _quickPrompts = [
    '🧀 Kahvaltı sofrası hazırla',
    '🍝 Makarna malzemeleri',
    '🍿 Misafir / film atıştırmalıkları',
    '🍳 Menemen malzemeleri',
    '🧴 Ev temizlik paketi',
    '🛒 Temel mutfak alışverişi',
  ];

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  void _runAi(String text) {
    _promptCtrl.text = text;
    final found = BarcodeAiService.instance
        .matchShoppingPrompt(text, widget.inventory);
    setState(() {
      _matches = found;
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final validMatches =
        _matches.where((m) => m.matchedProduct != null).toList();
    final estimatedTotal = validMatches.fold<double>(
        0,
        (sum, m) =>
            sum + (m.matchedProduct!.effectivePrice * m.suggestedQuantity));

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.78,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF5D3EBC), Color(0xFF10B981)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text('🤖', style: TextStyle(fontSize: 20)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Yapay Zeka Market Asistanı',
                        style: GoogleFonts.inter(
                            fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      const Text(
                        'Alışveriş listeni veya yemeği yaz, stoktan anında sepet hazırla!',
                        style: TextStyle(fontSize: 11.5, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Serbest metin girişi
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promptCtrl,
                    onSubmitted: _runAi,
                    decoration: InputDecoration(
                      hintText: 'Örn: 2 ekmek, süt, domates, kola, peynir',
                      hintStyle: const TextStyle(fontSize: 12.5),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () => _runAi(_promptCtrl.text),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF5D3EBC),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Bul',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Hazır akıllı senaryolar
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickPrompts
                  .map((q) => ActionChip(
                        backgroundColor: const Color(0xFFF1F5F9),
                        side: BorderSide.none,
                        label: Text(q,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                        onPressed: () => _runAi(q),
                      ))
                  .toList(),
            ),
            const SizedBox(height: 12),

            Expanded(
              child: !_searched
                  ? const Center(
                      child: Text(
                        'Yukarıdan bir paket seçin veya ihtiyacınızı yazın ✨',
                        style: TextStyle(color: Colors.black45),
                      ),
                    )
                  : _matches.isEmpty
                      ? const Center(
                          child: Text(
                            'Bu markette eşleşen ürün bulunamadı.',
                            style: TextStyle(color: Colors.black45),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _matches.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final m = _matches[i];
                            final p = m.matchedProduct;
                            if (p == null) {
                              return Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '❌ "${m.requestedText}" — Bu marketin stoğunda bulunamadı',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.black45),
                                ),
                              );
                            }
                            return Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: Colors.green.shade200),
                              ),
                              child: Row(
                                children: [
                                  const Icon(CupertinoIcons.checkmark_circle_fill,
                                      color: Color(0xFF10B981), size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${p.name} (${m.suggestedQuantity}x)',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13),
                                        ),
                                        Text(
                                          '${p.formattedUnit} • "${m.requestedText}" eşleşti',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.black54),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${(p.effectivePrice * m.suggestedQuantity).toStringAsFixed(2)} ₺',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: Color(0xFF5D3EBC),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),

            if (validMatches.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onAddMatches(validMatches);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(CupertinoIcons.cart_fill_badge_plus),
                  label: Text(
                    '${validMatches.length} Ürünü Sepete Ekle (${estimatedTotal.toStringAsFixed(2)} ₺)',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 14),
                  ),
                ),
              ),
            ],
          ],
        ),
          ),
        ),
      ),
    );
  }
}
