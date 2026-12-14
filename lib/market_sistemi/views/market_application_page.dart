// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pazarcik_portal/admin/admin_notification_service.dart';
import '../market_categories.dart';

/// Online Market Başvuru & Entegrasyon Sayfası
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

  String _selectedBank = kTurkishBanks.first;
  bool _agreed = false;
  bool _loading = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _taxCtrl.dispose();
    _addressCtrl.dispose();
    _mapLinkCtrl.dispose();
    _ibanCtrl.dispose();
    _ibanHolderCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_agreed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lütfen iş ortaklığı sözleşmesini onaylayın.'),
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

      await FirebaseFirestore.instance.collection('admin_notifications_log').add({
        'title': '🛒 Yeni Online Market Başvurusu: $storeName',
        'body': '$phone • $address — Bekleyenler sekmesinden onaylayabilirsiniz.',
        'type': 'business_apply',
        'docId': docRef.id,
        'seen': false,
        'createdAt': FieldValue.serverTimestamp(),
      });

      await AdminNotificationService.instance.notifyAdmin(
        title: '🛒 Yeni Market Başvurusu',
        body: '$storeName ($phone) online market açmak için başvurdu.',
        type: AdminNotifType.businessApply,
        docId: docRef.id,
      );

      if (!mounted) return;
      await showCupertinoDialog(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('Başvurunuz Alındı 🎉'),
          content: Text(
            '"$storeName" online market başvurunuz yönetici onayına iletildi. Onaylandığında Profilinizden "Marketimi Yönet" paneline girip barkod okuyucu ile ürün eklemeye başlayabilirsiniz.',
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
      body: Form(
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
                    '🛒 Pazarcık Online Market Ağına Katılın',
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '• %0 Komisyon • Kamera ile barkod okut & anında ürün ekle\n• Kapıda Nakit, Kredi Kartı ve IBAN tahsilatı\n• Canlı kurye takip & otomatik sıra sistemi',
                    style: TextStyle(
                        color: Colors.white70, fontSize: 12, height: 1.4),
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
            _field(_mapLinkCtrl, 'Google Haritalar Konum Linki (Opsiyonel)',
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
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
              items: kTurkishBanks
                  .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selectedBank = v);
              },
            ),
            const SizedBox(height: 10),
            _field(_ibanHolderCtrl, 'Hesap Sahibi Ad Soyad',
                CupertinoIcons.person_fill),
            const SizedBox(height: 10),
            _field(_ibanCtrl, 'IBAN Numarası (TR...)', Icons.account_balance),
            const SizedBox(height: 14),
            CheckboxListTile(
              value: _agreed,
              onChanged: (v) => setState(() => _agreed = v == true),
              activeColor: _brandPurple,
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Pazarcık Portal %0 Komisyonlu Ücretsiz Market İş Ortaklığı Sözleşmesini okudum ve onaylıyorum.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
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
                    ? const CupertinoActivityIndicator(color: Colors.white)
                    : const Icon(CupertinoIcons.paperplane_fill),
                label: Text(
                  _loading ? 'Gönderiliyor...' : 'Market Başvurusunu Gönder',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 15),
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
