import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../auth/phone_otp_page.dart';
import '../services/system_settings_service.dart';

/// Sipariş öncesinde telefon doğrulama durumu.
class VerifiedPhoneResult {
  final bool isVerified;
  final bool isPendingApproval;
  final String phoneNumber;
  final String fullName;
  final String email;

  const VerifiedPhoneResult({
    required this.isVerified,
    this.isPendingApproval = false,
    required this.phoneNumber,
    required this.fullName,
    required this.email,
  });
}

/// Sipariş sözleşmesinin her sipariş bazında okunup onaylandığına dair hukuki delil kaydı.
class OrderContractAcceptance {
  static const String currentVersion = 'TR-6502-MSY-6563-TBK-v2026.1';

  final String contractVersion;
  final String orderType; // 'market' | 'yemek'
  final String buyerUid;
  final String buyerName;
  final String buyerEmail;
  final String verifiedPhoneNumber;
  final String deliveryAddress;
  final String sellerId;
  final String sellerName;
  final String paymentMethod;
  final double totalAmount;
  final String itemsSummary;
  final int readDurationSeconds;
  final bool scrolledToBottom;
  final DateTime acceptedAtLocal;

  const OrderContractAcceptance({
    required this.contractVersion,
    required this.orderType,
    required this.buyerUid,
    required this.buyerName,
    required this.buyerEmail,
    required this.verifiedPhoneNumber,
    required this.deliveryAddress,
    required this.sellerId,
    required this.sellerName,
    required this.paymentMethod,
    required this.totalAmount,
    required this.itemsSummary,
    required this.readDurationSeconds,
    required this.scrolledToBottom,
    required this.acceptedAtLocal,
  });

  /// Sipariş belgesi içine gömülecek özet hukuki onay alanları.
  Map<String, dynamic> toOrderFields() => {
        'contractAccepted': true,
        'contractVersion': contractVersion,
        'contractAcceptedAt': FieldValue.serverTimestamp(),
        'contractScrolledToBottom': scrolledToBottom,
        'contractReadDurationSeconds': readDurationSeconds,
        'phoneVerifiedAtOrder': true,
        'verifiedPhoneNumber': verifiedPhoneNumber,
      };

  /// `order_contracts/{orderId}` koleksiyonuna yazılacak değiştirilemez yasal delil belgesi.
  Map<String, dynamic> toArchiveDocument({
    required String orderId,
    String? orderNumber,
  }) =>
      {
        'orderId': orderId,
        if (orderNumber != null && orderNumber.isNotEmpty)
          'orderNumber': orderNumber,
        'orderType': orderType,
        'contractVersion': contractVersion,
        'contractTitle':
            'Ön Bilgilendirme Formu ve Mesafeli Satış Sözleşmesi (6502 sy. TKHK / MSY / 6563 sy. ETK / 6098 sy. TBK)',
        'contractAccepted': true,
        'scrolledToBottom': scrolledToBottom,
        'readDurationSeconds': readDurationSeconds,
        'phoneVerified': true,
        'verifiedPhoneNumber': verifiedPhoneNumber,
        'buyerUid': buyerUid,
        'buyerName': buyerName,
        'buyerEmail': buyerEmail,
        'deliveryAddress': deliveryAddress,
        'sellerId': sellerId,
        'sellerName': sellerName,
        'paymentMethod': paymentMethod,
        'totalAmount': totalAmount,
        'itemsSummary': itemsSummary,
        'legalBasis': [
          '6502 sy. TKHK m. 11 ve m. 48',
          'Mesafeli Sözleşmeler Yönetmeliği m. 5, m. 6, m. 15/1-(c), m. 15/1-(ç)',
          '6563 sy. Elektronik Ticaretin Düzenlenmesi Hakkında Kanun m. 3 ve m. 4',
          '6098 sy. Türk Borçlar Kanunu m. 49, m. 106, m. 107 ve m. 112',
          '2004 sy. İcra ve İflas Kanunu (İlamsız İcra / Rücu Hakkı)',
          '5237 sy. Türk Ceza Kanunu m. 151, m. 157 ve m. 158 (Kasıtlı / Sistematik Sahte Sipariş)',
          '6100 sy. Hukuk Muhakemeleri Kanunu m. 193 (Elektronik Delil Sözleşmesi)',
          '6698 sy. Kişisel Verilerin Korunması Kanunu',
        ],
        'acceptedAtClientIso': acceptedAtLocal.toIso8601String(),
        'acceptedAt': FieldValue.serverTimestamp(),
      };
}

/// Sipariş öncesi telefon doğrulama kontrolü ve her siparişte zorunlu
/// okuma takipli Türk Ticaret / Tüketici / Borçlar Hukuku sözleşme yöneticisi.
class OrderLegalService {
  OrderLegalService._();

  /// Kullanıcının telefon numarasının SMS/Yönetici onaylı olup olmadığını denetler.
  static Future<VerifiedPhoneResult> checkPhoneVerification() async {
    final initialUser = FirebaseAuth.instance.currentUser;
    if (initialUser == null || initialUser.isAnonymous) {
      return const VerifiedPhoneResult(
        isVerified: false,
        phoneNumber: '',
        fullName: '',
        email: '',
      );
    }
    User activeUser = initialUser;

    try {
      await activeUser.reload();
      activeUser = FirebaseAuth.instance.currentUser ?? activeUser;
    } catch (_) {}

    String authPhone = (activeUser.phoneNumber ?? '').trim();
    if (authPhone.isEmpty) {
      for (final p in activeUser.providerData) {
        if (p.providerId == 'phone' && (p.phoneNumber ?? '').trim().isNotEmpty) {
          authPhone = p.phoneNumber!.trim();
          break;
        }
      }
    }
    final localPhone =
        SystemSettingsService.instance.getLocallyVerifiedPhone(activeUser.uid) ??
            '';
    String fullName = (activeUser.displayName ?? '').trim();
    String email = (activeUser.email ?? '').trim();
    bool docVerified = false;
    bool docPending = false;
    String docPhone = '';

    try {
      final doc = await FirebaseFirestore.instance
          .collection('customers')
          .doc(activeUser.uid)
          .get();
      if (doc.exists && doc.data() != null) {
        final d = doc.data()!;
        docVerified =
            d['phoneVerified'] == true || d['isPhoneVerified'] == true;
        docPending = d['phoneVerificationPending'] == true;
        docPhone = (d['phone'] ?? d['phoneNumber'] ?? '').toString().trim();
        final dn =
            (d['fullname'] ?? d['fullName'] ?? d['name'] ?? '').toString().trim();
        if (dn.isNotEmpty) fullName = dn;
        final de = (d['email'] ?? '').toString().trim();
        if (de.isNotEmpty) email = de;
      }
    } catch (_) {}

    final effectivePhone = authPhone.isNotEmpty
        ? authPhone
        : (localPhone.isNotEmpty ? localPhone : docPhone);
    final cleanDigits = effectivePhone.replaceAll(RegExp(r'[^0-9]'), '');
    final verified =
        (docVerified || authPhone.isNotEmpty || localPhone.isNotEmpty) &&
            cleanDigits.length >= 10;

    return VerifiedPhoneResult(
      isVerified: verified,
      isPendingApproval: !verified && docPending,
      phoneNumber: effectivePhone,
      fullName: fullName.isNotEmpty ? fullName : 'Pazarcık Portal Kullanıcısı',
      email: email,
    );
  }

  /// Telefonu onaylı olmayan kullanıcıya net uyarı + doğrudan doğrulama ekranı açar.
  /// Kullanıcı doğrulamayı tamamlayıp dönerse güncel [VerifiedPhoneResult] döner.
  static Future<VerifiedPhoneResult> ensureVerifiedPhone(
      BuildContext context) async {
    var status = await checkPhoneVerification();
    if (status.isVerified || !context.mounted) return status;

    final shouldVerify = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(CupertinoIcons.phone_badge_plus,
                  color: Colors.red.shade700, size: 22),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Telefon Doğrulaması Zorunlu',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              status.isPendingApproval
                  ? 'Telefon doğrulama talebiniz şu an yönetici onayı bekliyor. Yöneticimiz numaranızı onayladığı an sipariş verebilirsiniz (diğer tüm bölümleri kullanmaya devam edebilirsiniz).'
                  : 'Güvenli alışveriş, esnaf haklarının korunması ve sahte siparişlerin önlenmesi amacıyla yalnızca SMS/Yönetici onaylı telefon numarasına sahip üyeler sipariş verebilir.',
              style: const TextStyle(fontSize: 13.5, height: 1.45),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: status.isPendingApproval
                    ? const Color(0xFFEFF6FF)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: status.isPendingApproval
                      ? const Color(0xFFBFDBFE)
                      : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    status.isPendingApproval
                        ? Icons.hourglass_top_rounded
                        : Icons.verified_user_rounded,
                    color: status.isPendingApproval
                        ? const Color(0xFF2563EB)
                        : const Color(0xFFD97706),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      status.isPendingApproval
                          ? 'Onayınız tamamlandığında bildirim alacaksınız. İsterseniz başka bir numarayla SMS doğrulamayı tekrar deneyebilirsiniz.'
                          : 'Numaranızı 1 dakikada doğruladıktan sonra sepetiniz kaybolmadan siparişinizi tamamlayabilirsiniz.',
                      style: TextStyle(
                          fontSize: 12,
                          color: status.isPendingApproval
                              ? const Color(0xFF1E3A8A)
                              : const Color(0xFF92400E),
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.sms_rounded, size: 18),
            label: const Text('Telefonu Şimdi Doğrula',
                style: TextStyle(fontWeight: FontWeight.w800)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF5D3EBC),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );

    if (shouldVerify == true && context.mounted) {
      await Navigator.push(
        context,
        CupertinoPageRoute(
          builder: (_) => const PhoneOtpPage(verifyOnly: true),
        ),
      );
      status = await checkPhoneVerification();
    }
    return status;
  }

  /// Her siparişte taze olarak açılan, sonuna kadar kaydırılmadan onaylanamayan
  /// Türk Tüketici, E-Ticaret ve Borçlar Hukuku sözleşme penceresini açar.
  static Future<OrderContractAcceptance?> showContractPopup(
    BuildContext context, {
    required String orderType, // 'market' | 'yemek'
    required String buyerUid,
    required String buyerName,
    required String buyerEmail,
    required String verifiedPhoneNumber,
    required String deliveryAddress,
    required String sellerId,
    required String sellerName,
    required String paymentMethod,
    required double totalAmount,
    required List<String> itemLines,
    String? orderCode,
  }) {
    return showDialog<OrderContractAcceptance>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _OrderLegalContractDialog(
        orderType: orderType,
        buyerUid: buyerUid,
        buyerName: buyerName,
        buyerEmail: buyerEmail,
        verifiedPhoneNumber: verifiedPhoneNumber,
        deliveryAddress: deliveryAddress,
        sellerId: sellerId,
        sellerName: sellerName,
        paymentMethod: paymentMethod,
        totalAmount: totalAmount,
        itemLines: itemLines,
        orderCode: orderCode,
      ),
    );
  }

  /// Onaylanan sözleşmeyi `order_contracts/{orderId}` koleksiyonuna kalıcı delil olarak kaydeder.
  static Future<void> archiveContract({
    required String orderId,
    required OrderContractAcceptance acceptance,
    String? orderNumber,
  }) async {
    try {
      await FirebaseFirestore.instance
          .collection('order_contracts')
          .doc(orderId)
          .set(acceptance.toArchiveDocument(
            orderId: orderId,
            orderNumber: orderNumber,
          ));
    } catch (e) {
      debugPrint('order_contracts arşivleme hatası: $e');
    }
  }
}

/// Checkout ekranlarında kullanıcının telefon onay durumunu gösteren şık kart.
class CheckoutPhoneStatusBanner extends StatelessWidget {
  final bool isLoading;
  final VerifiedPhoneResult? status;
  final VoidCallback onVerifyPressed;

  const CheckoutPhoneStatusBanner({
    super.key,
    required this.isLoading,
    required this.status,
    required this.onVerifyPressed,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Row(
          children: [
            CupertinoActivityIndicator(radius: 9),
            SizedBox(width: 10),
            Text('Telefon doğrulama durumu kontrol ediliyor...',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      );
    }

    final verified = status?.isVerified == true;
    if (verified) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: Row(
          children: [
            const Icon(Icons.verified_rounded,
                color: Color(0xFF059669), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SMS Onaylı Telefon Numarası',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF065F46),
                    ),
                  ),
                  Text(
                    '${status!.phoneNumber} • Sipariş vermeye uygun',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF047857),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFECACA), width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.gpp_maybe_rounded,
                  color: Color(0xFFDC2626), size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Telefon Doğrulaması Gerekli',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: const Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Sipariş verebilmek için telefon numaranızın SMS ile doğrulanmış olması zorunludur. Doğrulanmamış hesaplarla sipariş oluşturulamaz.',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF7F1D1D),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onVerifyPressed,
              icon: const Icon(Icons.sms_rounded, size: 17),
              label: const Text(
                'Telefon Numaramı Şimdi Doğrula',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 11),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderLegalContractDialog extends StatefulWidget {
  final String orderType;
  final String buyerUid;
  final String buyerName;
  final String buyerEmail;
  final String verifiedPhoneNumber;
  final String deliveryAddress;
  final String sellerId;
  final String sellerName;
  final String paymentMethod;
  final double totalAmount;
  final List<String> itemLines;
  final String? orderCode;

  const _OrderLegalContractDialog({
    required this.orderType,
    required this.buyerUid,
    required this.buyerName,
    required this.buyerEmail,
    required this.verifiedPhoneNumber,
    required this.deliveryAddress,
    required this.sellerId,
    required this.sellerName,
    required this.paymentMethod,
    required this.totalAmount,
    required this.itemLines,
    this.orderCode,
  });

  @override
  State<_OrderLegalContractDialog> createState() =>
      _OrderLegalContractDialogState();
}

class _OrderLegalContractDialogState extends State<_OrderLegalContractDialog> {
  final ScrollController _scrollCtrl = ScrollController();
  late final DateTime _openedAt;

  double _readProgress = 0.0;
  bool _reachedBottom = false;
  bool _acceptedCheckbox = false;

  @override
  void initState() {
    super.initState();
    _openedAt = DateTime.now();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkInitialExtent());
  }

  void _checkInitialExtent() {
    if (!_scrollCtrl.hasClients) return;
    final max = _scrollCtrl.position.maxScrollExtent;
    if (max <= 10) {
      setState(() {
        _readProgress = 1.0;
        _reachedBottom = true;
      });
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final max = pos.maxScrollExtent;
    if (max <= 0) {
      if (!_reachedBottom) {
        setState(() {
          _readProgress = 1.0;
          _reachedBottom = true;
        });
      }
      return;
    }
    final pct = (pos.pixels / max).clamp(0.0, 1.0);
    final atEnd = pos.pixels >= max - 28;
    if ((pct - _readProgress).abs() > 0.015 || (atEnd && !_reachedBottom)) {
      setState(() {
        if (pct > _readProgress) _readProgress = pct;
        if (atEnd) {
          _readProgress = 1.0;
          _reachedBottom = true;
        }
      });
    }
  }

  void _scrollToBottomSmoothly() {
    if (!_scrollCtrl.hasClients) return;
    _scrollCtrl.animateTo(
      _scrollCtrl.position.maxScrollExtent,
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.day)}.${two(dt.month)}.${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  void _confirmAndClose() {
    if (!_reachedBottom || !_acceptedCheckbox) return;
    final now = DateTime.now();
    final duration = now.difference(_openedAt).inSeconds;
    Navigator.pop(
      context,
      OrderContractAcceptance(
        contractVersion: OrderContractAcceptance.currentVersion,
        orderType: widget.orderType,
        buyerUid: widget.buyerUid,
        buyerName: widget.buyerName,
        buyerEmail: widget.buyerEmail,
        verifiedPhoneNumber: widget.verifiedPhoneNumber,
        deliveryAddress: widget.deliveryAddress,
        sellerId: widget.sellerId,
        sellerName: widget.sellerName,
        paymentMethod: widget.paymentMethod,
        totalAmount: widget.totalAmount,
        itemsSummary: widget.itemLines.join(' | '),
        readDurationSeconds: duration < 1 ? 1 : duration,
        scrolledToBottom: _reachedBottom,
        acceptedAtLocal: now,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxH = media.size.height * 0.88;
    final maxW = media.size.width > 640 ? 600.0 : media.size.width * 0.94;
    final isMarket = widget.orderType == 'market';
    final categoryLabel =
        isMarket ? 'Online Market / Gıda ve Tüketim Ürünleri' : 'Yemek / Hazır Gıda Siparişi';
    final percentText = (_readProgress * 100).round();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH, maxWidth: maxW),
        child: Column(
          children: [
            // ── Başlık ve Okuma Takip Çubuğu ──
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.gavel_rounded,
                            color: Color(0xFFFDE047), size: 22),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ön Bilgilendirme & Mesafeli Satış Sözleşmesi',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '6502 sy. TKHK • MSY • 6563 sy. ETK • 6098 sy. TBK',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 11,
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
                        tooltip: 'Vazgeç',
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(
                        _reachedBottom
                            ? Icons.check_circle_rounded
                            : Icons.swipe_vertical_rounded,
                        size: 15,
                        color: _reachedBottom
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFDE047),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _reachedBottom
                              ? 'Sözleşmenin tamamı okundu — artık onaylayabilirsiniz.'
                              : 'Onaylamak için sözleşmeyi sonuna kadar okuyup kaydırın (%$percentText)',
                          style: TextStyle(
                            color: _reachedBottom
                                ? const Color(0xFF6EE7B7)
                                : const Color(0xFFFEF08A),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: _readProgress,
                      minHeight: 6,
                      backgroundColor: Colors.white.withValues(alpha: 0.18),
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

            // ── Kaydırılabilir Sözleşme İçeriği ──
            Expanded(
              child: Stack(
                children: [
                  Scrollbar(
                    controller: _scrollCtrl,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Caydırıcı Hukuki Uyarı Kutusu
                          Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: const Color(0xFFFCA5A5), width: 1.4),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.warning_amber_rounded,
                                        color: Color(0xFFDC2626), size: 20),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        'ÖNEMLİ HUKUKİ UYARI — CAYMA İSTİSNASI & İPTAL YAPTIRIMI',
                                        style: GoogleFonts.inter(
                                          color: const Color(0xFF991B1B),
                                          fontWeight: FontWeight.w900,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  '• Bu siparişi onaylayarak 6502 sayılı Kanun ve Mesafeli Sözleşmeler Yönetmeliği uyarınca ÖDEME YÜKÜMLÜLÜĞÜ altına girersiniz.\n'
                                  '• Gıda, yemek ve çabuk bozulabilen/son kullanma tarihi geçebilecek market ürünlerinde Mesafeli Sözleşmeler Yönetmeliği m. 15/1-(c) gereğince CAYMA HAKKI BULUNMAZ.\n'
                                  '• Sipariş hazırlanmaya başladıktan veya kuryeye verildikten sonra keyfi iptal, telefonlara cevap vermeme, kapıda teslim almama veya sahte sipariş hâlinde; SMS onaylı telefonunuz, kullanıcı kaydınız ve zaman damgalı onay logunuz esas alınarak 6098 sayılı TBK m. 112 & İİK uyarınca ürün/kurye zararının tazmini, icra takibi, hesap kalıcı engellemesi ve kasıtlı/sistematik sahte siparişlerde TCK kapsamında savcılık başvurusu yapılır.',
                                  style: TextStyle(
                                    fontSize: 12.2,
                                    color: Color(0xFF7F1D1D),
                                    height: 1.45,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Dinamik Taraf & Sipariş Bilgileri Tablosu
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
                                  'SİPARİŞ VE TARAFLAR ÖZETİ',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 12,
                                    color: const Color(0xFF1E293B),
                                  ),
                                ),
                                const Divider(height: 14),
                                _infoRow('Tarih / Saat',
                                    _formatDateTime(_openedAt)),
                                if (widget.orderCode != null &&
                                    widget.orderCode!.isNotEmpty)
                                  _infoRow('Sipariş Kodu', widget.orderCode!),
                                _infoRow('Sözleşme Sürümü',
                                    OrderContractAcceptance.currentVersion),
                                _infoRow('Satıcı / İşletme', widget.sellerName),
                                _infoRow('Aracı Hizmet Sağlayıcı',
                                    'Pazarcık Portal Dijital Platformu'),
                                _infoRow('Alıcı (Tüketici)', widget.buyerName),
                                _infoRow('SMS Onaylı Telefon',
                                    '${widget.verifiedPhoneNumber} (Doğrulanmış)'),
                                _infoRow(
                                    'Teslimat Adresi', widget.deliveryAddress),
                                _infoRow('Sipariş Kapsamı', categoryLabel),
                                _infoRow('Ödeme Yöntemi', widget.paymentMethod),
                                _infoRow(
                                  'Vergiler Dahil Toplam',
                                  '₺${widget.totalAmount.toStringAsFixed(2)}',
                                  boldValue: true,
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Sipariş Ürünleri:',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.black87,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                ...widget.itemLines.map(
                                  (line) => Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: Text(
                                      '• $line',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.black87,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Yasal Maddeler (En az 12 punto okunabilirlik standardı — MSY m. 6)
                          _article(
                            'MADDE 1 — KONU VE YASAL DAYANAK',
                            'İşbu Ön Bilgilendirme Formu ve Mesafeli Satış Sözleşmesi ("Sözleşme"); Alıcı\'nın Pazarcık Portal üzerinden elektronik ortamda siparişini verdiği yukarıda nitelikleri ve vergiler dâhil satış bedeli belirtilen ürünlerin satışı ve teslimi ile ilgili olarak, 6502 sayılı Tüketicinin Korunması Hakkında Kanun ("TKHK") m. 48, 27.11.2014 tarihli ve 29188 sayılı Resmî Gazete\'de yayımlanan Mesafeli Sözleşmeler Yönetmeliği ("MSY") m. 5-6 ve m. 15, 6563 sayılı Elektronik Ticaretin Düzenlenmesi Hakkında Kanun ("ETK") ve 6098 sayılı Türk Borçlar Kanunu ("TBK") hükümleri gereğince tarafların hak ve yükümlülüklerini düzenler.',
                          ),
                          _article(
                            'MADDE 2 — ARACI HİZMET SAĞLAYICI STATÜSÜ (6563 SY. ETK)',
                            'Pazarcık Portal, 6563 sayılı Elektronik Ticaretin Düzenlenmesi Hakkında Kanun uyarınca "Aracı Hizmet Sağlayıcı" sıfatına sahiptir. Sipariş konusu ürünlerin hazırlanması, kalitesi, son kullanma tarihi, fiyatlandırılması, fiş/fatura düzenlenmesi ve teslimi doğrudan Satıcı işletmenin sorumluluğundadır. Platform, taraflar arasındaki sözleşmenin elektronik ortamda kurulmasını ve kayıt altına alınmasını teknik olarak sağlar.',
                          ),
                          _article(
                            'MADDE 3 — ÖDEME YÜKÜMLÜLÜĞÜ VE SİPARİŞİN BAĞLAYICILIĞI (MSY m. 6)',
                            'Alıcı; sipariş konusu ürünlerin temel nitelikleri, vergiler dâhil toplam satış fiyatı (₺${widget.totalAmount.toStringAsFixed(2)}), teslimat masrafı ve seçtiği ödeme yöntemi (${widget.paymentMethod}) hakkında eksiksiz bilgilendirildiğini, bu sözleşmeyi onaylamasıyla birlikte kesin bir ÖDEME VE TESLİM ALMA YÜKÜMLÜLÜĞÜ altına girdiğini gayrikabili rücu kabul ve beyan eder. Sipariş onayı anında sistemde kayıtlı SMS onaylı telefon numarası (${widget.verifiedPhoneNumber}) üzerinden alıcı kimliği eşleştirilir.',
                          ),
                          _article(
                            'MADDE 4 — CAYMA HAKKININ İSTİSNALARI (MSY MADDE 15/1-c ve 15/1-ç)',
                            'Mesafeli Sözleşmeler Yönetmeliği\'nin 15. maddesinin birinci fıkrasının (c) bendi uyarınca "çabuk bozulabilen veya son kullanma tarihi geçebilecek malların teslimine ilişkin sözleşmelerde" (sıcak/soğuk yemekler, günlük hazırlanan gıdalar, taze meyve-sebze, et, süt, şarküteri, fırın ve soğuk zincir ürünleri) ve (ç) bendi uyarınca "tesliminden sonra ambalaj, bant, mühür, paket gibi koruyucu unsurları açılmış ve iadesi sağlık ve hijyen açısından uygun olmayan mallarda" ALICININ 14 GÜNLÜK CAYMA HAKKI BULUNMAMAKTADIR.\n\n'
                            'Alıcının 6502 sayılı TKHK m. 11 kapsamındaki "ayıplı mal" (bozuk, son kullanma tarihi geçmiş, yanlış veya eksik ürün) hakları her zaman saklıdır; ancak ürün ayıplı olmadığı hâlde "vazgeçtim" gerekçesiyle keyfi iade veya teslim almama yapılamaz.',
                          ),
                          _article(
                            'MADDE 5 — KEYFİ İPTAL, KAPIDA TESLİM ALMAMA VE ZARARIN TAZMİNİ (6098 SY. TBK m. 106, m. 107, m. 112 ve m. 49)',
                            '1) Satıcı tarafından sipariş onaylanıp hazırlanmaya başlandıktan veya kuryeye teslim edildikten sonra Alıcı tarafından haklı bir sebep olmaksızın siparişin iptal edilmek istenmesi, teslimat adresinde bulunulmaması, telefonlara yanıt verilmemesi veya kapıda ödeme/teslimatın reddedilmesi hâlinde; Alıcı 6098 sayılı Türk Borçlar Kanunu m. 106-107 (Alacaklının Temerrüdü) ve m. 112 (Borca Aykırılık) uyarınca sözleşmeye aykırı davranmış sayılır.\n\n'
                            '2) Bu durumda hazırlanan ve hijyen/bozulma nedeniyle yeniden satılamayan ürünlerin bedeli ile kurye/teslimat masraflarından oluşan doğrudan maddi zarar Alıcı\'ya aittir. Satıcı ve/veya zarara uğrayan işletme; bu alacağın tahsili için 2004 sayılı İcra ve İflas Kanunu (İİK) uyarınca ilamsız icra takibi başlatma ve TBK m. 49 / m. 112 gereğince yasal faizi, icra harçları ve avukatlık vekâlet ücretiyle birlikte tazminat talep etme hakkını saklı tutar.',
                          ),
                          _article(
                            'MADDE 6 — SAHTE SİPARİŞ, KÖTÜYE KULLANIM VE CEZAİ SORUMLULUK BİLDİRİMİ (5237 SY. TCK)',
                            'Başkasına ait kimlik, adres veya telefon bilgileri kullanılarak yahut aldatıcı/hileli davranışlarla sistematik biçimde sahte sipariş verilmesi, esnafın veya kuryenin kasten zarara uğratılması hâlinde; ilgili durum basit bir özel hukuk uyuşmazlığı olmaktan çıkar. Bu tür eylemlerde Pazarcık Portal ve mağdur işletme; kullanıcının SMS onaylı telefon numarası, kimlik/üyelik kaydı, teslimat adresi ve onay zaman damgası kayıtlarını 5237 sayılı Türk Ceza Kanunu\'nun ilgili hükümleri (TCK m. 157-158 Bilişim Sistemleri Aracılığıyla Dolandırıcılık, TCK m. 151 Mala Zarar Verme ve ilgili ceza hükümleri) uyarınca Cumhuriyet Başsavcılığına suç duyurusu ve delil olarak sunma hakkına sahiptir.',
                          ),
                          _article(
                            'MADDE 7 — PLATFORM İDARİ YAPTIRIMLARI',
                            'Keyfi iptal, kapıda ürünü teslim almama, kuryeyi asılsız yere yönlendirme veya sahte sipariş tespiti hâlinde Pazarcık Portal önceden ihtara gerek olmaksızın:\n'
                            '• Kullanıcının "Kapıda Nakit / Kapıda Kredi Kartı" ödeme yetkisini kalıcı olarak kapatabilir,\n'
                            '• Kullanıcı hesabını, SMS onaylı telefon numarasını ve teslimat adresini risk/kara listeye alarak yeni sipariş vermesini engelleyebilir,\n'
                            '• Üyeliği tek taraflı askıya alabilir veya kalıcı olarak feshedebilir.',
                          ),
                          _article(
                            'MADDE 8 — ELEKTRONİK DELİL SÖZLEŞMESİ (6100 SY. HMK MADDE 193)',
                            'Taraflar; işbu Sözleşmenin Alıcı tarafından sonuna kadar kaydırılarak okunduğuna ve elektronik ortamda onaylandığına ilişkin Pazarcık Portal sunucu kayıtlarının, okuma süresinin, SMS ile doğrulanmış telefon numarasının, sipariş içeriğinin ve zaman damgalı `order_contracts` arşiv kaydının 6100 sayılı Hukuk Muhakemeleri Kanunu\'nun 193. maddesi uyarınca geçerli, bağlayıcı ve kesin delil teşkil edeceğini kabul ederler.',
                          ),
                          _article(
                            'MADDE 9 — KİŞİSEL VERİLERİN KORUNMASI (6698 SY. KVKK) VE YETKİLİ MERCİLER',
                            'Alıcı\'ya ait ad-soyad, SMS onaylı telefon numarası, adres ve sözleşme onay kayıtları; 6698 sayılı KVKK m. 5/2-(c) ve (ç) bentleri uyarınca sözleşmenin kurulması, siparişin teslimi, hukuki güvenliğin sağlanması ve yasal hakların tesisi amaçlarıyla işlenir ve mevzuat süresi boyunca saklanır.\n\n'
                            'İşbu Sözleşmeden doğabilecek uyuşmazlıklarda; Ticaret Bakanlığı tarafından her yıl belirlenen parasal sınırlar dâhilinde Alıcı\'nın veya Satıcı\'nın yerleşim yerindeki Tüketici Hakem Heyetleri, bu sınırların üzerindeki uyuşmazlıklarda ise Kahramanmaraş / Pazarcık Tüketici Mahkemeleri, Genel Hukuk Mahkemeleri ve İcra Daireleri yetkilidir.',
                          ),

                          // Sonu gösteren görsel rozet
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: const Color(0xFF6EE7B7)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.verified_rounded,
                                    color: Color(0xFF059669), size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Sözleşme metninin sonuna ulaştınız. Aşağıdaki onay kutusunu işaretleyerek siparişinizi hukuken geçerli şekilde tamamlayabilirsiniz.',
                                    style: GoogleFonts.inter(
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF065F46),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Sona kaydırmadıysa altta yüzen yönlendirme hapı
                  if (!_reachedBottom)
                    Positioned(
                      right: 14,
                      bottom: 10,
                      child: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(999),
                        color: const Color(0xFF312E81),
                        child: InkWell(
                          onTap: _scrollToBottomSmoothly,
                          borderRadius: BorderRadius.circular(999),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.arrow_downward_rounded,
                                    color: Color(0xFFFDE047), size: 15),
                                SizedBox(width: 5),
                                Text(
                                  'Okumaya Devam Et',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // ── Alt Onay Kutusu ve Bağlayıcı Onay Butonu ──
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
                        ? () => setState(
                            () => _acceptedCheckbox = !_acceptedCheckbox)
                        : () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'Lütfen önce sözleşme metnini sonuna kadar okuyup kaydırın.'),
                                backgroundColor: Colors.orange,
                                behavior: SnackBarBehavior.floating,
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: !_reachedBottom
                            ? Colors.grey.shade100
                            : (_acceptedCheckbox
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFFFFBEB)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: !_reachedBottom
                              ? Colors.grey.shade300
                              : (_acceptedCheckbox
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFF59E0B)),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 24,
                            height: 24,
                            child: Checkbox(
                              value: _acceptedCheckbox,
                              activeColor: const Color(0xFF059669),
                              onChanged: _reachedBottom
                                  ? (v) => setState(
                                      () => _acceptedCheckbox = v ?? false)
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _reachedBottom
                                  ? 'Ön Bilgilendirme Formu ve Mesafeli Satış Sözleşmesi\'ni sonuna kadar okudum; cayma istisnalarını, ödeme yükümlülüğümü ve keyfi iptal/sahte sipariş hâlindeki hukuki yaptırımları kabul ve beyan ediyorum.'
                                  : 'Onay kutusunu aktif etmek için yukarıdaki sözleşmeyi sonuna kadar okuyup kaydırın.',
                              style: TextStyle(
                                fontSize: 11.8,
                                height: 1.35,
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
                                borderRadius: BorderRadius.circular(13)),
                          ),
                          child: const Text('Vazgeç',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 5,
                        child: ElevatedButton.icon(
                          onPressed: (_reachedBottom && _acceptedCheckbox)
                              ? _confirmAndClose
                              : null,
                          icon: const Icon(Icons.verified_user_rounded,
                              size: 18),
                          label: Text(
                            'Okudum, Onaylıyorum • ₺${widget.totalAmount.toStringAsFixed(2)}',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w900,
                              fontSize: 12.5,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            disabledBackgroundColor: Colors.grey.shade300,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13)),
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

  Widget _infoRow(String label, String value, {bool boldValue = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(
              '$label:',
              style: const TextStyle(
                fontSize: 11.5,
                color: Colors.black54,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11.8,
                color: boldValue ? const Color(0xFF059669) : Colors.black87,
                fontWeight: boldValue ? FontWeight.w900 : FontWeight.w700,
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
              fontSize: 12.5,
              fontWeight: FontWeight.w900,
              color: const Color(0xFF1E1B4B),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            body,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: Color(0xFF1F2937),
            ),
          ),
        ],
      ),
    );
  }
}
