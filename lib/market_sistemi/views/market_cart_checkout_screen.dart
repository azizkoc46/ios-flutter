// ignore_for_file: deprecated_member_use

import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:pazarcik_portal/esnaf_sistemi/lib/utils/delivery_neighborhoods.dart';
import '../../auth/phone_otp_page.dart';
import '../../core/order_legal_contract.dart';
import '../models/market_models.dart';
import '../providers/market_cart_provider.dart';
import '../services/barcode_ai_service.dart';
import 'market_order_tracking_screen.dart';

/// Market Sepeti, AI Önerileri ve Ödeme Ekranı
///
/// - Kapıda Nakit, Kapıda Kredi/Banka Kartı ve IBAN/Havale desteği
/// - IBAN seçildiğinde esnafın Banka, Ad Soyad ve IBAN bilgisi + Kişiye Özel Sipariş Kodu anında gösterilir
/// - Sipariş öncesi marketin canlı sırası gösterilir ("Tahmini Sıranız: #2")
class MarketCartCheckoutScreen extends StatefulWidget {
  final VoidCallback? onBrowseMarkets;

  const MarketCartCheckoutScreen({super.key, this.onBrowseMarkets});

  @override
  State<MarketCartCheckoutScreen> createState() =>
      _MarketCartCheckoutScreenState();
}

class _MarketCartCheckoutScreenState extends State<MarketCartCheckoutScreen> {
  static const Color _brandPurple = Color(0xFF5D3EBC);
  static const Color _accentYellow = Color(0xFFFFD300);

  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  String _selectedNeighborhood = '';
  String? _unsupportedSavedNeighborhood;
  String _paymentMethod = 'Kapıda Nakit';
  bool _submitting = false;
  bool _checkingPhone = true;
  VerifiedPhoneResult? _phoneStatus;
  late final String _personalOrderCode;

  double _effectiveMinOrder(MarketStore store) {
    final z = store.findZoneRule(_selectedNeighborhood);
    if (z != null && z.minOrder > 0) return z.minOrder;
    return store.minOrderAmount;
  }

  double _effectiveDeliveryFee(MarketStore store, double subtotal) {
    final z = store.findZoneRule(_selectedNeighborhood);
    if (z != null) return z.computeDeliveryFee(subtotal);
    if (store.freeDeliveryOver > 0 && subtotal >= store.freeDeliveryOver) {
      return 0;
    }
    return store.deliveryFee;
  }

  double _effectiveTotal(MarketStore store, MarketCartProvider cart) =>
      cart.subtotal + _effectiveDeliveryFee(store, cart.subtotal);

  Future<void> _pickNeighborhoodSheet(MarketStore store) async {
    final servedSet = store.activeNeighborhoodNames.toSet();
    final servedList = List<String>.from(store.activeNeighborhoodNames);
    final unservedList = pazarcikDeliveryNeighborhoods
        .where((m) => !servedSet.contains(m))
        .toList();
    String q = '';
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) {
          final fServed = servedList
              .where((m) => q.isEmpty || m.toLowerCase().contains(q))
              .toList();
          final fUnserved = unservedList
              .where((m) => q.isEmpty || m.toLowerCase().contains(q))
              .toList();
          return Container(
            height: MediaQuery.of(ctx).size.height * 0.84,
            decoration: const BoxDecoration(
              color: Color(0xFFF2F2F7),
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Teslimat Mahallesi Seçin',
                              style: GoogleFonts.inter(
                                  fontSize: 17, fontWeight: FontWeight.w900),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(CupertinoIcons.xmark_circle_fill,
                                color: Colors.black38),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      CupertinoSearchTextField(
                        placeholder: 'Mahalle ara...',
                        onChanged: (v) =>
                            setMState(() => q = v.toLowerCase().trim()),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (fServed.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            '✅ HİZMET VERİLEN MAHALLELER (${fServed.length})',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ),
                        ...fServed.map((n) {
                          final z = store.findZoneRule(n);
                          final isSel = _selectedNeighborhood == n;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: ListTile(
                              title: Text(n,
                                  style: GoogleFonts.inter(
                                      fontWeight: isSel
                                          ? FontWeight.w900
                                          : FontWeight.w700,
                                      fontSize: 14)),
                              subtitle: z != null
                                  ? Text(
                                      'Min ₺${z.minOrder.toInt()} • Kurye ${z.deliveryFee <= 0 ? "Ücretsiz" : "₺${z.deliveryFee.toInt()}"} • ~${z.estimatedMinutes} dk',
                                      style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF007AFF),
                                          fontWeight: FontWeight.w600),
                                    )
                                  : null,
                              trailing: isSel
                                  ? const Icon(
                                      CupertinoIcons.check_mark_circled_solid,
                                      color: _brandPurple)
                                  : null,
                              onTap: () => Navigator.pop(ctx, n),
                            ),
                          );
                        }),
                      ],
                      if (fUnserved.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(
                              left: 4, top: 10, bottom: 8),
                          child: Text(
                            '🚫 HİZMET VERİLMEYEN MAHALLELER (${fUnserved.length})',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ),
                        ...fUnserved.map((n) {
                          return Opacity(
                            opacity: 0.62,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(16),
                                border:
                                    Border.all(color: Colors.grey.shade300),
                              ),
                              child: ListTile(
                                title: Text(n,
                                    style: GoogleFonts.inter(
                                        fontWeight: FontWeight.w700,
                                        color: Colors.black54,
                                        fontSize: 13.5)),
                                subtitle: const Text(
                                  'Bu market bu mahalleye teslimat yapmamaktadır',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFFDC2626),
                                      fontWeight: FontWeight.w600),
                                ),
                                trailing: const Icon(
                                    CupertinoIcons.nosign,
                                    color: Color(0xFFDC2626),
                                    size: 18),
                                onTap: () {
                                  showCupertinoDialog(
                                    context: ctx,
                                    builder: (dCtx) => CupertinoAlertDialog(
                                      title:
                                          const Text('Teslimat Bölgesi Dışında'),
                                      content: Text(
                                          '"${store.name}" seçtiğiniz "$n" mahallesine şu anda hizmet vermemektedir. Lütfen yukarıdaki hizmet verilen mahallelerden birini seçin.'),
                                      actions: [
                                        CupertinoDialogAction(
                                          child: const Text('Anladım'),
                                          onPressed: () => Navigator.pop(dCtx),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedNeighborhood = picked;
        _unsupportedSavedNeighborhood = null;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    final rnd = Random().nextInt(9000) + 1000;
    _personalOrderCode = 'MKT-$rnd';
    _prefillCustomer();
  }

  Future<void> _prefillCustomer() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _checkingPhone = false);
      return;
    }
    _nameCtrl.text = user.displayName ?? '';
    _phoneCtrl.text = user.phoneNumber ?? '';
    try {
      final phoneStatus = await OrderLegalService.checkPhoneVerification();
      final doc = await FirebaseFirestore.instance
          .collection('customers')
          .doc(user.uid)
          .get();
      if (!mounted) return;
      final d = doc.data() ?? const <String, dynamic>{};
      setState(() {
        _phoneStatus = phoneStatus;
        _checkingPhone = false;
        if (_nameCtrl.text.trim().isEmpty) {
          _nameCtrl.text =
              (d['fullname'] ?? d['fullName'] ?? d['name'] ?? '').toString();
        }
        if (phoneStatus.isVerified && phoneStatus.phoneNumber.isNotEmpty) {
          _phoneCtrl.text = phoneStatus.phoneNumber;
        } else if (_phoneCtrl.text.trim().isEmpty) {
          _phoneCtrl.text = (d['phone'] ?? d['phoneNumber'] ?? '').toString();
        }
        final savedAddr = (d['address'] ?? d['openAddress'] ?? '').toString();
        if (savedAddr.isNotEmpty) _addressCtrl.text = savedAddr;
        final savedHood = (d['neighborhood'] ?? '').toString().trim();
        final activeStore = context.read<MarketCartProvider>().activeStore;
        final servedHoods =
            activeStore?.activeNeighborhoodNames ?? pazarcikDeliveryNeighborhoods;
        if (savedHood.isNotEmpty) {
          if (servedHoods.contains(savedHood)) {
            _selectedNeighborhood = savedHood;
            _unsupportedSavedNeighborhood = null;
          } else {
            _unsupportedSavedNeighborhood = savedHood;
          }
        } else if (_selectedNeighborhood.isEmpty && servedHoods.isNotEmpty) {
          _selectedNeighborhood = servedHoods.first;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _checkingPhone = false);
    }
  }

  Future<void> _openPhoneVerification() async {
    await Navigator.push(
      context,
      CupertinoPageRoute(
        builder: (_) => const PhoneOtpPage(verifyOnly: true),
      ),
    );
    if (!mounted) return;
    setState(() => _checkingPhone = true);
    final updated = await OrderLegalService.checkPhoneVerification();
    if (!mounted) return;
    setState(() {
      _phoneStatus = updated;
      _checkingPhone = false;
      if (updated.isVerified && updated.phoneNumber.isNotEmpty) {
        _phoneCtrl.text = updated.phoneNumber;
      }
    });
  }

  @override
  void dispose() {
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label kopyalandı 📋'),
        backgroundColor: const Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _placeOrder(MarketCartProvider cart, int estimatedQueue) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sipariş vermek için lütfen giriş yapın.'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final store = cart.activeStore;
    if (store == null || cart.isEmpty) return;

    final effectiveMin = _effectiveMinOrder(store);
    final effectiveFee = _effectiveDeliveryFee(store, cart.subtotal);
    final effectiveGrandTotal = cart.subtotal + effectiveFee;

    // 0) MAHALLE HİZMET BÖLGESİ KORUMASI
    if (_selectedNeighborhood.isEmpty ||
        !store.activeNeighborhoodNames.contains(_selectedNeighborhood)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '🚫 "${store.name}" seçtiğiniz mahalleye hizmet vermemektedir. Lütfen hizmet verilen bir mahalle seçin.'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (cart.subtotal < effectiveMin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '$_selectedNeighborhood için minimum sepet tutarı ${effectiveMin.toStringAsFixed(0)} ₺\'dir. Lütfen ${(effectiveMin - cart.subtotal).toStringAsFixed(2)} ₺ daha ürün ekleyin.'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_nameCtrl.text.trim().length < 2 ||
        _addressCtrl.text.trim().length < 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lütfen ad soyad ve açık adres bilgilerinizi eksiksiz girin.'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // 1) ZORUNLU SMS ONAYLI TELEFON KONTROLÜ
    final verifiedStatus = await OrderLegalService.ensureVerifiedPhone(context);
    if (!mounted) return;
    setState(() {
      _phoneStatus = verifiedStatus;
      if (verifiedStatus.isVerified && verifiedStatus.phoneNumber.isNotEmpty) {
        _phoneCtrl.text = verifiedStatus.phoneNumber;
      }
    });
    if (!verifiedStatus.isVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Sipariş verebilmek için telefon numaranızın SMS ile doğrulanmış olması zorunludur.'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    // 2) HER SİPARİŞTE ZORUNLU OKUMA TAKİPLİ YASAL SÖZLEŞME POP-UP
    final fullAddress = '$_selectedNeighborhood, ${_addressCtrl.text.trim()}';
    final acceptance = await OrderLegalService.showContractPopup(
      context,
      orderType: 'market',
      buyerUid: user.uid,
      buyerName: _nameCtrl.text.trim(),
      buyerEmail: verifiedStatus.email,
      verifiedPhoneNumber: verifiedStatus.phoneNumber,
      deliveryAddress: fullAddress,
      sellerId: store.ownerId,
      sellerName: store.name,
      paymentMethod: _paymentMethod,
      totalAmount: effectiveGrandTotal,
      itemLines: [
        ...cart.itemList.map((item) =>
            '${item.quantity}x ${item.product.name} (${item.product.formattedUnit}) - ₺${item.lineTotal.toStringAsFixed(2)}'),
        if (effectiveFee > 0)
          'Kurye / Teslimat Ücreti ($_selectedNeighborhood) - ₺${effectiveFee.toStringAsFixed(2)}',
      ],
      orderCode: _personalOrderCode,
    );
    if (acceptance == null || !mounted) return;

    setState(() => _submitting = true);

    try {
      final orderItems = cart.itemList
          .map((item) => {
                'productId': item.product.id,
                'name': item.product.name,
                'brand': item.product.brand,
                'imageUrl': item.product.imageUrl,
                'unitLabel': item.product.formattedUnit,
                'barcode': item.product.barcode,
                'quantity': item.quantity,
                'unitPrice': item.product.effectivePrice,
                'totalPrice': item.lineTotal,
              })
          .toList();

      final orderData = <String, dynamic>{
        'orderType': 'market',
        'orderNumber': _personalOrderCode,
        'marketId': store.id,
        'sellerId': store.ownerId,
        'vendorId': store.ownerId,
        'storeName': store.name,
        'storePhone': store.phone,
        'customerId': user.uid,
        'userId': user.uid,
        'customerName': _nameCtrl.text.trim(),
        'customerPhone': verifiedStatus.phoneNumber,
        'neighborhood': _selectedNeighborhood,
        'deliveryAddress': fullAddress,
        'orderNote': _noteCtrl.text.trim(),
        'paymentMethod': _paymentMethod,
        'ibanInfo': _paymentMethod == 'IBAN / Havale'
            ? {
                'iban': store.ibanNumber,
                'bankName': store.bankName,
                'accountHolder': store.ibanHolderName,
                'transferCode': _personalOrderCode,
              }
            : null,
        'items': orderItems,
        'itemCount': cart.totalItemCount,
        'subtotal': cart.subtotal,
        'deliveryFee': effectiveFee,
        'totalAmount': effectiveGrandTotal,
        'totalPrice': effectiveGrandTotal,
        'initialQueuePosition': estimatedQueue,
        'status': 'Onay Bekliyor',
        'orderDate': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'lastUpdate': FieldValue.serverTimestamp(),
        ...acceptance.toOrderFields(),
      };

      // Mağaza anlık açık/kapalı ve aktif/duraklatılmış kontrolü
      try {
        final liveStoreDoc = await FirebaseFirestore.instance
            .collection('markets')
            .doc(store.id)
            .get();
        if (!liveStoreDoc.exists ||
            liveStoreDoc.data()?['status'] != 'active' ||
            liveStoreDoc.data()?['isOpen'] == false) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    '🔒 Bu market şu anda kapalı veya duraklatılmış. Sipariş alınamıyor.'),
                backgroundColor: Colors.red,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          return;
        }
      } catch (_) {}

      final docRef = await FirebaseFirestore.instance
          .collection('orders')
          .add(orderData);

      // Sınırlı stoklu ürünlerin stoğunu atomik olarak düş
      try {
        final stockBatch = FirebaseFirestore.instance.batch();
        var hasStockUpdate = false;
        for (final item in cart.itemList) {
          if (!item.product.unlimitedStock && item.product.id.isNotEmpty) {
            final nextStock =
                (item.product.stockCount - item.quantity).clamp(0, 999999);
            stockBatch.update(
              FirebaseFirestore.instance
                  .collection('market_products')
                  .doc(item.product.id),
              {
                'stockCount': nextStock,
                'updatedAt': FieldValue.serverTimestamp(),
              },
            );
            hasStockUpdate = true;
          }
        }
        if (hasStockUpdate) {
          await stockBatch.commit();
        }
      } catch (e) {
        debugPrint('Market stok düşümü uyarısı: $e');
      }

      // Kalıcı yasal sözleşme delil arşivine kaydet
      await OrderLegalService.archiveContract(
        orderId: docRef.id,
        acceptance: acceptance,
        orderNumber: _personalOrderCode,
      );

      // Market esnafına anlık uygulama içi bildirim bırak
      // NOT: Sesli FCM push bildirimi `onOrderCreatedAutoNotifySeller` Cloud Function tarafından otomatik gönderilir (çift bildirim önlendi).
      try {
        await FirebaseFirestore.instance.collection('notifications').add({
          'to': store.ownerId,
          'title': '🛒 Yeni Market Siparişi (#$_personalOrderCode)',
          'message':
              '${_nameCtrl.text.trim()} • ${effectiveGrandTotal.toStringAsFixed(2)} ₺ • $_paymentMethod • Sıra #$estimatedQueue',
          'orderId': docRef.id,
          'type': 'market_order',
          'isRead': false,
          'time': FieldValue.serverTimestamp(),
        });
      } catch (_) {}

      cart.clear();

      if (!mounted) return;
      if (widget.onBrowseMarkets != null) {
        Navigator.push(
          context,
          CupertinoPageRoute(
            builder: (_) => MarketOrderTrackingScreen(orderId: docRef.id),
          ),
        );
      } else {
        Navigator.pushReplacement(
          context,
          CupertinoPageRoute(
            builder: (_) => MarketOrderTrackingScreen(orderId: docRef.id),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sipariş oluşturulamadı: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<MarketCartProvider>();
    final store = cart.activeStore;

    final isEmbedded = widget.onBrowseMarkets != null;

    if (store == null || cart.isEmpty) {
      return Scaffold(
        backgroundColor: const Color(0xFFF5F6FA),
        appBar: AppBar(
          automaticallyImplyLeading: !isEmbedded,
          title: const Text('Market Sepetim',
              style: TextStyle(fontWeight: FontWeight.w900)),
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 0,
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🛒', style: TextStyle(fontSize: 56)),
              const SizedBox(height: 12),
              Text('Sepetiniz şu an boş',
                  style: GoogleFonts.inter(
                      fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () {
                  if (widget.onBrowseMarkets != null) {
                    widget.onBrowseMarkets!();
                  } else if (Navigator.canPop(context)) {
                    Navigator.pop(context);
                  }
                },
                style: ElevatedButton.styleFrom(
                    backgroundColor: _brandPurple,
                    foregroundColor: Colors.white),
                child: const Text('Alışverişe Dön'),
              ),
            ],
          ),
        ),
      );
    }

    // Seçili ödeme yöntemi market tarafından desteklenmiyorsa ilk aktif olanı seç
    final availableMethods = <String>[
      if (store.acceptCash) 'Kapıda Nakit',
      if (store.acceptCard) 'Kapıda Kredi Kartı',
      if (store.hasValidIban) 'IBAN / Havale',
    ];
    if (availableMethods.isEmpty) availableMethods.add('Kapıda Nakit');
    if (!availableMethods.contains(_paymentMethod)) {
      _paymentMethod = availableMethods.first;
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        automaticallyImplyLeading: !isEmbedded,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sepetim & Ödeme',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            Text(store.name,
                style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
          ],
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0.5,
        actions: [
          TextButton(
            onPressed: () => cart.clear(),
            child: const Text('Temizle',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('markets')
            .doc(store.id)
            .snapshots(),
        builder: (context, queueSnap) {
          final mData = queueSnap.data?.data() as Map<String, dynamic>? ?? {};
          final rawQueue = mData['activeQueueIds'];
          final activeAhead = rawQueue is List ? rawQueue.length : 0;
          final myEstimatedQueue = activeAhead + 1;
          final liveOpen = (queueSnap.data == null || !queueSnap.data!.exists)
              ? store.isOpen
              : (mData['status'] == 'active' && mData['isOpen'] != false);
          final isHoodServed = _selectedNeighborhood.isNotEmpty &&
              store.activeNeighborhoodNames.contains(_selectedNeighborhood);

          return Column(
            children: [
              if (!liveOpen)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 11),
                  color: const Color(0xFFDC2626),
                  child: const Row(
                    children: [
                      Icon(CupertinoIcons.lock_fill,
                          color: Colors.white, size: 17),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Bu market şu an KAPALI veya duraklatıldı. Sipariş verilemez.',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_unsupportedSavedNeighborhood != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 10),
                  color: const Color(0xFFFEF2F2),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          color: Color(0xFFDC2626), size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Kayıtlı mahalleniz ($_unsupportedSavedNeighborhood) bu marketin teslimat bölgesinde değil! Lütfen hizmet verilen mahalle seçin.',
                          style: const TextStyle(
                            color: Color(0xFF991B1B),
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    // ── Canlı Sipariş Sırası & Özel Sipariş Kodu Banner ──
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF5D3EBC), Color(0xFF7C3AED)],
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: _accentYellow,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Center(
                              child: Text(
                                '#$myEstimatedQueue',
                                style: const TextStyle(
                                  color: _brandPurple,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 19,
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
                                  activeAhead == 0
                                      ? 'Şu an 1. Sıradasınız! ⚡'
                                      : 'Tahmini Sipariş Sıranız: $myEstimatedQueue.',
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  activeAhead == 0
                                      ? 'Önünüzde bekleyen sipariş yok • Kodunuz: $_personalOrderCode'
                                      : 'Önünüzde $activeAhead aktif sipariş var • Kodunuz: $_personalOrderCode',
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ── Sepetteki Ürünler ──
                    _sectionCard(
                      title: 'Sepet Ürünleri (${cart.totalItemCount})',
                      child: Column(
                        children: cart.itemList.map((item) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(item.product.name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13)),
                                      Text(
                                        '${item.product.formattedUnit} • ${item.product.effectivePrice.toStringAsFixed(2)} ₺',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.black54),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(6),
                                        onPressed: () =>
                                            cart.decrement(item.product.id),
                                        icon: const Icon(CupertinoIcons.minus,
                                            size: 14, color: _brandPurple),
                                      ),
                                      Text('${item.quantity}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w900)),
                                      IconButton(
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(6),
                                        onPressed: () =>
                                            cart.increment(item.product.id),
                                        icon: const Icon(CupertinoIcons.plus,
                                            size: 14, color: _brandPurple),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                SizedBox(
                                  width: 68,
                                  child: Text(
                                    '${item.lineTotal.toStringAsFixed(2)} ₺',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: _brandPurple,
                                        fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ── 🤖 AI "Bunları Unutmuş Olabilirsin" Öneri Şeridi ──
                    StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance
                          .collection('market_products')
                          .where('marketId', isEqualTo: store.id)
                          .limit(120)
                          .snapshots(),
                      builder: (context, prodSnap) {
                        final inv = (prodSnap.data?.docs ?? [])
                            .map((d) => MarketProduct.fromDoc(d))
                            .toList();
                        final recs = BarcodeAiService.instance
                            .recommendComplementary(cart.itemList, inv);
                        if (recs.isEmpty) return const SizedBox.shrink();

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 4, bottom: 8),
                              child: Text(
                                '🤖 Yapay Zeka Önerileri (Bunları Unutma)',
                                style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w900, fontSize: 13),
                              ),
                            ),
                            SizedBox(
                              height: 112,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: recs.length,
                                itemBuilder: (_, i) {
                                  final r = recs[i];
                                  return Container(
                                    width: 148,
                                    margin: const EdgeInsets.only(right: 8),
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                          color: Colors.grey.shade200),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          r.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800),
                                        ),
                                        const Spacer(),
                                        Row(
                                          children: [
                                            Text(
                                              '${r.effectivePrice.toStringAsFixed(0)} ₺',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w900,
                                                color: _brandPurple,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                            const Spacer(),
                                            GestureDetector(
                                              onTap: () =>
                                                  cart.addProduct(store, r),
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.all(5),
                                                decoration: BoxDecoration(
                                                  color: _brandPurple,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: const Icon(
                                                    CupertinoIcons.plus,
                                                    color: Colors.white,
                                                    size: 14),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        );
                      },
                    ),

                    // ── Teslimat Bilgileri ──
                    _sectionCard(
                      title: 'Teslimat Bilgileri',
                      child: Column(
                        children: [
                          CheckoutPhoneStatusBanner(
                            isLoading: _checkingPhone,
                            status: _phoneStatus,
                            onVerifyPressed: _openPhoneVerification,
                          ),
                          const SizedBox(height: 10),
                          _inputField(_nameCtrl, 'Adınız Soyadınız',
                              CupertinoIcons.person),
                          const SizedBox(height: 10),
                          _inputField(
                            _phoneCtrl,
                            _phoneStatus?.isVerified == true
                                ? 'Onaylı Telefon Numaranız'
                                : 'Telefon Numaranız (Doğrulama Gerekli)',
                            CupertinoIcons.phone,
                            keyboardType: TextInputType.phone,
                            readOnly: _phoneStatus?.isVerified == true,
                          ),
                          const SizedBox(height: 10),
                          // Mahalle Seçici (Marketin mahalle bazlı min. sepet & kurye ücretleriyle)
                          Builder(
                            builder: (context) {
                              final allowed = store.activeNeighborhoodNames;
                              if (allowed.isNotEmpty &&
                                  !allowed.contains(_selectedNeighborhood)) {
                                _selectedNeighborhood = allowed.first;
                              }
                              final z =
                                  store.findZoneRule(_selectedNeighborhood);
                              final fee = _effectiveDeliveryFee(
                                  store, cart.subtotal);
                              final minReq = _effectiveMinOrder(store);
                              return Column(
                                children: [
                                  InkWell(
                                    onTap: () => _pickNeighborhoodSheet(store),
                                    borderRadius: BorderRadius.circular(14),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 12),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF2F2F7),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                              CupertinoIcons.location_solid,
                                              color: _brandPurple,
                                              size: 20),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _selectedNeighborhood,
                                                  style: GoogleFonts.inter(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 13.5),
                                                ),
                                                Text(
                                                  'Min ₺${minReq.toInt()} • Kurye ${fee <= 0 ? "Ücretsiz" : "₺${fee.toInt()}"}${z != null ? " • ~${z.estimatedMinutes} dk" : ""}',
                                                  style: const TextStyle(
                                                    fontSize: 11.2,
                                                    color: Color(0xFF007AFF),
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(
                                              CupertinoIcons.chevron_down,
                                              size: 16,
                                              color: Colors.black38),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (cart.subtotal < minReq)
                                    Container(
                                      width: double.infinity,
                                      margin: const EdgeInsets.only(top: 8),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF7ED),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                            color: Colors.orange.shade200),
                                      ),
                                      child: Text(
                                        '⚠️ $_selectedNeighborhood için min. sepet tutarı ₺${minReq.toInt()}. Sipariş için ₺${(minReq - cart.subtotal).toStringAsFixed(2)} daha ürün ekleyin.',
                                        style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF9A3412)),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                          _inputField(_addressCtrl,
                              'Sokak, Bina, Daire ve Tarif', CupertinoIcons.home,
                              maxLines: 2),
                          const SizedBox(height: 10),
                          _inputField(_noteCtrl,
                              'Sipariş Notu (Örn: Zile basmayın)', CupertinoIcons.doc_text),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ── Ödeme Yöntemi (Kapıda Nakit / Kart / IBAN) ──
                    _sectionCard(
                      title: 'Ödeme Yöntemi',
                      child: Column(
                        children: [
                          ...availableMethods.map((m) {
                            final selected = _paymentMethod == m;
                            final icon = m.contains('Nakit')
                                ? Icons.payments_rounded
                                : (m.contains('Kart')
                                    ? Icons.credit_card_rounded
                                    : Icons.account_balance_rounded);
                            return GestureDetector(
                              onTap: () => setState(() => _paymentMethod = m),
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? _brandPurple.withOpacity(0.08)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: selected
                                        ? _brandPurple
                                        : Colors.grey.shade200,
                                    width: selected ? 1.8 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(icon,
                                        color: selected
                                            ? _brandPurple
                                            : Colors.black54),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        m,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: selected
                                              ? _brandPurple
                                              : Colors.black87,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      selected
                                          ? CupertinoIcons.checkmark_circle_fill
                                          : CupertinoIcons.circle,
                                      color: selected
                                          ? _brandPurple
                                          : Colors.black26,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),

                          // 🏦 IBAN SEÇİLİNCE OTOMATİK AÇILAN ESNAF IBAN & KİŞİYE ÖZEL SİPARİŞ KODU KARTI
                          if (_paymentMethod == 'IBAN / Havale' &&
                              store.hasValidIban) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: Colors.amber.shade300),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Row(
                                    children: [
                                      Icon(Icons.account_balance_rounded,
                                          color: Color(0xFFB45309), size: 18),
                                      SizedBox(width: 8),
                                      Text(
                                        'Market IBAN / Havale Bilgileri',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13.5,
                                          color: Color(0xFF92400E),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  _ibanCopyRow('Banka', store.bankName),
                                  _ibanCopyRow(
                                      'Alıcı Ad Soyad', store.ibanHolderName),
                                  _ibanCopyRow('IBAN', store.ibanNumber,
                                      copyable: true),
                                  const Divider(height: 16),
                                  _ibanCopyRow(
                                    'Özel Sipariş Kodunuz',
                                    _personalOrderCode,
                                    copyable: true,
                                    highlight: true,
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    '⚠️ Lütfen EFT/FAST/Havale açıklama kısmına size özel sipariş kodunuzu yazınız.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFB45309),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ── Fiyat Özeti ──
                    _sectionCard(
                      title: 'Ödeme Özeti',
                      child: Builder(
                        builder: (context) {
                          final fee =
                              _effectiveDeliveryFee(store, cart.subtotal);
                          final grand = _effectiveTotal(store, cart);
                          return Column(
                            children: [
                              _summaryRow('Ürünler Toplamı',
                                  '${cart.subtotal.toStringAsFixed(2)} ₺'),
                              _summaryRow(
                                'Kurye / Teslimat ($_selectedNeighborhood)',
                                fee <= 0
                                    ? 'ÜCRETSİZ 🎉'
                                    : '${fee.toStringAsFixed(2)} ₺',
                                valueColor: fee <= 0
                                    ? const Color(0xFF10B981)
                                    : null,
                              ),
                              const Divider(height: 16),
                              _summaryRow(
                                'Genel Toplam',
                                '${grand.toStringAsFixed(2)} ₺',
                                bold: true,
                                valueColor: _brandPurple,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),

              // ── Siparişi Onayla Butonu ──
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: SafeArea(
                  top: false,
                  child: SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton.icon(
                      onPressed: (_submitting || !liveOpen || !isHoodServed)
                          ? null
                          : () => _placeOrder(cart, myEstimatedQueue),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: !liveOpen
                            ? Colors.grey.shade600
                            : _brandPurple,
                        disabledBackgroundColor: Colors.grey.shade400,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                      ),
                      icon: _submitting
                          ? const CupertinoActivityIndicator(
                              color: Colors.white)
                          : const Icon(CupertinoIcons.checkmark_shield_fill),
                      label: Text(
                        _submitting
                            ? 'Sipariş Oluşturuluyor...'
                            : 'Siparişi Onayla (${_effectiveTotal(store, cart).toStringAsFixed(2)} ₺)',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w900, fontSize: 15),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionCard({required String title, required Widget child}) {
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

  Widget _inputField(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    TextInputType? keyboardType,
    int maxLines = 1,
    bool readOnly = false,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      readOnly: readOnly,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18),
        filled: true,
        fillColor: readOnly ? const Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
      ),
    );
  }

  Widget _ibanCopyRow(
    String label,
    String value, {
    bool copyable = false,
    bool highlight = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 118,
            child: Text(
              label,
              style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFF78350F),
                  fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: highlight ? 14 : 12.5,
                fontWeight: FontWeight.w900,
                color: highlight ? _brandPurple : Colors.black87,
              ),
            ),
          ),
          if (copyable)
            IconButton(
              constraints: const BoxConstraints(),
              padding: const EdgeInsets.all(4),
              onPressed: () => _copy(value, label),
              icon: const Icon(CupertinoIcons.doc_on_doc_fill,
                  size: 16, color: _brandPurple),
            ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String val,
      {bool bold = false, Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: bold ? 14.5 : 13,
                  fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                  color: bold ? Colors.black87 : Colors.black54)),
          const Spacer(),
          Text(val,
              style: TextStyle(
                  fontSize: bold ? 16 : 13.5,
                  fontWeight: bold ? FontWeight.w900 : FontWeight.w800,
                  color: valueColor ?? Colors.black87)),
        ],
      ),
    );
  }
}
