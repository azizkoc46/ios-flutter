import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../../providers/cart.dart';
import '../../../models/cart.dart';
import '../../../utils/delivery_neighborhoods.dart';
import '../../../utils/store_availability.dart';
import 'package:pazarcik_portal/admin/admin_notification_service.dart';
import 'package:pazarcik_portal/auth/auth.dart';
import 'package:pazarcik_portal/auth/phone_otp_page.dart';
import 'package:pazarcik_portal/core/order_legal_contract.dart';

const Color trendyolOrange = Color(0xFFFF6B00);
const Color iosBg = Color(0xFFF2F2F7);
const Color _iosBlue = Color(0xFF007AFF);
const Color _iosGreen = Color(0xFF34C759);

class OrderSummaryScreen extends StatefulWidget {
  final List<CartItem> cartItems;
  final double totalAmount;

  const OrderSummaryScreen({
    Key? key,
    required this.cartItems,
    required this.totalAmount,
  }) : super(key: key);

  @override
  State<OrderSummaryScreen> createState() => _OrderSummaryScreenState();
}

class _OrderSummaryScreenState extends State<OrderSummaryScreen> {
  final userId = FirebaseAuth.instance.currentUser?.uid ?? "";

  String? selectedMahalle;
  String? _unsupportedSavedNeighborhood;
  final _phoneController = TextEditingController();
  final _addressDescController = TextEditingController();
  final _orderNoteController = TextEditingController();

  bool isLoading = false;
  bool _isSubmitting = false;
  bool _checkingPhone = true;
  VerifiedPhoneResult? _phoneStatus;

  List<String> storeNeighborhoods = [];
  Map<String, DeliveryZoneRule> _zoneRulesMap = {};
  List<String> _availablePayments = ['Kapıda Nakit', 'Kapıda Kredi Kartı'];
  String _selectedPayment = 'Kapıda Nakit';
  String _storeDisplayName = '';

  DeliveryZoneRule? get _activeZoneRule =>
      selectedMahalle != null ? _zoneRulesMap[selectedMahalle!] : null;

  double get _deliveryFee =>
      _activeZoneRule?.computeDeliveryFee(widget.totalAmount) ?? 0.0;

  double get _minOrderRequired => _activeZoneRule?.minOrder ?? 0.0;

  double get _grandTotal => widget.totalAmount + _deliveryFee;

  bool get _meetsMinOrder =>
      _minOrderRequired <= 0 || widget.totalAmount >= _minOrderRequired;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _addressDescController.dispose();
    _orderNoteController.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    setState(() => isLoading = true);
    await _fetchStoreNeighborhoods();
    await _fetchSavedData();
    if (mounted) setState(() => isLoading = false);
  }

  Future<void> _fetchStoreNeighborhoods() async {
    try {
      if (widget.cartItems.isEmpty) {
        if (mounted) {
          setState(() =>
              storeNeighborhoods = List.of(pazarcikDeliveryNeighborhoods));
        }
        return;
      }
      final vendorId = widget.cartItems[0].sellerId;
      final storeDoc = await FirebaseFirestore.instance
          .collection('sellers')
          .doc(vendorId)
          .get();
      final data = storeDoc.data() ?? const <String, dynamic>{};

      final rules = readDeliveryZoneRules(data['deliveryZones']);
      final neighborhoods = readDeliveryNeighborhoods(data['deliveryZones']);

      final payments = <String>[];
      if (data['acceptCash'] != false) payments.add('Kapıda Nakit');
      if (data['acceptCard'] != false) payments.add('Kapıda Kredi Kartı');
      if (data['acceptOnline'] == true) payments.add('IBAN / Havale');
      if (payments.isEmpty) payments.add('Kapıda Nakit');

      final sName = (data['restaurantName'] ??
              data['storeName'] ??
              data['businessName'] ??
              data['fullname'] ??
              '')
          .toString()
          .trim();

      if (mounted) {
        setState(() {
          _storeDisplayName = sName;
          storeNeighborhoods = neighborhoods;
          _zoneRulesMap = {for (final r in rules) r.neighborhood: r};
          _availablePayments = payments;
          if (!payments.contains(_selectedPayment)) {
            _selectedPayment = payments.first;
          }
        });
      }
    } catch (e) {
      debugPrint("Mahalle çekme hatası: $e");
      if (mounted) {
        setState(
            () => storeNeighborhoods = List.of(pazarcikDeliveryNeighborhoods));
      }
    }
  }

  Future<void> _fetchSavedData() async {
    if (userId.isEmpty) {
      if (mounted) setState(() => _checkingPhone = false);
      return;
    }
    final phoneStatus = await OrderLegalService.checkPhoneVerification();
    final userDoc = await FirebaseFirestore.instance
        .collection('customers')
        .doc(userId)
        .get();
    if (!mounted) return;
    setState(() {
      _phoneStatus = phoneStatus;
      _checkingPhone = false;
      if (userDoc.exists) {
        final data = userDoc.data() as Map<String, dynamic>;
        _phoneController.text =
            (phoneStatus.isVerified && phoneStatus.phoneNumber.isNotEmpty)
                ? phoneStatus.phoneNumber
                : (data['phone'] ?? "");
        if (data['savedAddress'] != null) {
          final addr = data['savedAddress'];
          final savedM = (addr['mahalle'] ?? "").toString().trim();
          if (savedM.isNotEmpty) {
            if (storeNeighborhoods.contains(savedM)) {
              selectedMahalle = savedM;
              _unsupportedSavedNeighborhood = null;
            } else {
              _unsupportedSavedNeighborhood = savedM;
            }
          }
        }
        _addressDescController.text =
            (data['savedAddress']?['tarif'] ?? "").toString();
      } else if (phoneStatus.isVerified) {
        _phoneController.text = phoneStatus.phoneNumber;
      }
    });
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
        _phoneController.text = updated.phoneNumber;
      }
    });
  }

  Future<void> _handleOrderConfirmation() async {
    if (_isSubmitting || isLoading) return;
    if (userId.isEmpty) {
      _showErrorSnackBar("Sipariş vermek için giriş yapmalısınız.");
      Navigator.of(context).push(
        CupertinoPageRoute(builder: (_) => const Auth()),
      );
      return;
    }

    if (selectedMahalle == null || _addressDescController.text.trim().isEmpty) {
      _showErrorSnackBar(
          "Lütfen teslimat mahallesi ve adres tarifini eksiksiz doldurun.");
      return;
    }

    if (!storeNeighborhoods.contains(selectedMahalle)) {
      _showErrorSnackBar(
          "🚫 Bu restoran seçtiğiniz ($selectedMahalle) mahallesine hizmet vermemektedir.");
      return;
    }

    if (!_meetsMinOrder) {
      final diff = (_minOrderRequired - widget.totalAmount).toStringAsFixed(2);
      _showErrorSnackBar(
          "$selectedMahalle için minimum sepet tutarı ₺${_minOrderRequired.toStringAsFixed(0)}'dir. Lütfen ₺$diff daha ürün ekleyin.");
      return;
    }

    // 1) ZORUNLU SMS ONAYLI TELEFON KONTROLÜ
    final verifiedStatus = await OrderLegalService.ensureVerifiedPhone(context);
    if (!mounted) return;
    setState(() {
      _phoneStatus = verifiedStatus;
      if (verifiedStatus.isVerified && verifiedStatus.phoneNumber.isNotEmpty) {
        _phoneController.text = verifiedStatus.phoneNumber;
      }
    });
    if (!verifiedStatus.isVerified) {
      _showErrorSnackBar(
          "Sipariş verebilmek için telefon numaranızın SMS ile doğrulanmış olması zorunludur.");
      return;
    }

    _isSubmitting = true;
    setState(() => isLoading = true);

    try {
      final vendorId = widget.cartItems[0].sellerId;
      final storeDoc = await FirebaseFirestore.instance
          .collection('sellers')
          .doc(vendorId)
          .get();
      if (storeDoc.exists &&
          !StoreAvailability.isOpen(storeDoc.data() ?? const {})) {
        _showErrorSnackBar(
            'Restoran şu anda kapalı veya çalışma saati dışında. Sipariş alınamıyor.');
        return;
      }
      final storeData = storeDoc.data() ?? const <String, dynamic>{};
      final storeName = (storeData['restaurantName'] ??
              storeData['storeName'] ??
              storeData['businessName'] ??
              storeData['companyName'] ??
              storeData['fullname'] ??
              '')
          .toString()
          .trim();
      final userDoc = await FirebaseFirestore.instance
          .collection('customers')
          .doc(userId)
          .get();
      final customerName =
          userDoc.data()?['fullname'] ?? verifiedStatus.fullName;

      // 2) HER SİPARİŞTE ZORUNLU OKUMA TAKİPLİ YASAL SÖZLEŞME POP-UP
      if (mounted) setState(() => isLoading = false);
      final fullAddress =
          "$selectedMahalle - ${_addressDescController.text.trim()}";
      final fee = _deliveryFee;
      final grandTotal = _grandTotal;

      final acceptance = await OrderLegalService.showContractPopup(
        context,
        orderType: 'yemek',
        buyerUid: userId,
        buyerName: customerName,
        buyerEmail: verifiedStatus.email,
        verifiedPhoneNumber: verifiedStatus.phoneNumber,
        deliveryAddress: fullAddress,
        sellerId: vendorId,
        sellerName:
            storeName.isNotEmpty ? storeName : 'Pazarcık Esnaf İşletmesi',
        paymentMethod: _selectedPayment,
        totalAmount: grandTotal,
        itemLines: [
          ...widget.cartItems.map((e) =>
              '${e.quantity}x ${e.prodName} - ₺${e.totalPrice.toStringAsFixed(2)}'),
          if (fee > 0)
            'Kurye / Teslimat Ücreti ($selectedMahalle) - ₺${fee.toStringAsFixed(2)}',
        ],
      );
      if (acceptance == null || !mounted) {
        return;
      }
      setState(() => isLoading = true);

      // 3. Kullanıcı Bilgilerini Güncelle
      await FirebaseFirestore.instance.collection('customers').doc(userId).set({
        'phone': verifiedStatus.phoneNumber,
        'savedAddress': {
          'mahalle': selectedMahalle,
          'tarif': _addressDescController.text.trim(),
        }
      }, SetOptions(merge: true));

      // 4. Siparişi Orders Koleksiyonuna Kaydet
      final newOrderRef = FirebaseFirestore.instance.collection('orders').doc();
      final etaMin = _activeZoneRule?.estimatedMinutes ?? 30;

      await newOrderRef.set({
        'orderId': newOrderRef.id,
        'orderType': 'yemek',
        'customerId': userId,
        'customerName': customerName,
        'customerPhone': verifiedStatus.phoneNumber,
        'neighborhood': selectedMahalle,
        'deliveryAddress': fullAddress,
        'orderNote': _orderNoteController.text.trim(),
        'paymentMethod': _selectedPayment,
        'sellerId': vendorId,
        if (storeName.isNotEmpty) 'restaurantName': storeName,
        if (storeName.isNotEmpty) 'storeName': storeName,
        'subtotal': widget.totalAmount,
        'deliveryFee': fee,
        'estimatedMinutes': etaMin,
        'totalAmount': grandTotal,
        'orderDate': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'status': 'Onay Bekliyor',
        'items': widget.cartItems.map((e) => e.toJson()).toList(),
        ...acceptance.toOrderFields(),
      });

      // Kalıcı yasal sözleşme delil arşivine kaydet
      await OrderLegalService.archiveContract(
        orderId: newOrderRef.id,
        acceptance: acceptance,
      );

      final dealBatch = FirebaseFirestore.instance.batch();
      var hasDealCounterUpdate = false;
      for (final item in widget.cartItems) {
        if (item.isMonthlyDeal && item.prodId.isNotEmpty) {
          dealBatch.update(
            FirebaseFirestore.instance.collection('products').doc(item.prodId),
            {'dealSoldCount': FieldValue.increment(item.quantity)},
          );
          hasDealCounterUpdate = true;
        }
      }
      if (hasDealCounterUpdate) {
        try {
          await dealBatch.commit();
        } catch (e) {
          debugPrint('Fırsat satış sayacı güncelleme uyarısı: $e');
        }
      }

      // 5. ESNAF PANELİNE UYGULAMA İÇİ BİLDİRİM DÜŞÜR
      // NOT: Sesli FCM push bildirimi `onOrderCreatedAutoNotifySeller` Cloud Function tarafından otomatik gönderilir (çift bildirim önlendi).
      try {
        await FirebaseFirestore.instance.collection('notifications').add({
          'to': vendorId,
          'title': 'Yeni Sipariş! 🛍️',
          'message':
              '$customerName ($selectedMahalle) • ₺${grandTotal.toStringAsFixed(2)} • $_selectedPayment',
          'time': FieldValue.serverTimestamp(),
          'isRead': false,
          'type': 'order',
          'orderId': newOrderRef.id,
        });
      } catch (e) {
        debugPrint('Esnaf in-app bildirim uyarısı: $e');
      }

      await AdminNotificationService.instance.notifyAdmin(
        title: 'Yeni yemek siparişi',
        body:
            '${storeName.isNotEmpty ? storeName : 'Restoran'} - $customerName ($selectedMahalle) - ₺${grandTotal.toStringAsFixed(2)}',
        type: AdminNotifType.storeOrder,
        docId: newOrderRef.id,
        extra: {
          'orderId': newOrderRef.id,
          'sellerId': vendorId,
          'customerId': userId,
          'restaurantName': storeName,
        },
      );

      if (!mounted) return;
      Provider.of<CartData>(context, listen: false).clearCart();

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => _buildSuccessDialog(context),
      );
    } catch (e) {
      _showErrorSnackBar("Sipariş sırasında bir hata oluştu: $e");
    } finally {
      _isSubmitting = false;
      if (mounted) setState(() => isLoading = false);
    }
  }

  void _showErrorSnackBar(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zone = _activeZoneRule;

    return Scaffold(
      backgroundColor: iosBg,
      appBar: AppBar(
        title: Column(
          children: [
            Text(
              "Sipariş Özeti",
              style: GoogleFonts.inter(
                color: const Color(0xFF1C1C1E),
                fontWeight: FontWeight.w900,
                fontSize: 17,
                letterSpacing: -0.3,
              ),
            ),
            if (_storeDisplayName.isNotEmpty)
              Text(
                _storeDisplayName,
                style: GoogleFonts.inter(
                    color: Colors.black45,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600),
              ),
          ],
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back, color: _iosBlue),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: isLoading
          ? const Center(child: CupertinoActivityIndicator(radius: 15))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 130),
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionHeader("TESLİMAT BÖLGESİ & BİLGİLER"),
                      const SizedBox(height: 10),
                      CheckoutPhoneStatusBanner(
                        isLoading: _checkingPhone,
                        status: _phoneStatus,
                        onVerifyPressed: _openPhoneVerification,
                      ),
                      const SizedBox(height: 12),

                      // iOS Grouped Delivery Card
                      _iosCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        child: Column(
                          children: [
                            _buildMahalleSelectorTile(zone),
                            _hairline(),
                            _iosInputField(
                              _phoneController,
                              _phoneStatus?.isVerified == true
                                  ? "Onaylı Telefon Numarası"
                                  : "Telefon Numarası (Doğrulama Gerekli)",
                              CupertinoIcons.phone_fill,
                              _iosGreen,
                              TextInputType.phone,
                              readOnly: _phoneStatus?.isVerified == true,
                            ),
                            _hairline(),
                            _iosInputField(
                              _addressDescController,
                              "Sokak, Bina, Daire ve Adres Tarifi",
                              CupertinoIcons.map_pin_ellipse,
                              trendyolOrange,
                              TextInputType.multiline,
                              maxLines: 2,
                            ),
                            _hairline(),
                            _iosInputField(
                              _orderNoteController,
                              "Sipariş Notu (Örn: Acısız, zile basmayın)",
                              CupertinoIcons.doc_text_fill,
                              _iosBlue,
                              TextInputType.text,
                            ),
                          ],
                        ),
                      ),

                      // Seçilen Mahalle Kuralı Özeti & Min. Tutar Uyarısı
                      if (zone != null) ...[
                        const SizedBox(height: 12),
                        _buildZoneRuleFeedbackCard(zone),
                      ],

                      const SizedBox(height: 22),
                      _sectionHeader("ÖDEME YÖNTEMİ"),
                      const SizedBox(height: 10),
                      _iosCard(
                        padding: const EdgeInsets.all(10),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _availablePayments.map((method) {
                            final selected = _selectedPayment == method;
                            return ChoiceChip(
                              selected: selected,
                              selectedColor: trendyolOrange,
                              backgroundColor: iosBg,
                              label: Text(
                                method,
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: selected
                                      ? Colors.white
                                      : const Color(0xFF1C1C1E),
                                ),
                              ),
                              onSelected: (_) =>
                                  setState(() => _selectedPayment = method),
                            );
                          }).toList(),
                        ),
                      ),

                      const SizedBox(height: 22),
                      _sectionHeader("SİPARİŞ İÇERİĞİ & TUTAR"),
                      const SizedBox(height: 10),
                      _buildOrderItemsAndTotalsCard(),
                    ],
                  ),
                ),
              ),
            ),
      bottomSheet: _buildBottomConfirmBar(),
    );
  }

  Widget _sectionHeader(String title) => Padding(
        padding: const EdgeInsets.only(left: 10),
        child: Text(
          title,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF6E6E73),
            letterSpacing: 0.4,
          ),
        ),
      );

  Widget _iosCard({required Widget child, EdgeInsets? padding}) => Container(
        width: double.infinity,
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.035),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: child,
      );

  Widget _hairline() => Divider(
        height: 1,
        thickness: 0.6,
        color: Colors.black.withValues(alpha: 0.06),
      );

  Widget _buildMahalleSelectorTile(DeliveryZoneRule? zone) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_unsupportedSavedNeighborhood != null && selectedMahalle == null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    color: Color(0xFFDC2626), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Kayıtlı mahalleniz ($_unsupportedSavedNeighborhood) bu işletmenin hizmet bölgesinde değil! Aşağıdan hizmet verilen mahalle seçin.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: trendyolOrange.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(CupertinoIcons.location_solid,
                color: trendyolOrange, size: 18),
          ),
          title: Text(
            selectedMahalle ?? "Teslimat Mahallesi Seçin *",
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: selectedMahalle == null
                  ? Colors.black38
                  : const Color(0xFF1C1C1E),
              fontWeight:
                  selectedMahalle == null ? FontWeight.w600 : FontWeight.w800,
            ),
          ),
          subtitle: zone != null
              ? Text(
                  'Min ₺${zone.minOrder.toInt()} • Kurye ${_deliveryFee <= 0 ? "Ücretsiz" : "₺${_deliveryFee.toInt()}"} • ~${zone.estimatedMinutes} dk',
                  style: const TextStyle(
                      fontSize: 11.5,
                      color: _iosBlue,
                      fontWeight: FontWeight.w700),
                )
              : const Text(
                  'Mahallenize göre kurye ücreti ve min. sepet görünür',
                  style: TextStyle(fontSize: 11, color: Colors.black45),
                ),
          trailing: const Icon(CupertinoIcons.chevron_down,
              size: 16, color: Colors.black38),
          onTap: _showNeighborhoodPicker,
        ),
      ],
    );
  }

  Widget _buildZoneRuleFeedbackCard(DeliveryZoneRule zone) {
    if (!_meetsMinOrder) {
      final remaining = (_minOrderRequired - widget.totalAmount);
      final pct = (widget.totalAmount / _minOrderRequired).clamp(0.0, 1.0);
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.orange.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.info_rounded,
                    color: Colors.deepOrange, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${zone.neighborhood} için min. sepet tutarı ₺${zone.minOrder.toStringAsFixed(0)}',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w900,
                      fontSize: 12.5,
                      color: const Color(0xFF9A3412),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 7,
                backgroundColor: Colors.orange.shade100,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(Colors.deepOrange),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Sipariş verebilmek için sepetinize ₺${remaining.toStringAsFixed(2)} daha ürün eklemelisiniz.',
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF9A3412)),
            ),
          ],
        ),
      );
    }

    final freeThresholdMsg = zone.freeDeliveryOver > 0 &&
            zone.deliveryFee > 0 &&
            widget.totalAmount < zone.freeDeliveryOver
        ? ' • ₺${(zone.freeDeliveryOver - widget.totalAmount).toStringAsFixed(0)} daha eklerseniz kurye ücretsiz!'
        : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(CupertinoIcons.checkmark_seal_fill,
              color: _iosGreen, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${zone.neighborhood}: ~${zone.estimatedMinutes} dk teslimat • ${_deliveryFee <= 0 ? "Ücretsiz Kurye 🎉" : "Kurye ₺${_deliveryFee.toStringAsFixed(0)}"}$freeThresholdMsg',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF065F46),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iosInputField(
    TextEditingController controller,
    String hint,
    IconData icon,
    Color iconColor,
    TextInputType type, {
    int maxLines = 1,
    bool readOnly = false,
  }) {
    return Row(
      crossAxisAlignment:
          maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Padding(
          padding: EdgeInsets.only(top: maxLines > 1 ? 12 : 0),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 17),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: controller,
            keyboardType: type,
            maxLines: maxLines,
            readOnly: readOnly,
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: readOnly ? FontWeight.w800 : FontWeight.w600,
              color: readOnly
                  ? const Color(0xFF065F46)
                  : const Color(0xFF1C1C1E),
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: Colors.black38, fontSize: 13.5),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 13),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showNeighborhoodPicker() async {
    final servedSet = storeNeighborhoods.toSet();
    final unservedAll = pazarcikDeliveryNeighborhoods
        .where((m) => !servedSet.contains(m))
        .toList();
    String q = '';
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setMState) {
          final filtered = storeNeighborhoods
              .where((m) => q.isEmpty || m.toLowerCase().contains(q))
              .toList();
          final filteredUnserved = unservedAll
              .where((m) => q.isEmpty || m.toLowerCase().contains(q))
              .toList();
          return Container(
            height: MediaQuery.of(context).size.height * 0.84,
            decoration: const BoxDecoration(
              color: iosBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 14, 10, 12),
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
                                  fontSize: 18, fontWeight: FontWeight.w900),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(context),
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
                      if (filtered.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 4, bottom: 8),
                          child: Text(
                            '✅ HİZMET VERİLEN MAHALLELER (${filtered.length})',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF059669),
                            ),
                          ),
                        ),
                        ...filtered.map((neighborhood) {
                          final rule = _zoneRulesMap[neighborhood];
                          final isSel = selectedMahalle == neighborhood;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: ListTile(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                              title: Text(
                                neighborhood,
                                style: GoogleFonts.inter(
                                  fontWeight: isSel
                                      ? FontWeight.w900
                                      : FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: rule != null
                                  ? Text(
                                      'Min ₺${rule.minOrder.toInt()} • Kurye ${rule.deliveryFee <= 0 ? "Ücretsiz" : "₺${rule.deliveryFee.toInt()}"} • ~${rule.estimatedMinutes} dk',
                                      style: const TextStyle(
                                          fontSize: 11.5, color: _iosBlue),
                                    )
                                  : null,
                              trailing: isSel
                                  ? const Icon(
                                      CupertinoIcons.check_mark_circled_solid,
                                      color: trendyolOrange)
                                  : null,
                              onTap: () => Navigator.pop(context, neighborhood),
                            ),
                          );
                        }),
                      ],
                      if (filteredUnserved.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(
                              left: 4, top: 10, bottom: 8),
                          child: Text(
                            '🚫 HİZMET VERİLMEYEN MAHALLELER (${filteredUnserved.length})',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ),
                        ...filteredUnserved.map((neighborhood) {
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
                                title: Text(
                                  neighborhood,
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.black54,
                                    fontSize: 13.5,
                                  ),
                                ),
                                subtitle: const Text(
                                  'Bu işletme bu mahalleye teslimat yapmamaktadır',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFFDC2626),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                trailing: const Icon(CupertinoIcons.nosign,
                                    color: Color(0xFFDC2626), size: 18),
                                onTap: () {
                                  showCupertinoDialog(
                                    context: context,
                                    builder: (dCtx) => CupertinoAlertDialog(
                                      title:
                                          const Text('Teslimat Bölgesi Dışında'),
                                      content: Text(
                                          '${_storeDisplayName.isNotEmpty ? _storeDisplayName : "Bu işletme"} seçtiğiniz "$neighborhood" mahallesine şu an hizmet vermemektedir. Lütfen hizmet verilen mahallelerden birini seçin.'),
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
        selectedMahalle = picked;
        _unsupportedSavedNeighborhood = null;
      });
    }
  }

  Widget _buildOrderItemsAndTotalsCard() {
    return _iosCard(
      child: Column(
        children: [
          ...widget.cartItems.map(
            (item) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: trendyolOrange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${item.quantity}x',
                      style: GoogleFonts.inter(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          color: trendyolOrange),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.prodName,
                      style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                  ),
                  Text(
                    '₺${item.totalPrice.toStringAsFixed(2)}',
                    style: GoogleFonts.inter(
                        color: Colors.black87,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _hairline(),
          const SizedBox(height: 10),
          _totalRow('Ürünler Toplamı', '₺${widget.totalAmount.toStringAsFixed(2)}'),
          const SizedBox(height: 5),
          _totalRow(
            'Kurye / Teslimat Ücreti',
            _deliveryFee <= 0
                ? 'ÜCRETSİZ 🎉'
                : '₺${_deliveryFee.toStringAsFixed(2)}',
            valueColor: _deliveryFee <= 0 ? _iosGreen : Colors.black87,
          ),
          const SizedBox(height: 8),
          _hairline(),
          const SizedBox(height: 8),
          _totalRow(
            'Genel Toplam',
            '₺${_grandTotal.toStringAsFixed(2)}',
            bold: true,
            valueColor: trendyolOrange,
          ),
        ],
      ),
    );
  }

  Widget _totalRow(String label, String val,
      {bool bold = false, Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: bold ? 15 : 13,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
            color: bold ? const Color(0xFF1C1C1E) : Colors.black54,
          ),
        ),
        Text(
          val,
          style: GoogleFonts.inter(
            fontSize: bold ? 18 : 13.5,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w800,
            color: valueColor ?? const Color(0xFF1C1C1E),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomConfirmBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _deliveryFee > 0 ? "Kurye Dahil Toplam" : "Toplam Tutar",
                  style: const TextStyle(
                      color: Colors.black45,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600),
                ),
                Text(
                  "₺${_grandTotal.toStringAsFixed(2)}",
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: trendyolOrange,
                    letterSpacing: -0.5,
                  ),
                ),
              ],
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    _meetsMinOrder ? trendyolOrange : Colors.grey.shade400,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                elevation: 0,
              ),
              onPressed: isLoading ? null : _handleOrderConfirmation,
              icon: isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CupertinoActivityIndicator(color: Colors.white),
                    )
                  : const Icon(CupertinoIcons.checkmark_shield_fill, size: 18),
              label: const Text(
                "SİPARİŞİ ONAYLA",
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuccessDialog(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 34.0, horizontal: 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.check_mark_circled_solid,
                size: 88, color: _iosGreen),
            const SizedBox(height: 18),
            Text(
              "Harika! Siparişin Alındı",
              style: GoogleFonts.inter(
                  fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            const Text(
              "Pazarcık esnafı siparişinizi hazırlamaya başlıyor. Durum güncellemeleri telefonunuza otomatik sesli bildirim olarak gelecektir.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54, height: 1.4),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: trendyolOrange,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () =>
                    Navigator.of(context).popUntil((route) => route.isFirst),
                child: const Text(
                  "Ana Sayfaya Dön",
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 15),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
