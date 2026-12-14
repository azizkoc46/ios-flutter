// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pazarcik_portal/esnaf_sistemi/lib/views/main/customer/widgets/live_courier_map_card.dart';
import '../widgets/market_review_sheet.dart';

/// Canlı Market Sipariş Takibi, Dinamik Sıra Sistemi & Canlı Kurye Haritası
///
/// - Kişiye özel Sipariş Numarası (`MKT-XXXX`)
/// - Gerçek zamanlı Sıra Sistemi: Önünüzdeki aktif market siparişlerini canlı hesaplar
///   ("Sipariş Sıranız: 1." veya "Sipariş Sıranız: 2. — Önünüzde 1 sipariş var")
/// - 5 aşamalı durum çizelgesi + Canlı Kurye Harita Takibi (`LiveCourierMapCard`)
/// - IBAN ile ödemede banka / IBAN / açıklama kodu kartı
class MarketOrderTrackingScreen extends StatelessWidget {
  final String orderId;

  const MarketOrderTrackingScreen({super.key, required this.orderId});

  static const Color _brandPurple = Color(0xFF5D3EBC);
  static const Color _accentYellow = Color(0xFFFFD300);

  static const _stages = [
    ('Sipariş Alındı', 'Market siparişinizi görüyor'),
    ('Onaylandı', 'Siparişiniz onaylandı, sıraya alındı'),
    ('Hazırlanıyor', 'Ürünleriniz özenle poşetleniyor 🛍️'),
    ('Kurye Yolda', 'Kuryemiz adresinize geliyor 🛵'),
    ('Teslim Edildi', 'İyi alışverişler dileriz! 🎉'),
  ];

  int _stageIndex(String status) {
    if (status.contains('Onaylandı') && !status.contains('Bekliyor')) return 1;
    if (status.contains('Hazırlanıyor')) return 2;
    if (status.contains('Yolda') || status.contains('Kapıda')) return 3;
    if (status.contains('Teslim')) return 4;
    return 0;
  }

  DateTime _orderTime(Map<String, dynamic> d) {
    final t = d['orderDate'] ?? d['createdAt'];
    if (t is Timestamp) return t.toDate();
    return DateTime.now();
  }

  Future<void> _cancelOrder(BuildContext context) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Siparişi İptal Et'),
        content:
            const Text('Bu market siparişini iptal etmek istediğinize emin misiniz?'),
        actions: [
          CupertinoDialogAction(
            child: const Text('Vazgeç'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('İptal Et'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await FirebaseFirestore.instance.collection('orders').doc(orderId).update({
      'status': 'İptal Edildi',
      'cancelledBy': 'customer',
      'lastUpdate': FieldValue.serverTimestamp(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        title: const Text('Market Sipariş Takibi',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0.5,
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('orders')
            .doc(orderId)
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData || !snap.data!.exists) {
            return const Center(child: CupertinoActivityIndicator(radius: 14));
          }
          final data = snap.data!.data() as Map<String, dynamic>;
          final status = (data['status'] ?? 'Onay Bekliyor').toString();
          final orderNumber =
              (data['orderNumber'] ?? orderId.substring(0, 6)).toString();
          final sellerId = (data['sellerId'] ?? '').toString();
          final storeName = (data['storeName'] ?? 'Market').toString();
          final storePhone = (data['storePhone'] ?? '').toString();
          final paymentMethod = (data['paymentMethod'] ?? '').toString();
          final ibanInfo = data['ibanInfo'] as Map<String, dynamic>?;
          final items = (data['items'] as List?) ?? [];
          final total =
              ((data['totalAmount'] ?? data['totalPrice'] ?? 0) as num)
                  .toDouble();
          final deliveryAddress = (data['deliveryAddress'] ?? '').toString();
          final stage = _stageIndex(status);
          final isCancelled = status.contains('İptal');
          final isFinished = stage == 4 || isCancelled;
          final isReviewed = data['isReviewed'] == true;
          final marketId =
              (data['marketId'] ?? data['sellerId'] ?? '').toString();
          final myTime = _orderTime(data);

          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // ── Hero Kart: Özel Sipariş Kodu & Durum ──
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isCancelled
                        ? [Colors.red.shade600, Colors.red.shade400]
                        : (stage == 4
                            ? [const Color(0xFF059669), const Color(0xFF10B981)]
                            : [_brandPurple, const Color(0xFF7C3AED)]),
                  ),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: _accentYellow,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'SİPARİŞ NO: #$orderNumber',
                            style: const TextStyle(
                              color: _brandPurple,
                              fontWeight: FontWeight.w900,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (storePhone.isNotEmpty)
                          GestureDetector(
                            onTap: () async {
                              final uri = Uri.parse(
                                  'tel:${storePhone.replaceAll(' ', '')}');
                              if (await canLaunchUrl(uri)) {
                                await launchUrl(uri);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(CupertinoIcons.phone_fill,
                                      color: Colors.white, size: 13),
                                  SizedBox(width: 4),
                                  Text('Marketi Ara',
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      status,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 22,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$storeName • $paymentMethod',
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // ── 🔢 CANLI SİPARİŞ SIRASI KARTI ──
              if (!isFinished && sellerId.isNotEmpty)
                StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('orders')
                      .where('sellerId', isEqualTo: sellerId)
                      .limit(60)
                      .snapshots(),
                  builder: (context, qSnap) {
                    int ahead = 0;
                    if (qSnap.hasData) {
                      for (final doc in qSnap.data!.docs) {
                        if (doc.id == orderId) continue;
                        final m = doc.data() as Map<String, dynamic>;
                        if (m['orderType'] != 'market') continue;
                        final st = (m['status'] ?? '').toString();
                        final active = st == 'Onay Bekliyor' ||
                            st == 'Sipariş Onaylandı' ||
                            st == 'Hazırlanıyor';
                        if (!active) continue;
                        final t = _orderTime(m);
                        if (t.isBefore(myTime)) ahead++;
                      }
                    }
                    final myPos = stage >= 3 ? 0 : ahead + 1;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: _brandPurple.withOpacity(0.25), width: 1.4),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: _brandPurple.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Center(
                              child: Text(
                                myPos == 0 ? '🛵' : '$myPos.',
                                style: TextStyle(
                                  fontSize: myPos == 0 ? 24 : 22,
                                  fontWeight: FontWeight.w900,
                                  color: _brandPurple,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  myPos == 0
                                      ? 'Siparişiniz Yola Çıktı!'
                                      : 'Canlı Sipariş Sıranız: $myPos.',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  myPos == 0
                                      ? 'Kurye haritasından canlı konumunu takip edebilirsiniz.'
                                      : (ahead == 0
                                          ? 'Sıra sizde! Market şu an sizin siparişinizle ilgileniyor.'
                                          : 'Önünüzde $ahead sipariş hazırlanıyor. Sıra ilerledikçe buradan anlık güncellenir.'),
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.black54,
                                      height: 1.3),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

              // ── 🛵 CANLI KURYE HARİTA TAKİBİ (Yemek Sistemiyle Birebir Entegre) ──
              if (status == 'Yolda' && data['courierLocation'] != null) ...[
                LiveCourierMapCard(orderData: data),
                const SizedBox(height: 12),
              ],

              // ── ⭐ TESLİM SONRASI TEK SEFERLİK DEĞERLENDİRME KARTI ──
              if (stage == 4 && !isCancelled && marketId.isNotEmpty) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isReviewed
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isReviewed
                          ? Colors.green.shade200
                          : Colors.amber.shade300,
                    ),
                  ),
                  child: isReviewed
                      ? Row(
                          children: [
                            const Icon(CupertinoIcons.checkmark_seal_fill,
                                color: Color(0xFF10B981), size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Bu sipariş için değerlendirmenizi yaptınız (${data['reviewRating'] ?? 5} ⭐). Teşekkürler!',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                    color: Color(0xFF065F46)),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.star_rounded,
                                    color: Colors.amber, size: 22),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Alışverişiniz Nasıldı? Marketi Puanlayın',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 14,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'İsminizi gizleyerek veya baş harflerinizle tek seferlik yorum yapabilirsiniz. Teslimattan 1 saat sonra da hatırlatma bildirimi gönderilir.',
                              style: TextStyle(
                                  fontSize: 11.5, color: Color(0xFF78350F)),
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () => MarketReviewSheet.show(
                                  context,
                                  orderId: orderId,
                                  marketId: marketId,
                                  marketName: storeName,
                                  orderNumber: orderNumber,
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _brandPurple,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.rate_review_rounded,
                                    size: 17),
                                label: const Text(
                                  '⭐ Markete Yorum Yap & Puanla',
                                  style: TextStyle(fontWeight: FontWeight.w900),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ],

              // ── 🏦 IBAN ÖDEME KARTI ──
              if (paymentMethod == 'IBAN / Havale' && ibanInfo != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '🏦 IBAN / Havale Bilgileri',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF92400E),
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${ibanInfo['bankName'] ?? ''} • ${ibanInfo['accountHolder'] ?? ''}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              (ibanInfo['iban'] ?? '').toString(),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 13),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(
                                  text: (ibanInfo['iban'] ?? '').toString()));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('IBAN kopyalandı 📋')),
                              );
                            },
                            icon: const Icon(CupertinoIcons.doc_on_doc, size: 14),
                            label: const Text('Kopyala'),
                          ),
                        ],
                      ),
                      Text(
                        'Açıklama Kodu: #$orderNumber',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: _brandPurple,
                            fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],

              // ── 5 Aşamalı İlerleme Çizelgesi ──
              if (!isCancelled)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    children: List.generate(_stages.length, (i) {
                      final done = i <= stage;
                      final current = i == stage;
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Column(
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: done
                                      ? (current
                                          ? _brandPurple
                                          : const Color(0xFF10B981))
                                      : Colors.grey.shade200,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  done
                                      ? CupertinoIcons.checkmark
                                      : CupertinoIcons.circle,
                                  color: done ? Colors.white : Colors.black26,
                                  size: 13,
                                ),
                              ),
                              if (i < _stages.length - 1)
                                Container(
                                  width: 2,
                                  height: 28,
                                  color: i < stage
                                      ? const Color(0xFF10B981)
                                      : Colors.grey.shade200,
                                ),
                            ],
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 2, bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _stages[i].$1,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: done
                                          ? Colors.black87
                                          : Colors.black38,
                                    ),
                                  ),
                                  Text(
                                    _stages[i].$2,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: done
                                          ? Colors.black54
                                          : Colors.black26,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                ),

              const SizedBox(height: 12),

              // ── Sipariş Detayları ──
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sipariş Özeti',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w900, fontSize: 14)),
                    const SizedBox(height: 8),
                    ...items.map((raw) {
                      final it = raw as Map<String, dynamic>;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Text('${it['quantity'] ?? 1}x ',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    color: _brandPurple)),
                            Expanded(
                              child: Text(
                                '${it['name'] ?? ''} (${it['unitLabel'] ?? ''})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 12.5),
                              ),
                            ),
                            Text(
                              '${((it['totalPrice'] ?? 0) as num).toStringAsFixed(2)} ₺',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 12.5),
                            ),
                          ],
                        ),
                      );
                    }),
                    const Divider(height: 18),
                    Row(
                      children: [
                        const Text('Toplam Tutar',
                            style: TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 14)),
                        const Spacer(),
                        Text(
                          '${total.toStringAsFixed(2)} ₺',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              color: _brandPurple,
                              fontSize: 16),
                        ),
                      ],
                    ),
                    if (deliveryAddress.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        '📍 Adres: $deliveryAddress',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ],
                ),
              ),

              if (status == 'Onay Bekliyor') ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _cancelOrder(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: BorderSide(color: Colors.red.shade300),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(CupertinoIcons.xmark_circle),
                    label: const Text('Siparişi İptal Et',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
              const SizedBox(height: 30),
            ],
          );
        },
      ),
    );
  }
}
