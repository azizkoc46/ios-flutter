// ignore_for_file: deprecated_member_use

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'barcode_scanner_bridge.dart';

/// Kamera ile Barkod / Karekod Okutma & Manuel Barkod Giriş Ekranı
///
/// Web tarayıcılarında (telefon & bilgisayar kamerası) gerçek zamanlı
/// EAN-13 / EAN-8 / UPC / QR kod okur; kamera olmayan cihazlarda veya
/// hızlı girişte manuel barkod okutmayı destekler.
class MarketBarcodeScannerModal extends StatefulWidget {
  const MarketBarcodeScannerModal({super.key});

  static Future<String?> show(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const MarketBarcodeScannerModal(),
    );
  }

  @override
  State<MarketBarcodeScannerModal> createState() =>
      _MarketBarcodeScannerModalState();
}

class _MarketBarcodeScannerModalState extends State<MarketBarcodeScannerModal> {
  final TextEditingController _barcodeCtrl = TextEditingController();
  bool _scanningCamera = false;
  String? _statusMsg;

  static const _quickSamples = [
    ('Coca-Cola 330ml', '5449000000996'),
    ('Sütaş Süt 1L', '8690530010109'),
    ('Ülker Gofret', '8690504019503'),
    ('Erikli Su 1.5L', '8690572001011'),
    ('Çaykur Çay 1Kg', '8690637000102'),
    ('Filiz Makarna', '8690541000250'),
  ];

  @override
  void dispose() {
    _barcodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _launchLiveCamera() async {
    setState(() {
      _scanningCamera = true;
      _statusMsg = null;
    });
    final scanned = await openLiveCameraBarcodeScanner();
    if (!mounted) return;
    setState(() => _scanningCamera = false);

    if (scanned != null && scanned.isNotEmpty) {
      Navigator.pop(context, scanned);
    } else {
      setState(() {
        _statusMsg = isLiveCameraScannerSupported
            ? 'Kamera kapatıldı veya izin verilmedi. Barkodu aşağıdan elle yazabilirsiniz.'
            : 'Canlı kamera tarayıcı bu cihazda desteklenmiyor. Barkodu aşağıdan girebilirsiniz.';
      });
    }
  }

  void _submitManual() {
    final code = _barcodeCtrl.text.trim();
    if (code.isEmpty) return;
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF5D3EBC), Color(0xFF7C3AED)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(CupertinoIcons.barcode_viewfinder,
                      color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Barkod & Karekod Okut',
                        style: GoogleFonts.inter(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        'Ürün adı, markası, gramajı ve kategorisi otomatik tanınır',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Canlı Kamera Tarayıcı Butonu
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton.icon(
                onPressed: _scanningCamera ? null : _launchLiveCamera,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF5D3EBC),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                icon: _scanningCamera
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(CupertinoIcons.camera_viewfinder, size: 22),
                label: Text(
                  _scanningCamera
                      ? 'Kamera Açılıyor...'
                      : 'Telefon / Cihaz Kamerası ile Okut',
                  style: GoogleFonts.inter(
                      fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
              ),
            ),

            if (_statusMsg != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Text(
                  _statusMsg!,
                  style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.amber.shade900,
                      fontWeight: FontWeight.w600),
                ),
              ),
            ],

            const SizedBox(height: 18),
            Text(
              'VEYA BARKOD NUMARASINI YAZIN',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.black45,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _barcodeCtrl,
                    keyboardType: TextInputType.number,
                    onSubmitted: (_) => _submitManual(),
                    decoration: InputDecoration(
                      hintText: 'Örn: 8690530010109',
                      prefixIcon: const Icon(CupertinoIcons.barcode, size: 20),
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
                    onPressed: _submitManual,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Tanı',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),
            Text(
              'HIZLI ÖRNEK BARKODLAR (TEST)',
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: Colors.black45,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickSamples.map((s) {
                return ActionChip(
                  backgroundColor: const Color(0xFFF1F5F9),
                  side: BorderSide.none,
                  label: Text(
                    s.$1,
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => Navigator.pop(context, s.$2),
                );
              }).toList(),
            ),
          ],
          ),
        ),
      ),
    ),
    );
  }
}
