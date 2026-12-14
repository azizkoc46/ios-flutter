// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pazarcik_portal/market_sistemi/models/market_models.dart';
import 'package:pazarcik_portal/market_sistemi/views/market_seller_dashboard.dart';

/// Yönetici Paneli — Online Marketler Yönetim Sekmesi
class AdminMarketsTab extends StatefulWidget {
  const AdminMarketsTab({super.key});

  @override
  State<AdminMarketsTab> createState() => _AdminMarketsTabState();
}

class _AdminMarketsTabState extends State<AdminMarketsTab> {
  static const Color _brandPurple = Color(0xFF5D3EBC);
  String _search = '';
  bool _cleaningOrphans = false;

  @override
  void initState() {
    super.initState();
    _cleanupOrphanedMarketProducts(silent: true);
  }

  /// Silinmiş marketlerden geride kalan yetim `market_products` kayıtlarını temizler.
  Future<void> _cleanupOrphanedMarketProducts({bool silent = false}) async {
    if (_cleaningOrphans) return;
    if (!silent && mounted) setState(() => _cleaningOrphans = true);
    try {
      final marketsSnap =
          await FirebaseFirestore.instance.collection('markets').get();
      final validMarketIds = marketsSnap.docs.map((d) => d.id).toSet();
      final validOwnerIds = marketsSnap.docs
          .map((d) => (d.data()['ownerId'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet();

      final productsSnap =
          await FirebaseFirestore.instance.collection('market_products').get();
      final orphanRefs = <DocumentReference>[];
      for (final pDoc in productsSnap.docs) {
        final d = pDoc.data();
        final mid = (d['marketId'] ?? '').toString();
        final oid = (d['ownerId'] ?? '').toString();
        final exists = (mid.isNotEmpty && validMarketIds.contains(mid)) ||
            (oid.isNotEmpty &&
                (validMarketIds.contains(oid) || validOwnerIds.contains(oid)));
        if (!exists) {
          orphanRefs.add(pDoc.reference);
        }
      }

      for (int i = 0; i < orphanRefs.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final ref in orphanRefs.skip(i).take(400)) {
          batch.delete(ref);
        }
        await batch.commit();
      }

      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(orphanRefs.isEmpty
                ? '✅ Silinmiş marketlere ait artık ürün bulunmadı.'
                : '🧹 ${orphanRefs.length} adet silinmiş market ürünü tamamen temizlendi!'),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Temizleme hatası: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (!silent && mounted) setState(() => _cleaningOrphans = false);
    }
  }

  Future<void> _togglePauseMarket(MarketStore store) async {
    final willPause = store.status == 'active';
    final nextStatus = willPause ? 'paused' : 'active';
    try {
      await FirebaseFirestore.instance
          .collection('markets')
          .doc(store.id)
          .set({
        'status': nextStatus,
        if (willPause) 'isOpen': false,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Tüm ürünlerine anında yansıt
      final prods = await FirebaseFirestore.instance
          .collection('market_products')
          .where('marketId', isEqualTo: store.id)
          .get();
      for (int i = 0; i < prods.docs.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final doc in prods.docs.skip(i).take(400)) {
          batch.update(doc.reference, {
            'marketActive': !willPause,
            if (willPause) 'marketOpen': false,
          });
        }
        await batch.commit();
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(willPause
                ? '⏸️ "${store.name}" ve ${prods.docs.length} ürünü duraklatıldı.'
                : '▶️ "${store.name}" ve ${prods.docs.length} ürünü yeniden aktif edildi.'),
            backgroundColor:
                willPause ? Colors.orange : const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('İşlem hatası: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _createDemoOrAdminMarket() async {
    final nameCtrl = TextEditingController(text: 'Pazarcık Merkez Market');
    final phoneCtrl = TextEditingController(text: '0500 000 00 00');
    final addrCtrl = TextEditingController(text: 'Pazarcık Merkez / Kahramanmaraş');
    final ibanCtrl = TextEditingController();
    final holderCtrl = TextEditingController();

    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Yeni Online Market Ekle'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            children: [
              CupertinoTextField(controller: nameCtrl, placeholder: 'Market Adı'),
              const SizedBox(height: 8),
              CupertinoTextField(controller: phoneCtrl, placeholder: 'Telefon'),
              const SizedBox(height: 8),
              CupertinoTextField(controller: addrCtrl, placeholder: 'Adres'),
              const SizedBox(height: 8),
              CupertinoTextField(controller: holderCtrl, placeholder: 'IBAN Ad Soyad (Opsiyonel)'),
              const SizedBox(height: 8),
              CupertinoTextField(controller: ibanCtrl, placeholder: 'IBAN (TR...) (Opsiyonel)'),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('İptal'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Oluştur'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final uid = FirebaseAuth.instance.currentUser?.uid ??
        'market_${DateTime.now().millisecondsSinceEpoch}';
    final iban = ibanCtrl.text.trim().toUpperCase();
    final docRef = FirebaseFirestore.instance.collection('markets').doc();
    await docRef.set({
      'ownerId': uid,
      'name': nameCtrl.text.trim().isEmpty
          ? 'Pazarcık Market'
          : nameCtrl.text.trim(),
      'description': 'Taze market ürünleri dakikalar içinde kapınızda!',
      'logoUrl': '',
      'coverUrl': '',
      'phone': phoneCtrl.text.trim(),
      'address': addrCtrl.text.trim(),
      'mapLink': '',
      'isOpen': true,
      'deliveryTimeMin': 15,
      'deliveryTimeMax': 30,
      'minOrderAmount': 100,
      'deliveryFee': 15,
      'freeDeliveryOver': 400,
      'rating': 5.0,
      'reviewCount': 0,
      'acceptCash': true,
      'acceptCard': true,
      'acceptIban': iban.replaceAll(' ', '').length >= 16,
      'ibanNumber': iban,
      'bankName': 'Ziraat Bankası',
      'ibanHolderName': holderCtrl.text.trim(),
      'workingHours': '08:00 - 23:30',
      'status': 'active',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Online market oluşturuldu ✅ Şimdi ürün ekleyebilirsiniz.'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
      Navigator.push(
        context,
        CupertinoPageRoute(
          builder: (_) => MarketSellerDashboard(marketId: docRef.id),
        ),
      );
    }
  }

  Future<void> _deleteMarket(MarketStore store) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Marketi ve Ürünlerini Sil'),
        content: Text(
            '"${store.name}" marketi ve bu markete ait TÜM ürünler kalıcı olarak silinsin mi?'),
        actions: [
          CupertinoDialogAction(
            child: const Text('Vazgeç'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('Hepsini Sil'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        final db = FirebaseFirestore.instance;
        final refsMap = <String, DocumentReference>{};
        final q1 = await db
            .collection('market_products')
            .where('marketId', isEqualTo: store.id)
            .get();
        for (final d in q1.docs) {
          refsMap[d.id] = d.reference;
        }
        if (store.ownerId.isNotEmpty && store.ownerId != store.id) {
          final q2 = await db
              .collection('market_products')
              .where('ownerId', isEqualTo: store.ownerId)
              .get();
          for (final d in q2.docs) {
            refsMap[d.id] = d.reference;
          }
        }

        final refs = refsMap.values.toList();
        for (int i = 0; i < refs.length; i += 400) {
          final batch = db.batch();
          for (final r in refs.skip(i).take(400)) {
            batch.delete(r);
          }
          await batch.commit();
        }

        await db.collection('markets').doc(store.id).delete();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  '🗑️ "${store.name}" ve ${refs.length} ürünü tamamen silindi.'),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Silme hatası: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Future<void> _managePromoQuota(MarketStore store) async {
    final choice = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('${store.name}\nAylık Fırsat & Öne Çıkan Hakkı',
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 0),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.looks_one_rounded, color: Colors.grey),
              title: Text('Ücretsiz Plan (Aylık 1 Hak)',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('Standart aylık 1 ürün sınırı'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 3),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.bolt_rounded, color: Color(0xFF5D3EBC)),
              title: Text('1+3 Paketi — 250 ₺ / Ay',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('Toplam aylık 4 Fırsat/Öne Çıkan hakkı (30 gün)'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 5),
            child: const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.star_rounded, color: Color(0xFFD97706)),
              title: Text('1+5 Paketi — 500 ₺ / Ay',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('Toplam aylık 6 Fırsat/Öne Çıkan hakkı (30 gün)'),
            ),
          ),
        ],
      ),
    );
    if (choice == null) return;

    final expiresAt = choice > 0
        ? Timestamp.fromDate(DateTime.now().add(const Duration(days: 30)))
        : null;
    final pkgName = choice == 5
        ? '1+5 Paketi (Aylık 6 Hak • 500 ₺)'
        : (choice == 3
            ? '1+3 Paketi (Aylık 4 Hak • 250 ₺)'
            : 'Ücretsiz Plan (Aylık 1 Hak)');

    await FirebaseFirestore.instance.collection('markets').doc(store.id).set({
      'promoExtraQuota': choice,
      'promoPackageName': pkgName,
      'promoPackageExpiresAt': expiresAt,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ ${store.name} için "$pkgName" tanımlandı.'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _brandPurple,
        foregroundColor: Colors.white,
        onPressed: _createDemoOrAdminMarket,
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Market Ekle',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: CupertinoSearchTextField(
                    placeholder: 'Market adı, telefon veya adres ara...',
                    onChanged: (v) =>
                        setState(() => _search = v.toLowerCase().trim()),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Silinmiş marketlerden kalan ürünleri temizle',
                  child: OutlinedButton.icon(
                    onPressed: _cleaningOrphans
                        ? null
                        : () => _cleanupOrphanedMarketProducts(silent: false),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.deepOrange,
                      side: const BorderSide(color: Colors.deepOrange),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: _cleaningOrphans
                        ? const CupertinoActivityIndicator(radius: 7)
                        : const Icon(Icons.cleaning_services_rounded, size: 15),
                    label: const Text('Temizle',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('markets')
                  .limit(150)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CupertinoActivityIndicator());
                }
                var stores = snap.data!.docs
                    .map((d) => MarketStore.fromDoc(d))
                    .toList();
                if (_search.isNotEmpty) {
                  stores = stores
                      .where((s) =>
                          s.name.toLowerCase().contains(_search) ||
                          s.phone.toLowerCase().contains(_search) ||
                          s.address.toLowerCase().contains(_search))
                      .toList();
                }

                if (stores.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('🛒', style: TextStyle(fontSize: 48)),
                        const SizedBox(height: 10),
                        Text('Henüz kayıtlı market yok.',
                            style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                color: Colors.black54)),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: _createDemoOrAdminMarket,
                          style: ElevatedButton.styleFrom(
                              backgroundColor: _brandPurple,
                              foregroundColor: Colors.white),
                          icon: const Icon(Icons.add),
                          label: const Text('İlk Marketi Oluştur'),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                  itemCount: stores.length,
                  itemBuilder: (_, i) {
                    final s = stores[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: _brandPurple.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                    Icons.local_grocery_store_rounded,
                                    color: _brandPurple),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 15)),
                                    Text(
                                      '${s.phone} • ${s.address}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.black54),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '⚡ ${s.effectivePromoPackageLabel} • Kullanılan: ${s.activeMonthUsedPromoIds.length}/${s.monthlyPromoLimit}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: _brandPurple,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              CupertinoSwitch(
                                value: s.isOpen,
                                activeTrackColor: const Color(0xFF10B981),
                                onChanged: (v) {
                                  FirebaseFirestore.instance
                                      .collection('markets')
                                      .doc(s.id)
                                      .update({'isOpen': v});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              ElevatedButton.icon(
                                onPressed: () => Navigator.push(
                                  context,
                                  CupertinoPageRoute(
                                    builder: (_) =>
                                        MarketSellerDashboard(marketId: s.id),
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _brandPurple,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                ),
                                icon: const Icon(CupertinoIcons.slider_horizontal_3,
                                    size: 15),
                                label: const Text('Panel & Ürün Yönetimi',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12)),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _managePromoQuota(s),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: _brandPurple,
                                    side: const BorderSide(color: _brandPurple)),
                                icon: const Icon(Icons.bolt_rounded, size: 15),
                                label: const Text('Vitrin Hakkı',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800)),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _togglePauseMarket(s),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: s.status == 'active'
                                      ? Colors.orange.shade800
                                      : const Color(0xFF059669),
                                  side: BorderSide(
                                    color: s.status == 'active'
                                        ? Colors.orange.shade400
                                        : const Color(0xFF10B981),
                                  ),
                                ),
                                icon: Icon(
                                  s.status == 'active'
                                      ? CupertinoIcons.pause_circle_fill
                                      : CupertinoIcons.play_circle_fill,
                                  size: 15,
                                ),
                                label: Text(
                                  s.status == 'active'
                                      ? 'Duraklat'
                                      : 'Aktif Et',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _deleteMarket(s),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.red),
                                icon: const Icon(CupertinoIcons.trash, size: 15),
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
}
