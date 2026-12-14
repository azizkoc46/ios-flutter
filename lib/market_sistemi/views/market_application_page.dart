// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pazarcik_portal/admin/admin_notification_service.dart';
import '../market_categories.dart';

/// Online Market Başvuru & Entegrasyon Sayfası
///
/// Yemek/Restoran başvuru sistemiyle birebir aynı onay akışını kullanır:
/// - Doğrudan market açmaz, başvuruyu yönetici onayına (`corporate_seller_applications`) gönderir.
/// - Bekleyen başvurusu olan kullanıcıya "Başvurunuz İnceleniyor" ekranını gösterir.
class MarketApplicationPage extends StatefulWidget {
  const MarketApplicationPage({super.key});

  @override
  State<MarketApplicationPage> createState() => _MarketApplicationPageState();
}

class _MarketApplicationPageState extends State<MarketApplicationPage> {
  static const Color _brandPurple = Color(0xFF5D3EBC);

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _mapLinkCtrl = TextEditingController();
  final _ibanCtrl = TextEditingController();
  final _ibanHolderCtrl = TextEditingController();
  final _contractScrollCtrl = ScrollController();

  String _selectedBank = kTurkishBanks.first;
  bool _agreed = false;
  bool _loading = false;
  bool _checkingExisting = true;
  bool _hasPendingApp = false;
  String _pendingStoreName = '';

  static const String _contractText = """
PAZARCIK PORTAL ÜCRETSİZ ONLİNE MARKET İŞ ORTAKLIĞI SÖZLEŞMESİ

MADDE 1: TARAFLAR VE KONU
Bu sözleşme, Pazarcık Portal (Platform) ile Platform üzerinde online market mağazası açmak isteyen İşletme/Market (Esnaf) arasında akdedilmiştir.

MADDE 2: YÖNETİCİ ONAYI VE AKTİVASYON
Market başvurusu doğrudan aktif olmaz; Pazarcık Portal Yönetimi tarafından incelenip onaylandıktan sonra mağaza yayına alınır ve esnaf paneli açılır.

MADDE 3: %0 KOMİSYON VE FİNANSAL SORUMLULUK
Pazarcık Portal, online market siparişleri için %0 komisyon uygular. Ürün tazeliği, son kullanma tarihleri, fiyat doğruluğu, teslimat ve IBAN/kapıda ödeme tahsilat sorumluluğu tamamen Market Esnafına aittir.

MADDE 4: MÜŞTERİ MEMNUNİYETİ VE SIRA SİSTEMİ
Esnaf, gelen siparişleri sıraya göre zamanında hazırlamayı, stok bilgisini güncel tutmayı ve teslimattan sonra müşterilerin yapacağı puanlama ve yorum kurallarına uymayı kabul eder.
""";

  @override
  void initState() {
    super.initState();
    _checkExistingApplication();
  }

  Future<void> _checkExistingApplication() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      if (mounted) setState(() => _checkingExisting = false);
      return;
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('corporate_seller_applications')
          .where('userId', isEqualTo: user.uid)
          .limit(20)
          .get();

      for (final d in snap.docs) {
        final m = d.data();
        final isMkt = m['applicationType'] == 'market' ||
            m['storeType'] == 'market' ||
            m['role'] == 'market_pending';
        final st = (m['status'] ?? m['applicationStatus'] ?? 'pending')
            .toString()
            .toLowerCase();
        if (isMkt && st == 'pending') {
          _hasPendingApp = true;
          _pendingStoreName =
              (m['storeName'] ?? m['businessName'] ?? 'Marketiniz').toString();
          break;
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _checkingExisting = false);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _taxCtrl.dispose();
    _addressCtrl.dispose();
    _mapLinkCtrl.dispose();
    _ibanCtrl.dispose();
    _ibanHolderCtrl.dispose();
    _contractScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_agreed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lütfen market iş ortaklığı sözleşmesini okuyup onaylayın.'),
          backgroundColor: Colors.orange,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Başvuru yapmak için önce giriş yapmalısınız.'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      final storeName = _nameCtrl.text.trim();
      final phone = _phoneCtrl.text.trim();
      final address = _addressCtrl.text.trim();
      final iban = _ibanCtrl.text.trim().toUpperCase();

      final docRef = await FirebaseFirestore.instance
          .collection('corporate_seller_applications')
          .add({
        'userId': user.uid,
        'uid': user.uid,
        'applicationType': 'market',
        'storeType': 'market',
        'role': 'market_pending',
        'storeName': storeName,
        'businessName': storeName,
        'storePhone': phone,
        'phone': phone,
        'taxNumber': _taxCtrl.text.trim(),
        'storeAddress': address,
        'address': address,
        'storeMapLink': _mapLinkCtrl.text.trim(),
        'ibanNumber': iban,
        'bankName': _selectedBank,
        'ibanHolderName': _ibanHolderCtrl.text.trim(),
        'acceptIban': iban.replaceAll(' ', '').length >= 16,
        'status': 'pending',
        'applicationStatus': 'pending',
        'isApproved': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Kullanıcı belgesinde market başvuru durumunu beklemede işaretle
      try {
        await FirebaseFirestore.instance
            .collection('customers')
            .doc(user.uid)
            .set({
          'marketStatus': 'pending',
          'marketApplicationStoreName': storeName,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}

      await FirebaseFirestore.instance
          .collection('admin_notifications_log')
          .add({
        'title': '🛒 Yeni Online Market Başvurusu: $storeName',
        'body':
            '$phone • $address — Yönetim Merkezi > Bekleyenler sekmesinden onaylayabilirsiniz.',
        'type': 'business_apply',
        'docId': docRef.id,
        'seen': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await AdminNotificationService.instance.notifyAdmin(
        title: '🛒 Yeni Market Başvurusu (Onay Bekliyor)',
        body: '$storeName ($phone) online market açmak için başvurdu.',
        type: AdminNotifType.businessApply,
        docId: docRef.id,
      );

      if (!mounted) return;
      setState(() {
        _hasPendingApp = true;
        _pendingStoreName = storeName;
      });
      await showCupertinoDialog(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('Başvurunuz Onaya Gönderildi ⏳'),
          content: Text(
            '"$storeName" online market başvurunuz yönetici onayına iletildi.\n\nYöneticimiz başvurunuzu inceleyip onayladığında bildirim alacaksınız ve "Online Marketimi Yönet" paneliniz otomatik olarak açılacaktır.',
          ),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              child: const Text('Tamam'),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Hata: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: AppBar(
        title: const Text('Online Market Başvurusu',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0.5,
      ),
      body: _checkingExisting
          ? const Center(child: CupertinoActivityIndicator(radius: 14))
          : _hasPendingApp
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Colors.amber.shade200),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade50,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(CupertinoIcons.hourglass,
                                color: Colors.orange, size: 42),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Market Başvurunuz İnceleniyor',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                                fontSize: 18, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '"$_pendingStoreName" için yaptığınız online market başvurusu yönetici onayındadır.\n\nOnaylandığında profilinizde "Online Marketimi Yönet" paneli otomatik açılacak ve size bildirim gelecektir.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 13,
                                color: Colors.black54,
                                height: 1.45),
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: () => Navigator.pop(context),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _brandPurple,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14)),
                              ),
                              child: const Text('Geri Dön',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [_brandPurple, Color(0xFF7C3AED)],
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '🛒 Pazarcık Online Market Başvurusu',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              '• Başvurunuz yönetici onayına düşer, onay sonrası mağazanız açılır\n• %0 Komisyon • Kamera barkod okuyucu + Yapay Zeka ürün tanıma\n• Kapıda Nakit, Kredi Kartı ve IBAN tahsilatı • Canlı kurye & sıra takibi',
                              style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  height: 1.4),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _field(_nameCtrl, 'Market / Bakkal / Manav Adı *',
                          CupertinoIcons.building_2_fill,
                          required: true),
                      const SizedBox(height: 12),
                      _field(_phoneCtrl, 'İşletme Telefon Numarası *',
                          CupertinoIcons.phone_fill,
                          required: true, keyboardType: TextInputType.phone),
                      const SizedBox(height: 12),
                      _field(_taxCtrl, 'Vergi Numarası / TC Kimlik No *',
                          CupertinoIcons.doc_plaintext,
                          required: true),
                      const SizedBox(height: 12),
                      _field(_addressCtrl, 'Açık İşletme Adresi *',
                          CupertinoIcons.location_solid,
                          required: true, maxLines: 2),
                      const SizedBox(height: 12),
                      _field(_mapLinkCtrl,
                          'Google Haritalar Konum Linki (Opsiyonel)',
                          CupertinoIcons.map_pin_ellipse),
                      const SizedBox(height: 18),
                      Text(
                        'IBAN / HAVALE BİLGİLERİ (OPSİYONEL — SONRA DA EKLENEBİLİR)',
                        style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Colors.black54),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: _selectedBank,
                        decoration: InputDecoration(
                          labelText: 'Banka Adı',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        items: kTurkishBanks
                            .map((b) =>
                                DropdownMenuItem(value: b, child: Text(b)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _selectedBank = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      _field(_ibanHolderCtrl, 'Hesap Sahibi Ad Soyad',
                          CupertinoIcons.person_fill),
                      const SizedBox(height: 10),
                      _field(_ibanCtrl, 'IBAN Numarası (TR...)',
                          Icons.account_balance),
                      const SizedBox(height: 16),
                      Text(
                        'MARKET İŞ ORTAKLIĞI SÖZLEŞMESİ',
                        style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Colors.black54),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 150,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: SingleChildScrollView(
                          controller: _contractScrollCtrl,
                          child: const Text(
                            _contractText,
                            style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.black87,
                                height: 1.45),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        value: _agreed,
                        onChanged: (v) => setState(() => _agreed = v == true),
                        activeColor: _brandPurple,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Yukarıdaki Pazarcık Portal Market İş Ortaklığı Sözleşmesini okudum ve yönetici onayı sürecini kabul ediyorum.',
                          style: TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton.icon(
                          onPressed: _loading ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _brandPurple,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                          ),
                          icon: _loading
                              ? const CupertinoActivityIndicator(
                                  color: Colors.white)
                              : const Icon(CupertinoIcons.paperplane_fill),
                          label: Text(
                            _loading
                                ? 'Onaya Gönderiliyor...'
                                : 'Başvuruyu Yönetici Onayına Gönder',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 14.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 30),
                    ],
                  ),
                ),
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    bool required = false,
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return TextFormField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      validator: required
          ? (v) => v == null || v.trim().isEmpty ? 'Bu alan zorunludur' : null
          : null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18, color: _brandPurple),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
      ),
    );
  }
}
