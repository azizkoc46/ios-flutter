// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pazarcik_portal/esnaf_sistemi/lib/services/courier_service.dart';
import 'package:pazarcik_portal/esnaf_sistemi/lib/views/main/seller/dashboard_screens/manage_couriers.dart';
import 'package:pazarcik_portal/utils/portal_file_upload.dart';
import 'package:pazarcik_portal/widgets/seller_notification_banner.dart';
import '../market_categories.dart';
import '../models/market_models.dart';
import '../services/barcode_ai_service.dart';
import '../widgets/barcode_scanner_modal.dart';
import '../widgets/market_promo_packages_sheet.dart';

/// Gelişmiş Online Market Esnaf Yönetim Paneli
///
/// 1. Canlı Siparişler & Sıra Yönetimi (#1, #2, #3...) + Kurye Atama + IBAN Doğrulama
/// 2. Kamera ile Barkod / Karekod Okutma + Otomatik Ürün Tanıma + Stok (Sınırsız / Adet) + Birim (Kg/Adet/ml/L) + Fotoğraf
/// 3. Market Profili, Ödeme Yöntemleri (Nakit/Kart/IBAN), Banka & IBAN Ayarları
/// 4. İstatistikler, Kurye Yönetimi & Tek Tıkla Başlangıç Kataloğu
class MarketSellerDashboard extends StatefulWidget {
  final String marketId;

  const MarketSellerDashboard({super.key, required this.marketId});

  @override
  State<MarketSellerDashboard> createState() => _MarketSellerDashboardState();
}

class _MarketSellerDashboardState extends State<MarketSellerDashboard>
    with SingleTickerProviderStateMixin {
  static const Color _brandPurple = Color(0xFF5D3EBC);
  static const Color _accentYellow = Color(0xFFFFD300);

  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        backgroundColor: _brandPurple,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Row(
          children: [
            const Icon(Icons.storefront_rounded,
                color: _accentYellow, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Market Yönetim Paneli',
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w900, fontSize: 16.5),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Kurye Yönetimi',
            onPressed: () => Navigator.push(
              context,
              CupertinoPageRoute(builder: (_) => const ManageCouriersScreen()),
            ),
            icon: const Icon(Icons.delivery_dining_rounded,
                color: _accentYellow),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: _accentYellow,
          indicatorWeight: 3,
          labelColor: _accentYellow,
          unselectedLabelColor: Colors.white70,
          labelStyle:
              GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 12),
          tabs: const [
            Tab(icon: Icon(CupertinoIcons.list_number, size: 18), text: 'Siparişler'),
            Tab(icon: Icon(CupertinoIcons.barcode_viewfinder, size: 18), text: 'Ürünler'),
            Tab(icon: Icon(Icons.account_balance_rounded, size: 18), text: 'Ayarlar & IBAN'),
            Tab(icon: Icon(CupertinoIcons.chart_bar_fill, size: 18), text: 'Özet'),
          ],
        ),
      ),
      body: Column(
        children: [
          SellerNotificationBanner(
            sellerUid: widget.marketId,
            marketId: widget.marketId,
            onOpenOrdersTap: () => _tabCtrl.animateTo(0),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _SellerOrdersTab(marketId: widget.marketId),
                _SellerProductsTab(marketId: widget.marketId),
                _SellerSettingsTab(marketId: widget.marketId),
                _SellerSummaryTab(marketId: widget.marketId),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// TAB 1: CANLI SİPARİŞLER & FIFO SIRA SİSTEMİ (#1, #2, #3...)
// ═════════════════════════════════════════════════════════════════════════════
class _SellerOrdersTab extends StatelessWidget {
  final String marketId;
  const _SellerOrdersTab({required this.marketId});

  Future<void> _updateOrderStatus(
    BuildContext context,
    DocumentSnapshot orderDoc,
    String newStatus,
  ) async {
    final data = orderDoc.data() as Map<String, dynamic>;
    final prevStatus = (data['status'] ?? '').toString();

    final updateMap = <String, dynamic>{
      'status': newStatus,
      'lastUpdate': FieldValue.serverTimestamp(),
    };

    // Teslim edildiğinde 1 saat sonra otomatik değerlendirme bildirimi planla
    if (newStatus == 'Teslim Edildi') {
      updateMap['deliveredAt'] = FieldValue.serverTimestamp();
      updateMap['reviewNotifyAt'] =
          Timestamp.fromDate(DateTime.now().add(const Duration(hours: 1)));
      updateMap['reviewNotificationSent'] = false;
      if (data['isReviewed'] != true) {
        updateMap['isReviewed'] = false;
      }
    }

    await orderDoc.reference.update(updateMap);

    // Sipariş ilk kez onaylandığında sınırlı stoklu ürünlerden düş
    if (prevStatus == 'Onay Bekliyor' && newStatus == 'Sipariş Onaylandı') {
      final items = (data['items'] as List?) ?? [];
      for (final raw in items) {
        final it = raw as Map<String, dynamic>;
        final prodId = (it['productId'] ?? '').toString();
        final qty = ((it['quantity'] ?? 1) as num).toInt();
        if (prodId.isEmpty) continue;
        try {
          final pRef = FirebaseFirestore.instance
              .collection('market_products')
              .doc(prodId);
          final pSnap = await pRef.get();
          if (pSnap.exists) {
            final pData = pSnap.data()!;
            final unlimited = pData['unlimitedStock'] != false;
            if (!unlimited) {
              final cur = ((pData['stockCount'] ?? 0) as num).toInt();
              final next = (cur - qty).clamp(0, 999999);
              await pRef.update({'stockCount': next});
            }
          }
        } catch (_) {}
      }
    }

    // Müşteriye durum bildirimi gönder
    final customerId = (data['customerId'] ?? '').toString();
    final orderNum = (data['orderNumber'] ?? '').toString();
    if (customerId.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('notifications').add({
          'to': customerId,
          'title': '🛒 Market Siparişiniz: $newStatus',
          'message': '#$orderNum numaralı siparişiniz "$newStatus" durumuna geçti.',
          'orderId': orderDoc.id,
          'type': 'market_order_status',
          'isRead': false,
          'time': FieldValue.serverTimestamp(),
        });
      } catch (_) {}
    }

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sipariş "$newStatus" olarak güncellendi ✅'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _dispatchWithCourier(
    BuildContext context,
    DocumentSnapshot orderDoc,
  ) async {
    final couriersSnap = await FirebaseFirestore.instance
        .collection('couriers')
        .where('sellerId', isEqualTo: marketId)
        .where('isActive', isEqualTo: true)
        .get();

    if (!context.mounted) return;
    final couriers = couriersSnap.docs;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '🛵 Kuryeye Teslim Et / Yola Çıkar',
              style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900, fontSize: 16),
            ),
            const SizedBox(height: 10),
            if (couriers.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Kayıtlı kuryeniz yok. Kurye atamadan yola çıkarabilir veya sağ üstten kurye ekleyebilirsiniz.',
                  style: TextStyle(fontSize: 12.5, color: Colors.black54),
                ),
              )
            else
              ...couriers.map((c) {
                final cd = c.data();
                final name = (cd['name'] ?? 'Kurye').toString();
                final phone = (cd['phone'] ?? '').toString();
                return ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFEDE9FE),
                    child: Icon(Icons.delivery_dining_rounded,
                        color: Color(0xFF5D3EBC)),
                  ),
                  title: Text(name,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(phone),
                  trailing: const Icon(CupertinoIcons.chevron_right, size: 16),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await orderDoc.reference.update({
                      'status': 'Yolda',
                      'courierId': c.id,
                      'courierName': name,
                      'courierPhone': CourierService.normalizePhone(phone),
                      'onTheWayAt': FieldValue.serverTimestamp(),
                      'lastUpdate': FieldValue.serverTimestamp(),
                    });
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Sipariş $name kuryesi ile yola çıktı 🛵'),
                          backgroundColor: const Color(0xFF5D3EBC),
                        ),
                      );
                    }
                  },
                );
              }),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _updateOrderStatus(context, orderDoc, 'Yolda');
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF5D3EBC),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.local_shipping_rounded),
                label: const Text('Kurye Seçmeden "Yolda" İşaretle',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('orders')
          .where('sellerId', isEqualTo: marketId)
          .limit(100)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CupertinoActivityIndicator());
        }
        final all = snap.data!.docs.where((d) {
          final m = d.data() as Map<String, dynamic>;
          return m['orderType'] == 'market';
        }).toList();

        DateTime dtOf(QueryDocumentSnapshot d) {
          final m = d.data() as Map<String, dynamic>;
          final ts = m['orderDate'] ?? m['createdAt'];
          return ts is Timestamp
              ? ts.toDate()
              : DateTime.fromMillisecondsSinceEpoch(0);
        }

        // Aktif siparişler FIFO (en eski ilk sırada #1!)
        final active = all.where((d) {
          final st = ((d.data() as Map<String, dynamic>)['status'] ?? '').toString();
          return st != 'Teslim Edildi' && !st.contains('İptal');
        }).toList()
          ..sort((a, b) => dtOf(a).compareTo(dtOf(b)));

        final past = all.where((d) {
          final st = ((d.data() as Map<String, dynamic>)['status'] ?? '').toString();
          return st == 'Teslim Edildi' || st.contains('İptal');
        }).toList()
          ..sort((a, b) => dtOf(b).compareTo(dtOf(a)));

        if (all.isEmpty) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('📦', style: TextStyle(fontSize: 48)),
                SizedBox(height: 10),
                Text('Henüz gelen market siparişi yok.',
                    style: TextStyle(
                        color: Colors.black54, fontWeight: FontWeight.w700)),
              ],
            ),
          );
        }

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (active.isNotEmpty) ...[
              Text(
                '🔥 AKTİF SİPARİŞ SIRASI (${active.length})',
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w900,
                    fontSize: 12.5,
                    color: const Color(0xFF5D3EBC)),
              ),
              const SizedBox(height: 8),
              ...List.generate(active.length, (i) {
                return _buildOrderCard(context, active[i], queuePos: i + 1);
              }),
              const SizedBox(height: 18),
            ],
            if (past.isNotEmpty) ...[
              Text(
                'GEÇMİŞ SİPARİŞLER (${past.length})',
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: Colors.black45),
              ),
              const SizedBox(height: 8),
              ...past.take(25).map((d) => _buildOrderCard(context, d)),
            ],
          ],
        );
      },
    );
  }

  Widget _buildOrderCard(BuildContext context, DocumentSnapshot doc,
      {int? queuePos}) {
    final d = doc.data() as Map<String, dynamic>;
    final status = (d['status'] ?? 'Onay Bekliyor').toString();
    final orderNum = (d['orderNumber'] ?? doc.id.substring(0, 6)).toString();
    final customerName = (d['customerName'] ?? 'Müşteri').toString();
    final phone = (d['customerPhone'] ?? '').toString();
    final addr = (d['deliveryAddress'] ?? '').toString();
    final note = (d['orderNote'] ?? '').toString();
    final payment = (d['paymentMethod'] ?? 'Kapıda Nakit').toString();
    final total =
        ((d['totalAmount'] ?? d['totalPrice'] ?? 0) as num).toDouble();
    final items = (d['items'] as List?) ?? [];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: queuePos != null
              ? const Color(0xFF5D3EBC).withOpacity(0.35)
              : Colors.grey.shade200,
          width: queuePos != null ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (queuePos != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF5D3EBC),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'SIRA #$queuePos',
                    style: const TextStyle(
                      color: Color(0xFFFFD300),
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  '#$orderNum • $customerName',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 14),
                ),
              ),
              Text(
                '${total.toStringAsFixed(2)} ₺',
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF10B981),
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _chip(status, const Color(0xFF5D3EBC)),
              _chip(
                payment,
                payment.contains('IBAN') ? Colors.amber.shade800 : Colors.blueGrey,
              ),
              if (phone.isNotEmpty)
                GestureDetector(
                  onTap: () async {
                    final u = Uri.parse('tel:${phone.replaceAll(' ', '')}');
                    if (await canLaunchUrl(u)) await launchUrl(u);
                  },
                  child: _chip('📞 $phone', Colors.teal),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('📍 $addr',
              style: const TextStyle(fontSize: 12, color: Colors.black87)),
          if (note.isNotEmpty)
            Text('📝 Not: $note',
                style: const TextStyle(
                    fontSize: 12,
                    color: Colors.deepOrange,
                    fontWeight: FontWeight.w700)),
          const Divider(height: 16),
          ...items.map((raw) {
            final it = raw as Map<String, dynamic>;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '• ${it['quantity']}x ${it['name']} (${it['unitLabel'] ?? ''}) — ${((it['totalPrice'] ?? 0) as num).toStringAsFixed(2)} ₺',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            );
          }),
          if (queuePos != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (status == 'Onay Bekliyor')
                  ElevatedButton.icon(
                    onPressed: () =>
                        _updateOrderStatus(context, doc, 'Sipariş Onaylandı'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white),
                    icon: const Icon(CupertinoIcons.checkmark, size: 15),
                    label: const Text('Onayla',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                if (status == 'Sipariş Onaylandı' || status == 'Onay Bekliyor')
                  ElevatedButton.icon(
                    onPressed: () =>
                        _updateOrderStatus(context, doc, 'Hazırlanıyor'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange,
                        foregroundColor: Colors.white),
                    icon: const Icon(CupertinoIcons.cube_box, size: 15),
                    label: const Text('Hazırlanıyor',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                if (status != 'Yolda')
                  ElevatedButton.icon(
                    onPressed: () => _dispatchWithCourier(context, doc),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF5D3EBC),
                        foregroundColor: Colors.white),
                    icon: const Icon(Icons.delivery_dining_rounded, size: 16),
                    label: const Text('Kurye / Yola Çıkar',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                if (status == 'Yolda')
                  ElevatedButton.icon(
                    onPressed: () =>
                        _updateOrderStatus(context, doc, 'Teslim Edildi'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white),
                    icon: const Icon(CupertinoIcons.checkmark_seal_fill,
                        size: 15),
                    label: const Text('Teslim Edildi',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                OutlinedButton(
                  onPressed: () =>
                      _updateOrderStatus(context, doc, 'İptal Edildi'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('İptal'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(String text, Color c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text,
          style:
              TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// TAB 2: ÜRÜNLER + KAMERA BARKOD OKUYUCU + STOK & BİRİM YÖNETİMİ
// ═════════════════════════════════════════════════════════════════════════════
class _SellerProductsTab extends StatefulWidget {
  final String marketId;
  const _SellerProductsTab({required this.marketId});

  @override
  State<_SellerProductsTab> createState() => _SellerProductsTabState();
}

class _SellerProductsTabState extends State<_SellerProductsTab> {
  String _search = '';
  String _catFilter = 'all';

  Future<void> _openEditor({
    MarketProduct? existing,
    String? preScannedBarcode,
  }) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MarketProductEditorSheet(
        marketId: widget.marketId,
        existing: existing,
        preScannedBarcode: preScannedBarcode,
      ),
    );
  }

  Future<void> _scanAndAdd() async {
    final code = await MarketBarcodeScannerModal.show(context);
    if (code == null || code.isEmpty || !mounted) return;
    await _openEditor(preScannedBarcode: code);
  }

  Future<void> _adjustStock(MarketProduct p, int delta) async {
    final next = (p.stockCount + delta).clamp(0, 999999);
    await FirebaseFirestore.instance
        .collection('market_products')
        .doc(p.id)
        .update({
      'unlimitedStock': false,
      'stockCount': next,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _deleteProduct(MarketProduct p) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Ürünü Sil'),
        content: Text('"${p.name}" silinsin mi?'),
        actions: [
          CupertinoDialogAction(
            child: const Text('Vazgeç'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('Sil'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok == true) {
      await FirebaseFirestore.instance
          .collection('market_products')
          .doc(p.id)
          .delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      body: Column(
        children: [
          // Üst Hızlı Butonlar: Barkod Okut & Manuel Ürün Ekle
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: _scanAndAdd,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF5D3EBC),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(CupertinoIcons.barcode_viewfinder,
                          size: 20),
                      label: const Text('Barkod Okut & Ekle',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 12.5)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: () => _openEditor(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: const Icon(CupertinoIcons.plus_circle_fill,
                          size: 18),
                      label: const Text('Manuel Ürün Ekle',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 12.5)),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Aylık Fırsat & Öne Çıkan Kota Şeridi (Aylık 1 ücretsiz, +3=250₺, +5=500₺)
          StreamBuilder<DocumentSnapshot>(
            stream: FirebaseFirestore.instance
                .collection('markets')
                .doc(widget.marketId)
                .snapshots(),
            builder: (context, mSnap) {
              final store = (mSnap.hasData && mSnap.data!.exists)
                  ? MarketStore.fromDoc(mSnap.data!)
                  : null;
              final limit = store?.monthlyPromoLimit ?? 1;
              final used = store?.activeMonthUsedPromoIds.length ?? 0;
              final isFull = used >= limit;

              return Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: isFull
                        ? const Color(0xFFFFF7ED)
                        : const Color(0xFFF3E8FF),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: isFull
                          ? Colors.orange.shade300
                          : const Color(0xFFDDD6FE),
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(isFull ? '🔒' : '⚡',
                          style: const TextStyle(fontSize: 16)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Aylık Fırsat & Öne Çıkan Hakkınız: $used / $limit',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: isFull
                                    ? const Color(0xFF9A3412)
                                    : const Color(0xFF4C1D95),
                              ),
                            ),
                            Text(
                              store?.effectivePromoPackageLabel ??
                                  'Ücretsiz Plan (Aylık 1 Hak)',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Colors.black54,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => MarketPromoPackagesSheet.show(
                          context,
                          marketId: widget.marketId,
                          store: store,
                          usedThisMonth: used,
                        ),
                        style: TextButton.styleFrom(
                          backgroundColor: const Color(0xFF5D3EBC),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                        ),
                        child: const Text('Hak Artır',
                            style: TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // Arama
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
            child: CupertinoSearchTextField(
              placeholder: 'Ürün adı, marka veya barkod ara...',
              onChanged: (v) => setState(() => _search = v.toLowerCase().trim()),
            ),
          ),

          // Kategori Filtresi
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              children: [
                _pill('Tümü', _catFilter == 'all',
                    () => setState(() => _catFilter = 'all')),
                ...kMarketCategories.map((c) => _pill(
                    '${c.emoji} ${c.name}',
                    _catFilter == c.id,
                    () => setState(() => _catFilter = c.id))),
              ],
            ),
          ),
          const SizedBox(height: 6),

          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('market_products')
                  .where('marketId', isEqualTo: widget.marketId)
                  .limit(400)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CupertinoActivityIndicator());
                }
                var list = snap.data!.docs
                    .map((d) => MarketProduct.fromDoc(d))
                    .toList();

                if (_catFilter != 'all') {
                  list = list.where((p) => p.categoryId == _catFilter).toList();
                }
                if (_search.isNotEmpty) {
                  list = list
                      .where((p) =>
                          p.name.toLowerCase().contains(_search) ||
                          p.brand.toLowerCase().contains(_search) ||
                          p.barcode.toLowerCase().contains(_search))
                      .toList();
                }
                list.sort((a, b) => a.name.compareTo(b.name));

                if (list.isEmpty) {
                  return const Center(
                    child: Text(
                      'Henüz ürün yok. Yukarıdan barkod okutarak veya manuel ekleyebilirsiniz.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final p = list[i];
                    final cat = findMarketCategory(p.categoryId);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: p.imageUrl.isNotEmpty
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.network(p.imageUrl,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, __, ___) =>
                                                Center(
                                                    child: Text(
                                                        cat?.emoji ?? '🛒',
                                                        style: const TextStyle(
                                                            fontSize: 26)))),
                                      )
                                    : Center(
                                        child: Text(cat?.emoji ?? '🛒',
                                            style:
                                                const TextStyle(fontSize: 26))),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(p.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5)),
                                    Text(
                                      '${cat?.name ?? ''} • ${p.subCategory} • ${p.formattedUnit}',
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.black54),
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Text(
                                          '${p.effectivePrice.toStringAsFixed(2)} ₺',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFF5D3EBC),
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: p.unlimitedStock
                                                ? Colors.green.shade50
                                                : (p.stockCount <= 5
                                                    ? Colors.red.shade50
                                                    : Colors.blue.shade50),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            p.unlimitedStock
                                                ? '∞ Sınırsız Stok'
                                                : 'Stok: ${p.stockCount}',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: p.unlimitedStock
                                                  ? Colors.green.shade700
                                                  : (p.stockCount <= 5
                                                      ? Colors.red.shade700
                                                      : Colors.blue.shade700),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              CupertinoSwitch(
                                value: p.isAvailable,
                                activeTrackColor: const Color(0xFF10B981),
                                onChanged: (v) {
                                  FirebaseFirestore.instance
                                      .collection('market_products')
                                      .doc(p.id)
                                      .update({'isAvailable': v});
                                },
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            children: [
                              if (!p.unlimitedStock) ...[
                                OutlinedButton(
                                  onPressed: () => _adjustStock(p, -1),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(34, 30),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                  ),
                                  child: const Text('-1'),
                                ),
                                const SizedBox(width: 4),
                                OutlinedButton(
                                  onPressed: () => _adjustStock(p, 5),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(34, 30),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8),
                                  ),
                                  child: const Text('+5'),
                                ),
                              ],
                              const Spacer(),
                              TextButton.icon(
                                onPressed: () => _openEditor(existing: p),
                                icon: const Icon(CupertinoIcons.pencil,
                                    size: 14),
                                label: const Text('Düzenle',
                                    style: TextStyle(fontSize: 12)),
                              ),
                              TextButton.icon(
                                onPressed: () => _deleteProduct(p),
                                style: TextButton.styleFrom(
                                    foregroundColor: Colors.red),
                                icon: const Icon(CupertinoIcons.trash, size: 14),
                                label: const Text('Sil',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF5D3EBC) : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
              color: active ? const Color(0xFF5D3EBC) : Colors.grey.shade300),
        ),
        child: Center(
          child: Text(label,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: active ? Colors.white : Colors.black87)),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// GELİŞMİŞ ÜRÜN EKLE / DÜZENLE PENCERESİ (BARKOD + AI + STOK + BİRİM + RESİM)
// ═════════════════════════════════════════════════════════════════════════════
class _MarketProductEditorSheet extends StatefulWidget {
  final String marketId;
  final MarketProduct? existing;
  final String? preScannedBarcode;

  const _MarketProductEditorSheet({
    required this.marketId,
    this.existing,
    this.preScannedBarcode,
  });

  @override
  State<_MarketProductEditorSheet> createState() =>
      _MarketProductEditorSheetState();
}

class _MarketProductEditorSheetState extends State<_MarketProductEditorSheet> {
  static const Color _brandPurple = Color(0xFF5D3EBC);

  final _nameCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _barcodeCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();
  final _unitQtyCtrl = TextEditingController(text: '1');
  final _stockCtrl = TextEditingController(text: '25');
  final _descCtrl = TextEditingController();
  final _imageUrlCtrl = TextEditingController();
  final _dealLabelCtrl = TextEditingController();

  String _categoryId = 'icecek';
  String _subCategory = 'Gazlı İçecekler';
  String _unitType = 'Adet';
  bool _unlimitedStock = true;
  bool _isAlcohol = false;
  bool _isFeatured = false;
  bool _isDeal = false;
  bool _lookingUp = false;
  bool _uploadingImage = false;
  bool _saving = false;
  String? _aiBadge;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameCtrl.text = e.name;
      _brandCtrl.text = e.brand;
      _barcodeCtrl.text = e.barcode;
      _priceCtrl.text = e.price.toStringAsFixed(2);
      if (e.discountPrice != null) {
        _discountCtrl.text = e.discountPrice!.toStringAsFixed(2);
      }
      _unitQtyCtrl.text = e.unitQuantity;
      _stockCtrl.text = e.stockCount.toString();
      _descCtrl.text = e.description;
      _imageUrlCtrl.text = e.imageUrl;
      _categoryId = findMarketCategory(e.categoryId)?.id ?? 'icecek';
      final subs = findMarketCategory(_categoryId)!.subCategories;
      _subCategory = subs.contains(e.subCategory) ? e.subCategory : subs.first;
      _unitType = kMarketUnits.contains(e.unitType) ? e.unitType : 'Adet';
      _unlimitedStock = e.unlimitedStock;
      _isAlcohol = e.isAlcohol;
      _isFeatured = e.isFeatured;
      _isDeal = e.isDeal;
      _dealLabelCtrl.text = e.dealLabel;
    } else if (widget.preScannedBarcode != null &&
        widget.preScannedBarcode!.isNotEmpty) {
      _barcodeCtrl.text = widget.preScannedBarcode!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _lookupBarcode(widget.preScannedBarcode!);
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _barcodeCtrl.dispose();
    _priceCtrl.dispose();
    _discountCtrl.dispose();
    _unitQtyCtrl.dispose();
    _stockCtrl.dispose();
    _descCtrl.dispose();
    _imageUrlCtrl.dispose();
    _dealLabelCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanWithCamera() async {
    final code = await MarketBarcodeScannerModal.show(context);
    if (code == null || code.isEmpty || !mounted) return;
    _barcodeCtrl.text = code;
    await _lookupBarcode(code);
  }

  Future<void> _lookupBarcode(String code) async {
    setState(() {
      _lookingUp = true;
      _aiBadge = null;
    });
    final res = await BarcodeAiService.instance.lookupBarcode(code);
    if (!mounted) return;
    setState(() {
      _lookingUp = false;
      if (res.name.isNotEmpty) _nameCtrl.text = res.name;
      if (res.brand.isNotEmpty) _brandCtrl.text = res.brand;
      if (res.imageUrl.isNotEmpty) _imageUrlCtrl.text = res.imageUrl;
      if (res.description.isNotEmpty) _descCtrl.text = res.description;
      final cat = findMarketCategory(res.categoryId);
      if (cat != null) {
        _categoryId = cat.id;
        _subCategory = cat.subCategories.contains(res.subCategory)
            ? res.subCategory
            : cat.subCategories.first;
      }
      if (kMarketUnits.contains(res.unitType)) _unitType = res.unitType;
      _unitQtyCtrl.text = res.unitQuantity;
      _isAlcohol = res.isAlcohol;
      _aiBadge = res.found
          ? '✨ ${res.source} ile ürün tanındı!'
          : 'ℹ️ Barkod okundu (${res.source}). Ürün adını manuel yazabilirsiniz.';
    });
  }

  void _autoClassifyWithAi() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final res = BarcodeAiService.instance.classifyProductByText(name);
    setState(() {
      final cat = findMarketCategory(res.categoryId);
      if (cat != null) {
        _categoryId = cat.id;
        _subCategory = cat.subCategories.contains(res.subCategory)
            ? res.subCategory
            : cat.subCategories.first;
      }
      if (kMarketUnits.contains(res.unitType)) _unitType = res.unitType;
      _unitQtyCtrl.text = res.unitQuantity;
      _isAlcohol = res.isAlcohol;
      if (_descCtrl.text.trim().isEmpty) _descCtrl.text = res.description;
      _aiBadge =
          '🤖 AI Kategoriledi: ${cat?.name ?? ''} • $_subCategory (${res.unitQuantity} ${shortUnitLabel(res.unitType)})';
    });
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1000,
        imageQuality: 82,
      );
      if (picked == null) return;
      setState(() => _uploadingImage = true);
      final fileName =
          '${widget.marketId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final ref = FirebaseStorage.instance
          .ref()
          .child('market_products/$fileName');
      await uploadPortalXFile(ref, picked);
      final url = await ref.getDownloadURL();
      if (!mounted) return;
      setState(() {
        _imageUrlCtrl.text = url;
        _uploadingImage = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _uploadingImage = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Resim yüklenemedi: $e'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final price =
        double.tryParse(_priceCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    if (name.isEmpty || price <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lütfen geçerli bir ürün adı ve fiyat girin.'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final discount =
        double.tryParse(_discountCtrl.text.trim().replaceAll(',', '.'));
    final stockCount = int.tryParse(_stockCtrl.text.trim()) ?? 0;

    setState(() => _saving = true);
    try {
      // 🔒 AYLIK FIRSAT & ÖNE ÇIKAN KOTA DENETİMİ (Ücretsiz 1, +3=250₺, +5=500₺)
      final wantsPromo = _isDeal || _isFeatured;
      MarketStore? currentStore;
      Set<String> usedPromoIds = <String>{};
      final monthKey = MarketStore.currentMonthKey();

      if (wantsPromo) {
        final mDoc = await FirebaseFirestore.instance
            .collection('markets')
            .doc(widget.marketId)
            .get();
        if (mDoc.exists) {
          currentStore = MarketStore.fromDoc(mDoc);
          usedPromoIds.addAll(currentStore.activeMonthUsedPromoIds);
        }
        final existingPromosSnap = await FirebaseFirestore.instance
            .collection('market_products')
            .where('marketId', isEqualTo: widget.marketId)
            .limit(300)
            .get();
        for (final pd in existingPromosSnap.docs) {
          final pm = pd.data();
          if (pm['isDeal'] == true || pm['isFeatured'] == true) {
            usedPromoIds.add(pd.id);
          }
        }

        final limit = currentStore?.monthlyPromoLimit ?? 1;
        final alreadyCounted = widget.existing != null &&
            usedPromoIds.contains(widget.existing!.id);
        if (!alreadyCounted && usedPromoIds.length >= limit) {
          if (mounted) {
            setState(() => _saving = false);
            await MarketPromoPackagesSheet.show(
              context,
              marketId: widget.marketId,
              store: currentStore,
              usedThisMonth: usedPromoIds.length,
              limitWarningText:
                  'Bu ayki Fırsat & Öne Çıkan ürün hakkınız doldu (${usedPromoIds.length}/$limit). Her markete aylık 1 hak ücretsizdir. Daha fazla ürün eklemek için 1+3 Hak (250 ₺/Ay) veya 1+5 Hak (500 ₺/Ay) paketini seçebilirsiniz.',
            );
          }
          return;
        }
      }

      final data = <String, dynamic>{
        'marketId': widget.marketId,
        'ownerId': widget.marketId,
        'sellerId': widget.marketId,
        'name': name,
        'brand': _brandCtrl.text.trim(),
        'barcode': _barcodeCtrl.text.trim(),
        'categoryId': _categoryId,
        'subCategory': _subCategory,
        'description': _descCtrl.text.trim(),
        'imageUrl': _imageUrlCtrl.text.trim(),
        'price': price,
        'discountPrice': (discount != null && discount > 0 && discount < price)
            ? discount
            : null,
        'unitType': _unitType,
        'unitQuantity':
            _unitQtyCtrl.text.trim().isEmpty ? '1' : _unitQtyCtrl.text.trim(),
        'unlimitedStock': _unlimitedStock,
        'stockCount': _unlimitedStock ? 9999 : stockCount,
        'isAvailable': true,
        'isAlcohol': _isAlcohol ||
            _subCategory.toLowerCase().contains('alkol'),
        'isFeatured': _isFeatured,
        'isDeal': _isDeal,
        'dealLabel': _dealLabelCtrl.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final col = FirebaseFirestore.instance.collection('market_products');
      late final String savedProductId;
      if (widget.existing != null) {
        savedProductId = widget.existing!.id;
        await col.doc(savedProductId).set(data, SetOptions(merge: true));
      } else {
        data['salesCount'] = 0;
        data['createdAt'] = FieldValue.serverTimestamp();
        final newDoc = await col.add(data);
        savedProductId = newDoc.id;
      }

      if (wantsPromo) {
        usedPromoIds.add(savedProductId);
        try {
          await FirebaseFirestore.instance
              .collection('markets')
              .doc(widget.marketId)
              .set({
            'promoMonthKey': monthKey,
            'monthlyUsedPromoProductIds': usedPromoIds.toList(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
      }

      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.existing != null
              ? 'Ürün güncellendi ✅'
              : 'Ürün eklendi ✅'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kaydedilemedi: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentCat = findMarketCategory(_categoryId) ?? kMarketCategories.first;

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.90,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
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
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              child: Row(
                children: [
                  Text(
                    widget.existing != null ? 'Ürünü Düzenle' : 'Yeni Market Ürünü',
                    style: GoogleFonts.inter(
                        fontWeight: FontWeight.w900, fontSize: 17),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: _lookingUp ? null : _scanWithCamera,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _brandPurple,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(CupertinoIcons.barcode_viewfinder,
                        size: 16),
                    label: const Text('Karekod Okut',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_lookingUp)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: LinearProgressIndicator(color: _brandPurple),
                    ),
                  if (_aiBadge != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3E8FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(_aiBadge!,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _brandPurple)),
                    ),

                  // Barkod Satırı
                  Row(
                    children: [
                      Expanded(
                        child: _tf(_barcodeCtrl, 'Barkod / Karekod (Opsiyonel)',
                            CupertinoIcons.barcode),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 52,
                        child: OutlinedButton(
                          onPressed: _lookingUp
                              ? null
                              : () => _lookupBarcode(_barcodeCtrl.text),
                          child: const Text('Tanı',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Ürün Adı + AI Otomatik Doldur
                  Row(
                    children: [
                      Expanded(
                        child: _tf(
                            _nameCtrl, 'Ürün Adı * (Örn: Sütaş Süt 1 L)', CupertinoIcons.tag),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _autoClassifyWithAi,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFFD300),
                            foregroundColor: _brandPurple,
                            elevation: 0,
                          ),
                          child: const Text('🤖 AI',
                              style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _tf(_brandCtrl, 'Marka (Örn: Sütaş, Ülker, Yerli)',
                      CupertinoIcons.star),
                  const SizedBox(height: 12),

                  // Kategori & Alt Kategori
                  DropdownButtonFormField<String>(
                    value: currentCat.id,
                    decoration: _dec('Ana Kategori'),
                    items: kMarketCategories
                        .map((c) => DropdownMenuItem(
                              value: c.id,
                              child: Text('${c.emoji} ${c.name}'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      final c = findMarketCategory(v)!;
                      setState(() {
                        _categoryId = c.id;
                        _subCategory = c.subCategories.first;
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: currentCat.subCategories.contains(_subCategory)
                        ? _subCategory
                        : currentCat.subCategories.first,
                    decoration: _dec('Alt Kategori'),
                    items: currentCat.subCategories
                        .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _subCategory = v;
                          _isAlcohol = v.toLowerCase().contains('alkol');
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),

                  // Fiyat & İndirimli Fiyat
                  Row(
                    children: [
                      Expanded(
                        child: _tf(_priceCtrl, 'Satış Fiyatı (₺) *',
                            Icons.currency_lira_rounded,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _tf(_discountCtrl, 'İndirimli Fiyat (Opsiyonel)',
                            CupertinoIcons.percent,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Ürün Cinsi / Birim (Kg, Adet, ml, Litre, Gram, Paket...) + Miktar
                  Text('ÜRÜN CİNSİ & MİKTARI (KG, ADET, ML, LİTRE...)',
                      style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.black54)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: _tf(_unitQtyCtrl, 'Miktar', Icons.numbers,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _unitType,
                          decoration: _dec('Birim / Cins'),
                          items: kMarketUnits
                              .map((u) =>
                                  DropdownMenuItem(value: u, child: Text(u)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _unitType = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Stok Yönetimi: Sınırsız vs Sayılı Stok
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Icon(CupertinoIcons.cube_box_fill,
                                color: _brandPurple, size: 18),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text('Sınırsız Stok (∞)',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5)),
                            ),
                            CupertinoSwitch(
                              value: _unlimitedStock,
                              activeTrackColor: const Color(0xFF10B981),
                              onChanged: (v) =>
                                  setState(() => _unlimitedStock = v),
                            ),
                          ],
                        ),
                        if (!_unlimitedStock) ...[
                          const SizedBox(height: 10),
                          _tf(_stockCtrl, 'Mevcut Stok Adedi',
                              CupertinoIcons.number_square,
                              keyboardType: TextInputType.number),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Ürün Resmi Yükleme (Galeri / Kamera / URL)
                  Text('ÜRÜN FOTOĞRAFI',
                      style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.black54)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (_imageUrlCtrl.text.trim().isNotEmpty)
                        Container(
                          width: 58,
                          height: 58,
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.network(_imageUrlCtrl.text.trim(),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const Icon(CupertinoIcons.photo)),
                          ),
                        ),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _uploadingImage
                                  ? null
                                  : () => _pickAndUploadImage(
                                      ImageSource.gallery),
                              icon: const Icon(CupertinoIcons.photo, size: 15),
                              label: Text(_uploadingImage
                                  ? 'Yükleniyor...'
                                  : 'Galeriden Seç'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _uploadingImage
                                  ? null
                                  : () =>
                                      _pickAndUploadImage(ImageSource.camera),
                              icon:
                                  const Icon(CupertinoIcons.camera, size: 15),
                              label: const Text('Fotoğraf Çek'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _tf(_imageUrlCtrl, 'Veya Görsel Linki (URL)',
                      CupertinoIcons.link),
                  const SizedBox(height: 10),
                  _tf(_descCtrl, 'Ürün Açıklaması', CupertinoIcons.doc_text,
                      maxLines: 2),
                  const SizedBox(height: 12),

                  // 🔥 Fırsat & Öne Çıkanlar Ayarları
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.orange.shade200),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Text('⚡', style: TextStyle(fontSize: 18)),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Market Fırsatlarında Göster',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13)),
                                  Text('Ana sayfa ve Market Fırsatları vitrininde çıkar',
                                      style: TextStyle(
                                          fontSize: 10.5,
                                          color: Colors.black54)),
                                ],
                              ),
                            ),
                            CupertinoSwitch(
                              value: _isDeal,
                              activeTrackColor: Colors.deepOrange,
                              onChanged: (v) => setState(() => _isDeal = v),
                            ),
                          ],
                        ),
                        if (_isDeal) ...[
                          const SizedBox(height: 8),
                          _tf(
                            _dealLabelCtrl,
                            'Fırsat Etiketi (Örn: Günün Fırsatı, Süper İndirim)',
                            CupertinoIcons.flame_fill,
                          ),
                        ],
                        const Divider(height: 16),
                        Row(
                          children: [
                            const Text('🌟', style: TextStyle(fontSize: 18)),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text('Öne Çıkan Ürün Olarak İşaretle',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13)),
                            ),
                            CupertinoSwitch(
                              value: _isFeatured,
                              activeTrackColor: _brandPurple,
                              onChanged: (v) => setState(() => _isFeatured = v),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _brandPurple,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _saving
                          ? const CupertinoActivityIndicator(
                              color: Colors.white)
                          : const Icon(CupertinoIcons.checkmark_alt_circle_fill),
                      label: Text(
                        _saving ? 'Kaydediliyor...' : 'Ürünü Kaydet',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900, fontSize: 15),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
      );

  Widget _tf(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 17, color: _brandPurple),
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// TAB 3: MARKET AYARLARI, ÖDEME YÖNTEMLERİ & IBAN BİLGİLERİ
// ═════════════════════════════════════════════════════════════════════════════
class _SellerSettingsTab extends StatefulWidget {
  final String marketId;
  const _SellerSettingsTab({required this.marketId});

  @override
  State<_SellerSettingsTab> createState() => _SellerSettingsTabState();
}

class _SellerSettingsTabState extends State<_SellerSettingsTab> {
  static const Color _brandPurple = Color(0xFF5D3EBC);

  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _minOrderCtrl = TextEditingController(text: '100');
  final _deliveryFeeCtrl = TextEditingController(text: '15');
  final _freeOverCtrl = TextEditingController(text: '400');
  final _timeMinCtrl = TextEditingController(text: '15');
  final _timeMaxCtrl = TextEditingController(text: '30');
  final _hoursCtrl = TextEditingController(text: '08:00 - 23:30');
  final _ibanCtrl = TextEditingController();
  final _ibanHolderCtrl = TextEditingController();

  bool _isOpen = true;
  bool _acceptCash = true;
  bool _acceptCard = true;
  bool _acceptIban = false;
  String _bankName = kTurkishBanks.first;
  String _logoUrl = '';
  String _coverUrl = '';
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final doc = await FirebaseFirestore.instance
        .collection('markets')
        .doc(widget.marketId)
        .get();
    if (!mounted) return;
    if (doc.exists) {
      final s = MarketStore.fromDoc(doc);
      _nameCtrl.text = s.name;
      _descCtrl.text = s.description;
      _phoneCtrl.text = s.phone;
      _addressCtrl.text = s.address;
      _minOrderCtrl.text = s.minOrderAmount.toInt().toString();
      _deliveryFeeCtrl.text = s.deliveryFee.toInt().toString();
      _freeOverCtrl.text = s.freeDeliveryOver.toInt().toString();
      _timeMinCtrl.text = s.deliveryTimeMin.toString();
      _timeMaxCtrl.text = s.deliveryTimeMax.toString();
      _hoursCtrl.text = s.workingHours;
      _ibanCtrl.text = s.ibanNumber;
      _ibanHolderCtrl.text = s.ibanHolderName;
      _isOpen = s.isOpen;
      _acceptCash = s.acceptCash;
      _acceptCard = s.acceptCard;
      _acceptIban = s.acceptIban;
      _bankName =
          kTurkishBanks.contains(s.bankName) ? s.bankName : kTurkishBanks.first;
      _logoUrl = s.logoUrl;
      _coverUrl = s.coverUrl;
    }
    setState(() => _loaded = true);
  }

  Future<void> _uploadPhoto(bool isLogo) async {
    try {
      final picked = await ImagePicker()
          .pickImage(source: ImageSource.gallery, maxWidth: 1200, imageQuality: 84);
      if (picked == null) return;
      final folder = isLogo ? 'market_logos' : 'market_covers';
      final ref = FirebaseStorage.instance
          .ref()
          .child('$folder/${widget.marketId}_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await uploadPortalXFile(ref, picked);
      final url = await ref.getDownloadURL();
      if (!mounted) return;
      setState(() {
        if (isLogo) {
          _logoUrl = url;
        } else {
          _coverUrl = url;
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Yükleme hatası: $e')));
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance
          .collection('markets')
          .doc(widget.marketId)
          .set({
        'ownerId': widget.marketId,
        'name': _nameCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'logoUrl': _logoUrl,
        'coverUrl': _coverUrl,
        'isOpen': _isOpen,
        'minOrderAmount': double.tryParse(_minOrderCtrl.text.trim()) ?? 100,
        'deliveryFee': double.tryParse(_deliveryFeeCtrl.text.trim()) ?? 15,
        'freeDeliveryOver': double.tryParse(_freeOverCtrl.text.trim()) ?? 400,
        'deliveryTimeMin': int.tryParse(_timeMinCtrl.text.trim()) ?? 15,
        'deliveryTimeMax': int.tryParse(_timeMaxCtrl.text.trim()) ?? 30,
        'workingHours': _hoursCtrl.text.trim(),
        'acceptCash': _acceptCash,
        'acceptCard': _acceptCard,
        'acceptIban': _acceptIban,
        'bankName': _bankName,
        'ibanHolderName': _ibanHolderCtrl.text.trim(),
        'ibanNumber': _ibanCtrl.text.trim().toUpperCase(),
        'status': 'active',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Market ve IBAN ayarları kaydedildi ✅'),
            backgroundColor: Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Hata: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _minOrderCtrl.dispose();
    _deliveryFeeCtrl.dispose();
    _freeOverCtrl.dispose();
    _timeMinCtrl.dispose();
    _timeMaxCtrl.dispose();
    _hoursCtrl.dispose();
    _ibanCtrl.dispose();
    _ibanHolderCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CupertinoActivityIndicator());

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // Market Açık / Kapalı Kartı
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _isOpen ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: _isOpen ? Colors.green.shade200 : Colors.red.shade200),
          ),
          child: Row(
            children: [
              Icon(
                _isOpen
                    ? CupertinoIcons.checkmark_seal_fill
                    : CupertinoIcons.moon_fill,
                color: _isOpen ? Colors.green : Colors.red,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isOpen ? 'Market Şu An AÇIK' : 'Market Şu An KAPALI',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: _isOpen
                            ? Colors.green.shade800
                            : Colors.red.shade800,
                      ),
                    ),
                    const Text('Sipariş alımını tek dokunuşla açıp kapatabilirsiniz.',
                        style: TextStyle(fontSize: 11, color: Colors.black54)),
                  ],
                ),
              ),
              CupertinoSwitch(
                value: _isOpen,
                activeTrackColor: const Color(0xFF10B981),
                onChanged: (v) => setState(() => _isOpen = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 🏦 Ödeme & IBAN Ayarları
        _card(
          title: '💳 Ödeme Yöntemleri & IBAN Ayarları',
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('💵 Kapıda Nakit Ödeme',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                value: _acceptCash,
                activeColor: _brandPurple,
                onChanged: (v) => setState(() => _acceptCash = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('💳 Kapıda Kredi / Banka Kartı',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                value: _acceptCard,
                activeColor: _brandPurple,
                onChanged: (v) => setState(() => _acceptCard = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('🏦 IBAN / Havale ile Ödeme',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: const Text(
                  'Alıcı IBAN seçtiğinde aşağıdaki bilgiler ve sipariş kodu görünür',
                  style: TextStyle(fontSize: 11),
                ),
                value: _acceptIban,
                activeColor: _brandPurple,
                onChanged: (v) => setState(() => _acceptIban = v),
              ),
              if (_acceptIban) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: _bankName,
                  decoration: InputDecoration(
                    labelText: 'Banka Adı',
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  items: kTurkishBanks
                      .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _bankName = v);
                  },
                ),
                const SizedBox(height: 10),
                _tf(_ibanHolderCtrl, 'IBAN Hesap Sahibi Ad Soyad',
                    CupertinoIcons.person_fill),
                const SizedBox(height: 10),
                _tf(_ibanCtrl, 'IBAN Numarası (TR00 0000 ...)',
                    Icons.account_balance_rounded),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Mağaza Bilgileri
        _card(
          title: '🏪 Market Profili & Teslimat',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _uploadPhoto(true),
                      icon: const Icon(CupertinoIcons.photo, size: 15),
                      label: Text(_logoUrl.isEmpty ? 'Logo Yükle' : 'Logo Değiştir'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _uploadPhoto(false),
                      icon: const Icon(CupertinoIcons.photo_on_rectangle,
                          size: 15),
                      label: Text(
                          _coverUrl.isEmpty ? 'Kapak Yükle' : 'Kapak Değiştir'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _tf(_nameCtrl, 'Market Adı', Icons.storefront_rounded),
              const SizedBox(height: 10),
              _tf(_descCtrl, 'Kısa Slogan / Açıklama', CupertinoIcons.text_quote),
              const SizedBox(height: 10),
              _tf(_phoneCtrl, 'Telefon Numarası', CupertinoIcons.phone),
              const SizedBox(height: 10),
              _tf(_addressCtrl, 'Adres', CupertinoIcons.location),
              const SizedBox(height: 10),
              _tf(_hoursCtrl, 'Çalışma Saatleri (Örn: 08:00 - 23:30)',
                  CupertinoIcons.clock),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                      child: _tf(_minOrderCtrl, 'Min. Sepet (₺)',
                          CupertinoIcons.bag,
                          number: true)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _tf(_deliveryFeeCtrl, 'Teslimat Ücreti (₺)',
                          Icons.delivery_dining,
                          number: true)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                      child: _tf(_freeOverCtrl, 'Ücretsiz Teslimat Alt Limit (₺)',
                          CupertinoIcons.gift,
                          number: true)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _tf(_timeMinCtrl, 'Min Süre (dk)',
                          CupertinoIcons.timer,
                          number: true)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _tf(_timeMaxCtrl, 'Max Süre (dk)',
                          CupertinoIcons.timer_fill,
                          number: true)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            onPressed: _saving ? null : _save,
            style: ElevatedButton.styleFrom(
              backgroundColor: _brandPurple,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            icon: _saving
                ? const CupertinoActivityIndicator(color: Colors.white)
                : const Icon(CupertinoIcons.floppy_disk),
            label: Text(
              _saving ? 'Kaydediliyor...' : 'Tüm Ayarları Kaydet',
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
            ),
          ),
        ),
        const SizedBox(height: 40),
      ],
    );
  }

  Widget _card({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900, fontSize: 14)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _tf(TextEditingController ctrl, String label, IconData icon,
      {bool number = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: number ? TextInputType.number : null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 17, color: _brandPurple),
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// TAB 4: ÖZET, KURYE YÖNETİMİ & HIZLI BAŞLANGIÇ KATALOĞU
// ═════════════════════════════════════════════════════════════════════════════
class _SellerSummaryTab extends StatelessWidget {
  final String marketId;
  const _SellerSummaryTab({required this.marketId});

  Future<void> _seedSampleCatalog(BuildContext context) async {
    final samples = [
      {
        'name': 'Coca-Cola Orijinal Tat 1 L',
        'brand': 'Coca-Cola',
        'barcode': '5449000054227',
        'categoryId': 'icecek',
        'subCategory': 'Gazlı İçecekler',
        'price': 45.0,
        'discountPrice': 39.90,
        'unitType': 'Litre (L)',
        'unitQuantity': '1',
        'unlimitedStock': true,
        'stockCount': 9999,
      },
      {
        'name': 'Erikli Doğal Kaynak Suyu 1.5 L',
        'brand': 'Erikli',
        'barcode': '8690572001011',
        'categoryId': 'icecek',
        'subCategory': 'Su & Maden Suyu',
        'price': 18.0,
        'unitType': 'Litre (L)',
        'unitQuantity': '1.5',
        'unlimitedStock': true,
        'stockCount': 9999,
      },
      {
        'name': 'Taze Çengelköy Salatalık',
        'brand': 'Pazarcık Manav',
        'barcode': '',
        'categoryId': 'manav',
        'subCategory': 'Taze Sebze',
        'price': 34.90,
        'unitType': 'Kg',
        'unitQuantity': '1',
        'unlimitedStock': false,
        'stockCount': 40,
      },
      {
        'name': 'Taze Salkım Domates',
        'brand': 'Pazarcık Manav',
        'barcode': '',
        'categoryId': 'manav',
        'subCategory': 'Taze Sebze',
        'price': 42.50,
        'discountPrice': 37.90,
        'unitType': 'Kg',
        'unitQuantity': '1',
        'unlimitedStock': false,
        'stockCount': 35,
      },
      {
        'name': 'Yerli Kırmızı Elma',
        'brand': 'Pazarcık Manav',
        'barcode': '',
        'categoryId': 'manav',
        'subCategory': 'Taze Meyve',
        'price': 39.90,
        'unitType': 'Kg',
        'unitQuantity': '1',
        'unlimitedStock': false,
        'stockCount': 50,
      },
      {
        'name': 'Sütaş Tam Yağlı Süt 1 L',
        'brand': 'Sütaş',
        'barcode': '8690530010109',
        'categoryId': 'kahvaltilik',
        'subCategory': 'Süt & Yoğurt',
        'price': 44.50,
        'unitType': 'Litre (L)',
        'unitQuantity': '1',
        'unlimitedStock': true,
        'stockCount': 9999,
      },
      {
        'name': 'Tam Yağlı Beyaz Peynir 500 g',
        'brand': 'Sütaş',
        'barcode': '',
        'categoryId': 'kahvaltilik',
        'subCategory': 'Peynir Çeşitleri',
        'price': 149.90,
        'discountPrice': 129.90,
        'unitType': 'Gram (g)',
        'unitQuantity': '500',
        'unlimitedStock': false,
        'stockCount': 20,
      },
      {
        'name': 'Doğal Siyah Gemlik Zeytini 500 g',
        'brand': 'Marmarabirlik',
        'barcode': '',
        'categoryId': 'kahvaltilik',
        'subCategory': 'Zeytin Çeşitleri',
        'price': 135.0,
        'unitType': 'Gram (g)',
        'unitQuantity': '500',
        'unlimitedStock': true,
        'stockCount': 9999,
      },
      {
        'name': 'Taze Köy Yumurtası 15\'li',
        'brand': 'Çiftlik',
        'barcode': '',
        'categoryId': 'kahvaltilik',
        'subCategory': 'Yumurta',
        'price': 95.0,
        'unitType': 'Paket',
        'unitQuantity': '15',
        'unlimitedStock': false,
        'stockCount': 18,
      },
      {
        'name': 'Taze Somun Ekmek 210 g',
        'brand': 'Taş Fırın',
        'barcode': '',
        'categoryId': 'firin',
        'subCategory': 'Ekmek Çeşitleri',
        'price': 12.50,
        'unitType': 'Adet',
        'unitQuantity': '1',
        'unlimitedStock': true,
        'stockCount': 9999,
      },
      {
        'name': 'Filiz Burgu Makarna 500 g',
        'brand': 'Filiz',
        'barcode': '8690541000250',
        'categoryId': 'temel_gida',
        'subCategory': 'Makarna & Erişte',
        'price': 24.90,
        'unitType': 'Gram (g)',
        'unitQuantity': '500',
        'unlimitedStock': true,
        'stockCount': 9999,
      },
      {
        'name': 'Ülker Çikolatalı Gofret 36 g',
        'brand': 'Ülker',
        'barcode': '8690504019503',
        'categoryId': 'atistirmalik',
        'subCategory': 'Çikolata & Gofret',
        'price': 14.50,
        'unitType': 'Gram (g)',
        'unitQuantity': '36',
        'unlimitedStock': true,
        'stockCount': 9999,
      },
    ];

    final batch = FirebaseFirestore.instance.batch();
    final col = FirebaseFirestore.instance.collection('market_products');
    String? firstPromoId;
    for (int i = 0; i < samples.length; i++) {
      final s = samples[i];
      final isFirstPromo = i == 0;
      final docRef = col.doc();
      if (isFirstPromo) firstPromoId = docRef.id;
      batch.set(docRef, {
        ...s,
        'marketId': marketId,
        'ownerId': marketId,
        'sellerId': marketId,
        'description': 'Taze ve özenle seçilmiş market ürünü.',
        'imageUrl': '',
        'isAvailable': true,
        'isAlcohol': false,
        'isFeatured': isFirstPromo,
        'isDeal': isFirstPromo,
        'dealLabel': isFirstPromo ? 'Günün Fırsatı' : '',
        'salesCount': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    if (firstPromoId != null) {
      await FirebaseFirestore.instance.collection('markets').doc(marketId).set({
        'promoMonthKey': MarketStore.currentMonthKey(),
        'monthlyUsedPromoProductIds': FieldValue.arrayUnion([firstPromoId]),
      }, SetOptions(merge: true));
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✨ 12 örnek market ürünü kataloğunuza eklendi!'),
          backgroundColor: Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('orders')
              .where('sellerId', isEqualTo: marketId)
              .snapshots(),
          builder: (context, orderSnap) {
            final orders = (orderSnap.data?.docs ?? []).where((d) {
              final m = d.data() as Map<String, dynamic>;
              return m['orderType'] == 'market';
            }).toList();
            final totalRev = orders.fold<double>(0, (s, d) {
              final m = d.data() as Map<String, dynamic>;
              if ((m['status'] ?? '').toString().contains('İptal')) return s;
              return s + ((m['totalAmount'] ?? 0) as num).toDouble();
            });
            final activeCount = orders.where((d) {
              final st = ((d.data() as Map<String, dynamic>)['status'] ?? '')
                  .toString();
              return st != 'Teslim Edildi' && !st.contains('İptal');
            }).length;

            return Row(
              children: [
                Expanded(
                  child: _statBox(
                    'Toplam Ciro',
                    '${totalRev.toStringAsFixed(0)} ₺',
                    const Color(0xFF10B981),
                    Icons.payments_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _statBox(
                    'Aktif Sipariş',
                    '$activeCount',
                    const Color(0xFF5D3EBC),
                    CupertinoIcons.cube_box_fill,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        ListTile(
          tileColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          leading: const CircleAvatar(
            backgroundColor: Color(0xFFEDE9FE),
            child:
                Icon(Icons.delivery_dining_rounded, color: Color(0xFF5D3EBC)),
          ),
          title: const Text('Kuryelerimi Yönet',
              style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: const Text(
              'Canlı konum takipli market kuryesi ekleyin veya düzenleyin'),
          trailing: const Icon(CupertinoIcons.chevron_right),
          onTap: () => Navigator.push(
            context,
            CupertinoPageRoute(builder: (_) => const ManageCouriersScreen()),
          ),
        ),
        const SizedBox(height: 12),
        ListTile(
          tileColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          leading: const CircleAvatar(
            backgroundColor: Color(0xFFECFDF5),
            child: Icon(Icons.auto_awesome_rounded, color: Color(0xFF10B981)),
          ),
          title: const Text('Hızlı Başlangıç Kataloğu Yükle (12 Ürün)',
              style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: const Text(
              'İçecek, Manav, Kahvaltılık ve Temel Gıda örnek ürünlerini tek tıkla ekleyin'),
          trailing: const Icon(CupertinoIcons.plus_circle_fill,
              color: Color(0xFF10B981)),
          onTap: () => _seedSampleCatalog(context),
        ),
      ],
    );
  }

  Widget _statBox(String label, String val, Color c, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c, size: 22),
          const SizedBox(height: 8),
          Text(val,
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w900, color: c)),
          Text(label,
              style: const TextStyle(
                  fontSize: 11.5,
                  color: Colors.black54,
                  fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
