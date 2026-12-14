// ignore_for_file: deprecated_member_use

import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pazarcik_portal/esnaf_sistemi/lib/utils/delivery_neighborhoods.dart';
import 'package:pazarcik_portal/esnaf_sistemi/lib/widgets/restaurant_time_picker_sheet.dart';
import 'package:pazarcik_portal/utils/portal_file_upload.dart';

const Color _iosOrange = Color(0xFFFF6B00);
const Color _iosBg = Color(0xFFF2F2F7);
const Color _iosBlue = Color(0xFF007AFF);
const Color _iosGreen = Color(0xFF34C759);

/// Apple iOS Tasarımlı Gelişmiş Restoran / Esnaf Üyelik & Mahalle Teslimat Paneli
class StoreSetupScreen extends StatefulWidget {
  static const routeName = '/store_setup';
  const StoreSetupScreen({Key? key}) : super(key: key);

  @override
  State<StoreSetupScreen> createState() => _StoreSetupScreenState();
}

class _StoreSetupScreenState extends State<StoreSetupScreen> {
  final userId = FirebaseAuth.instance.currentUser?.uid ?? "";
  final _storeNameController = TextEditingController();
  final _storePhoneController = TextEditingController();
  final _storeAddressController = TextEditingController();
  final _storeDescController = TextEditingController();
  final _prepTimeController = TextEditingController(text: '30');

  TimeOfDay _openTime = const TimeOfDay(hour: 08, minute: 00);
  TimeOfDay _closeTime = const TimeOfDay(hour: 23, minute: 00);
  bool _manualOpen = true;
  bool _acceptCash = true;
  bool _acceptCard = true;
  bool _acceptOnline = false;
  bool _isLoading = false;
  bool _isSaving = false;
  File? _storeImage;
  String? _existingImageUrl;

  final List<String> _workingDays = const [
    "Pzt",
    "Sal",
    "Çar",
    "Per",
    "Cum",
    "Cmt",
    "Paz",
  ];
  List<String> _selectedDays = [
    "Pzt",
    "Sal",
    "Çar",
    "Per",
    "Cum",
    "Cmt",
    "Paz",
  ];
  List<DeliveryZoneRule> _deliveryZones = [];

  @override
  void initState() {
    super.initState();
    _fetchStoreData();
  }

  @override
  void dispose() {
    _storeNameController.dispose();
    _storePhoneController.dispose();
    _storeAddressController.dispose();
    _storeDescController.dispose();
    _prepTimeController.dispose();
    super.dispose();
  }

  Future<void> _fetchStoreData() async {
    if (userId.isEmpty) return;
    setState(() => _isLoading = true);
    try {
      final doc = await FirebaseFirestore.instance
          .collection('customers')
          .doc(userId)
          .get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        setState(() {
          _storeNameController.text = (data['restaurantName'] ??
                  data['storeName'] ??
                  data['businessName'] ??
                  data['fullname'] ??
                  '')
              .toString();
          _storePhoneController.text =
              (data['storePhone'] ?? data['phone'] ?? '').toString();
          _storeAddressController.text =
              (data['storeAddress'] ?? data['address'] ?? '').toString();
          _storeDescController.text = (data['storeDesc'] ?? '').toString();
          _prepTimeController.text = (data['avgPrepTime'] ?? 30).toString();
          _manualOpen = data['isStoreOpen'] != false;
          _acceptCash = data['acceptCash'] != false;
          _acceptCard = data['acceptCard'] != false;
          _acceptOnline = data['acceptOnline'] == true;
          _existingImageUrl = data['storeCoverImage']?.toString();
          final days = List<String>.from(data['workingDays'] ?? []);
          if (days.isNotEmpty) _selectedDays = days;
          _deliveryZones =
              readDeliveryZoneRules(data['deliveryZones'], onlyActive: false);

          if (data['openTime'] != null) {
            final parts = data['openTime'].toString().split(':');
            if (parts.length == 2) {
              _openTime = TimeOfDay(
                hour: int.tryParse(parts[0]) ?? 8,
                minute: int.tryParse(parts[1]) ?? 0,
              );
            }
          }
          if (data['closeTime'] != null) {
            final parts = data['closeTime'].toString().split(':');
            if (parts.length == 2) {
              _closeTime = TimeOfDay(
                hour: int.tryParse(parts[0]) ?? 23,
                minute: int.tryParse(parts[1]) ?? 0,
              );
            }
          }
        });
      }
    } catch (e) {
      debugPrint("Veri çekme hatası: $e");
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<String> _uploadImage(File file) async {
    final fileName =
        'store_covers/${userId}_${DateTime.now().millisecondsSinceEpoch}.png';
    final storageRef = FirebaseStorage.instance.ref().child(fileName);
    final snapshot = await uploadPortalFile(storageRef, file);
    return snapshot.ref.getDownloadURL();
  }

  Future<void> _saveSettings() async {
    if (_isSaving || userId.isEmpty) return;
    setState(() => _isSaving = true);
    try {
      String finalImageUrl = _existingImageUrl ?? "";
      if (_storeImage != null) {
        finalImageUrl = await _uploadImage(_storeImage!);
      }

      final openStr =
          '${_openTime.hour.toString().padLeft(2, '0')}:${_openTime.minute.toString().padLeft(2, '0')}';
      final closeStr =
          '${_closeTime.hour.toString().padLeft(2, '0')}:${_closeTime.minute.toString().padLeft(2, '0')}';
      final sName = _storeNameController.text.trim();

      final sortedZones = List<DeliveryZoneRule>.from(_deliveryZones)
        ..sort((a, b) => a.neighborhood.compareTo(b.neighborhood));

      final publicStorePayload = <String, dynamic>{
        if (sName.isNotEmpty) 'restaurantName': sName,
        if (sName.isNotEmpty) 'storeName': sName,
        'storePhone': _storePhoneController.text.trim(),
        'storeAddress': _storeAddressController.text.trim(),
        'storeCoverImage': finalImageUrl,
        'storeDesc': _storeDescController.text.trim(),
        'avgPrepTime': int.tryParse(_prepTimeController.text.trim()) ?? 30,
        'isStoreOpen': _manualOpen,
        'acceptCash': _acceptCash,
        'acceptCard': _acceptCard,
        'acceptOnline': _acceptOnline,
        'workingDays': _selectedDays,
        'openTime': openStr,
        'closeTime': closeStr,
        'deliveryZones': sortedZones.map((z) => z.toMap()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance
          .collection('customers')
          .doc(userId)
          .set(publicStorePayload, SetOptions(merge: true));

      // Kamuya açık vitrin koleksiyonunu (sellers) anında eşitle
      try {
        await FirebaseFirestore.instance
            .collection('sellers')
            .doc(userId)
            .set(publicStorePayload, SetOptions(merge: true));
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
              '✅ Dükkan ve mahalle teslimat ayarları başarıyla kaydedildi!'),
          backgroundColor: _iosGreen,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Kaydetme hatası: $e'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Tek tıkla Pazarcık merkez mahallelerini varsayılan kurallarla ekler.
  void _quickAddCenterNeighborhoods() {
    final existingNames = _deliveryZones.map((e) => e.neighborhood).toSet();
    int added = 0;
    setState(() {
      for (final name in pazarcikCenterNeighborhoods) {
        if (!existingNames.contains(name)) {
          _deliveryZones.add(DeliveryZoneRule(
            neighborhood: name,
            minOrder: 150,
            deliveryFee: 20,
            freeDeliveryOver: 400,
            estimatedMinutes: int.tryParse(_prepTimeController.text) ?? 30,
            isActive: true,
          ));
          added++;
        }
      }
      _deliveryZones.sort((a, b) => a.neighborhood.compareTo(b.neighborhood));
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(added > 0
            ? '⚡ $added merkez mahalle eklendi! İsterseniz her mahallenin ücretini ayrı düzenleyebilirsiniz.'
            : 'Tüm merkez mahalleler zaten listenizde ekli.'),
        backgroundColor: _iosBlue,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Seçili tüm mahallelere tek seferde Min. Sepet, Kurye Ücreti, Ücretsiz Limit & Süre uygular.
  void _openBulkPricingSheet() {
    if (_deliveryZones.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Önce en az bir teslimat mahallesi ekleyin.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final minC = TextEditingController(text: '150');
    final feeC = TextEditingController(text: '20');
    final freeC = TextEditingController(text: '400');
    final etaC = TextEditingController(text: '30');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHandle(),
              const SizedBox(height: 10),
              Text(
                'Tüm Mahallelere Toplu Kural Uygula',
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w900, fontSize: 17),
              ),
              const SizedBox(height: 4),
              Text(
                'Listedeki ${_deliveryZones.length} mahallenin tamamına aynı başlangıç değerlerini uygular; sonra istediklerinizi tek tek özelleştirebilirsiniz.',
                style: const TextStyle(fontSize: 12.5, color: Colors.black54),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _sheetNumField(minC, 'Min. Sepet (₺)',
                        CupertinoIcons.shopping_cart),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _sheetNumField(feeC, 'Kurye Ücreti (₺)',
                        Icons.delivery_dining_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _sheetNumField(freeC, 'Ücretsiz Alt Limit (₺)',
                        CupertinoIcons.gift_fill),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _sheetNumField(
                        etaC, 'Tahmini Süre (dk)', CupertinoIcons.time),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _iosBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () {
                    final minV =
                        double.tryParse(minC.text.replaceAll(',', '.')) ?? 0;
                    final feeV =
                        double.tryParse(feeC.text.replaceAll(',', '.')) ?? 0;
                    final freeV =
                        double.tryParse(freeC.text.replaceAll(',', '.')) ?? 0;
                    final etaV = int.tryParse(etaC.text) ?? 30;
                    setState(() {
                      _deliveryZones = _deliveryZones
                          .map((z) => z.copyWith(
                                minOrder: minV,
                                deliveryFee: feeV,
                                freeDeliveryOver: freeV,
                                estimatedMinutes: etaV,
                              ))
                          .toList();
                    });
                    Navigator.pop(ctx);
                  },
                  child: const Text('Tümüne Uygula',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Arama destekli çoklu mahalle seçici (Yemeksepeti tarzı).
  void _openMultiSelectNeighborhoodSheet() {
    final selectedMap = <String, DeliveryZoneRule>{
      for (final z in _deliveryZones) z.neighborhood: z
    };
    String query = '';
    final defaultMinCtrl = TextEditingController(text: '150');
    final defaultFeeCtrl = TextEditingController(text: '20');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) {
          final filtered = pazarcikDeliveryNeighborhoods
              .where((m) =>
                  query.isEmpty || m.toLowerCase().contains(query.toLowerCase()))
              .toList();

          return Container(
            height: MediaQuery.of(ctx).size.height * 0.88,
            decoration: const BoxDecoration(
              color: _iosBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 14, 14),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(28)),
                  ),
                  child: Column(
                    children: [
                      _sheetHandle(),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Teslimat Mahalleleri Seç',
                                  style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 17),
                                ),
                                Text(
                                  '${selectedMap.length} mahalle seçili • Yeni eklenenlere aşağıdaki varsayılan tutarlar atanır',
                                  style: const TextStyle(
                                      fontSize: 11.5, color: Colors.black54),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _deliveryZones = selectedMap.values.toList()
                                  ..sort((a, b) => a.neighborhood
                                      .compareTo(b.neighborhood));
                              });
                              Navigator.pop(ctx);
                            },
                            child: const Text('Tamam',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: _iosBlue)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      CupertinoSearchTextField(
                        placeholder: 'Mahalle veya köy adı ara...',
                        onChanged: (v) => setMState(() => query = v.trim()),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _sheetNumField(defaultMinCtrl,
                                'Varsayılan Min. (₺)', CupertinoIcons.cart),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _sheetNumField(defaultFeeCtrl,
                                'Varsayılan Kurye (₺)', Icons.delivery_dining),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final name = filtered[i];
                      final isChecked = selectedMap.containsKey(name);
                      final rule = selectedMap[name];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          leading: Icon(
                            isChecked
                                ? CupertinoIcons.checkmark_circle_fill
                                : CupertinoIcons.circle,
                            color: isChecked ? _iosGreen : Colors.black26,
                            size: 24,
                          ),
                          title: Text(
                            name,
                            style: GoogleFonts.inter(
                              fontWeight:
                                  isChecked ? FontWeight.w800 : FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: isChecked && rule != null
                              ? Text(
                                  'Min ₺${rule.minOrder.toInt()} • Kurye ${rule.deliveryFee <= 0 ? "Ücretsiz" : "₺${rule.deliveryFee.toInt()}"} • ~${rule.estimatedMinutes} dk',
                                  style: const TextStyle(
                                      fontSize: 11.5, color: _iosBlue),
                                )
                              : null,
                          onTap: () {
                            setMState(() {
                              if (isChecked) {
                                selectedMap.remove(name);
                              } else {
                                selectedMap[name] = DeliveryZoneRule(
                                  neighborhood: name,
                                  minOrder: double.tryParse(defaultMinCtrl.text
                                          .replaceAll(',', '.')) ??
                                      150,
                                  deliveryFee: double.tryParse(defaultFeeCtrl
                                          .text
                                          .replaceAll(',', '.')) ??
                                      20,
                                  freeDeliveryOver: 400,
                                  estimatedMinutes: 30,
                                  isActive: true,
                                );
                              }
                            });
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Tek bir mahallenin tüm teslimat parametrelerini özelleştirme modalı.
  void _editZoneSheet(int index) {
    final z = _deliveryZones[index];
    final minC = TextEditingController(text: z.minOrder.toStringAsFixed(0));
    final feeC = TextEditingController(text: z.deliveryFee.toStringAsFixed(0));
    final freeC =
        TextEditingController(text: z.freeDeliveryOver.toStringAsFixed(0));
    final etaC = TextEditingController(text: '${z.estimatedMinutes}');
    bool active = z.isActive;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetHandle(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _iosOrange.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(CupertinoIcons.location_solid,
                          color: _iosOrange, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            z.neighborhood,
                            style: GoogleFonts.inter(
                                fontWeight: FontWeight.w900, fontSize: 16),
                          ),
                          const Text(
                            'Bu mahalleye özel teslimat & ücret ayarları',
                            style:
                                TextStyle(fontSize: 12, color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: active,
                      activeTrackColor: _iosGreen,
                      onChanged: (v) => setMState(() => active = v),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _sheetNumField(minC, 'Min. Sepet Tutarı (₺)',
                          CupertinoIcons.shopping_cart),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _sheetNumField(feeC, 'Kurye Ücreti (₺)',
                          Icons.delivery_dining_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _sheetNumField(freeC, 'Ücretsiz Teslimat Altı (₺)',
                          CupertinoIcons.gift_fill),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _sheetNumField(
                          etaC, 'Tahmini Süre (dk)', CupertinoIcons.time),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  '💡 İpucu: Kurye ücretini 0 yazarsanız bu mahalleye gönderim ücretsiz olur. Ücretsiz alt limit (örn: 400 ₺) girerseniz o tutar üzeri siparişlerde kurye ücreti otomatik sıfırlanır.',
                  style: TextStyle(
                      fontSize: 11.5, color: Colors.black54, height: 1.35),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          setState(() => _deliveryZones.removeAt(index));
                          Navigator.pop(ctx);
                        },
                        icon: const Icon(CupertinoIcons.trash, size: 16),
                        label: const Text('Kaldır',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red,
                          side: const BorderSide(color: Colors.redAccent),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 4,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          setState(() {
                            _deliveryZones[index] = z.copyWith(
                              minOrder: double.tryParse(
                                      minC.text.replaceAll(',', '.')) ??
                                  0,
                              deliveryFee: double.tryParse(
                                      feeC.text.replaceAll(',', '.')) ??
                                  0,
                              freeDeliveryOver: double.tryParse(
                                      freeC.text.replaceAll(',', '.')) ??
                                  0,
                              estimatedMinutes: int.tryParse(etaC.text) ?? 30,
                              isActive: active,
                            );
                          });
                          Navigator.pop(ctx);
                        },
                        icon: const Icon(CupertinoIcons.check_mark, size: 18),
                        label: const Text('Mahalle Ayarını Güncelle',
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 13.5)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _iosOrange,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final openStr =
        '${_openTime.hour.toString().padLeft(2, '0')}:${_openTime.minute.toString().padLeft(2, '0')}';
    final closeStr =
        '${_closeTime.hour.toString().padLeft(2, '0')}:${_closeTime.minute.toString().padLeft(2, '0')}';

    return Scaffold(
      backgroundColor: _iosBg,
      appBar: AppBar(
        backgroundColor: Colors.white.withOpacity(0.95),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Mağaza & Teslimat Ayarları',
          style: GoogleFonts.inter(
            color: const Color(0xFF1C1C1E),
            fontSize: 17,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        leading: IconButton(
          icon: const Icon(CupertinoIcons.back, color: _iosBlue),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          TextButton(
            onPressed: _isSaving ? null : _saveSettings,
            child: _isSaving
                ? const CupertinoActivityIndicator(radius: 9)
                : Text(
                    'Kaydet',
                    style: GoogleFonts.inter(
                      color: _iosBlue,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomSaveBar(),
      body: _isLoading
          ? const Center(child: CupertinoActivityIndicator(radius: 14))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                  children: [
                    // ── 1. KAPAK FOTOĞRAFI & DURUM KARTI ──
                    _buildCoverCard(),
                    const SizedBox(height: 14),
                    _iosCard(
                      child: Row(
                        children: [
                          _iosIconBadge(
                            _manualOpen
                                ? CupertinoIcons.checkmark_seal_fill
                                : CupertinoIcons.moon_zzz_fill,
                            _manualOpen ? _iosGreen : Colors.redAccent,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _manualOpen
                                      ? 'Mağaza Siparişe Açık'
                                      : 'Mağaza Şu An Kapalı',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                    color: const Color(0xFF1C1C1E),
                                  ),
                                ),
                                Text(
                                  _manualOpen
                                      ? 'Müşteriler anında sipariş verebilir'
                                      : 'Yoğunlukta geçici olarak kapatabilirsiniz',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.black54),
                                ),
                              ],
                            ),
                          ),
                          CupertinoSwitch(
                            value: _manualOpen,
                            activeTrackColor: _iosGreen,
                            onChanged: (v) => setState(() => _manualOpen = v),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),
                    _iosSectionHeader('MAĞAZA KİMLİĞİ & İLETİŞİM'),
                    _iosCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      child: Column(
                        children: [
                          _iosInlineInput(
                            _storeNameController,
                            'Restoran / İşletme Adı',
                            CupertinoIcons.building_2_fill,
                            _iosOrange,
                          ),
                          _iosHairline(),
                          _iosInlineInput(
                            _storePhoneController,
                            'İşletme Telefonu',
                            CupertinoIcons.phone_fill,
                            _iosGreen,
                            keyboardType: TextInputType.phone,
                          ),
                          _iosHairline(),
                          _iosInlineInput(
                            _storeAddressController,
                            'Açık İşletme Adresi',
                            CupertinoIcons.map_pin_ellipse,
                            _iosBlue,
                          ),
                          _iosHairline(),
                          _iosInlineInput(
                            _prepTimeController,
                            'Ortalama Hazırlama Süresi (dk)',
                            CupertinoIcons.stopwatch_fill,
                            const Color(0xFF5856D6),
                            keyboardType: TextInputType.number,
                          ),
                          _iosHairline(),
                          _iosInlineInput(
                            _storeDescController,
                            'Kısa İşletme Tanıtımı',
                            CupertinoIcons.doc_text_fill,
                            Colors.blueGrey,
                            maxLines: 3,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),
                    _iosSectionHeader('ÇALIŞMA GÜNLERİ & SAATLERİ'),
                    _iosCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: _workingDays.map((day) {
                              final selected = _selectedDays.contains(day);
                              return GestureDetector(
                                onTap: () => setState(() {
                                  if (selected) {
                                    _selectedDays.remove(day);
                                  } else {
                                    _selectedDays.add(day);
                                  }
                                }),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 13, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? _iosOrange
                                        : const Color(0xFFF2F2F7),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    day,
                                    style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                      color: selected
                                          ? Colors.white
                                          : Colors.black54,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _timePill(
                                  label: 'Açılış Saati',
                                  time: openStr,
                                  color: _iosGreen,
                                  onTap: () async {
                                    final picked =
                                        await RestaurantTimePickerSheet.show(
                                      context: context,
                                      openTime: _openTime,
                                      closeTime: _closeTime,
                                      isOpening: true,
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        if (picked['openTime'] != null) {
                                          _openTime = picked['openTime']!;
                                        }
                                        if (picked['closeTime'] != null) {
                                          _closeTime = picked['closeTime']!;
                                        }
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _timePill(
                                  label: 'Kapanış Saati',
                                  time: closeStr,
                                  color: _iosOrange,
                                  onTap: () async {
                                    final picked =
                                        await RestaurantTimePickerSheet.show(
                                      context: context,
                                      openTime: _openTime,
                                      closeTime: _closeTime,
                                      isOpening: false,
                                    );
                                    if (picked != null && mounted) {
                                      setState(() {
                                        if (picked['openTime'] != null) {
                                          _openTime = picked['openTime']!;
                                        }
                                        if (picked['closeTime'] != null) {
                                          _closeTime = picked['closeTime']!;
                                        }
                                      });
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),
                    _iosSectionHeader('ÖDEME YÖNTEMLERİ'),
                    _iosCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      child: Column(
                        children: [
                          _paymentSwitchRow(
                            icon: Icons.payments_rounded,
                            color: _iosGreen,
                            title: 'Kapıda Nakit Ödeme',
                            value: _acceptCash,
                            onChanged: (v) => setState(() => _acceptCash = v),
                          ),
                          _iosHairline(),
                          _paymentSwitchRow(
                            icon: Icons.credit_card_rounded,
                            color: _iosBlue,
                            title: 'Kapıda Kredi / Banka Kartı (POS)',
                            value: _acceptCard,
                            onChanged: (v) => setState(() => _acceptCard = v),
                          ),
                          _iosHairline(),
                          _paymentSwitchRow(
                            icon: Icons.account_balance_rounded,
                            color: const Color(0xFF5856D6),
                            title: 'IBAN / Havale ile Ödeme',
                            value: _acceptOnline,
                            onChanged: (v) => setState(() => _acceptOnline = v),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: _iosSectionHeader(
                              'MAHALLE BAZLI TESLİMAT, MİN. SEPET & KURYE (${_deliveryZones.length})'),
                        ),
                      ],
                    ),

                    // Hızlı İşlem Çubuğu (Yemeksepeti Seviyesi Mahalle Yönetimi)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _actionChip(
                          icon: CupertinoIcons.add_circled_solid,
                          label: 'Mahalle Seç (${_deliveryZones.length}/85)',
                          color: _iosBlue,
                          onTap: _openMultiSelectNeighborhoodSheet,
                        ),
                        _actionChip(
                          icon: Icons.bolt_rounded,
                          label: 'Merkez Mahalleleri Hızlı Ekle',
                          color: _iosOrange,
                          onTap: _quickAddCenterNeighborhoods,
                        ),
                        _actionChip(
                          icon: CupertinoIcons.slider_horizontal_3,
                          label: 'Toplu Ücret / Min. Uygula',
                          color: const Color(0xFF5856D6),
                          onTap: _openBulkPricingSheet,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    if (_deliveryZones.isEmpty)
                      _iosCard(
                        child: Column(
                          children: [
                            const Icon(CupertinoIcons.map_fill,
                                size: 38, color: Colors.black26),
                            const SizedBox(height: 8),
                            Text(
                              'Henüz özel mahalle kuralı eklenmedi',
                              style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Yukarıdaki "Mahalle Seç" veya "Merkez Mahalleleri Hızlı Ekle" butonlarıyla gönderim yaptığınız mahalleleri seçip her birine özel minimum sepet tutarı ve kurye ücreti belirleyebilirsiniz.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.black54,
                                  height: 1.4),
                            ),
                          ],
                        ),
                      )
                    else
                      _iosCard(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        child: Column(
                          children: List.generate(_deliveryZones.length, (i) {
                            final z = _deliveryZones[i];
                            return Column(
                              children: [
                                InkWell(
                                  onTap: () => _editZoneSheet(i),
                                  borderRadius: BorderRadius.circular(14),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 10, horizontal: 4),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: (z.isActive
                                                    ? _iosOrange
                                                    : Colors.grey)
                                                .withOpacity(0.12),
                                            borderRadius:
                                                BorderRadius.circular(11),
                                          ),
                                          child: Icon(
                                            CupertinoIcons.location_solid,
                                            size: 18,
                                            color: z.isActive
                                                ? _iosOrange
                                                : Colors.grey,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      z.neighborhood,
                                                      style: GoogleFonts.inter(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        fontSize: 13.8,
                                                        color: z.isActive
                                                            ? const Color(
                                                                0xFF1C1C1E)
                                                            : Colors.black38,
                                                      ),
                                                    ),
                                                  ),
                                                  if (!z.isActive)
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: Colors
                                                            .grey.shade200,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                      ),
                                                      child: const Text(
                                                        'Kapalı',
                                                        style: TextStyle(
                                                            fontSize: 10,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color:
                                                                Colors.black54),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                children: [
                                                  _miniBadge(
                                                    'Min ₺${z.minOrder.toInt()}',
                                                    const Color(0xFF0F172A),
                                                    const Color(0xFFF1F5F9),
                                                  ),
                                                  _miniBadge(
                                                    z.deliveryFee <= 0
                                                        ? 'Ücretsiz Kurye'
                                                        : 'Kurye ₺${z.deliveryFee.toInt()}',
                                                    z.deliveryFee <= 0
                                                        ? const Color(
                                                            0xFF059669)
                                                        : _iosOrange,
                                                    z.deliveryFee <= 0
                                                        ? const Color(
                                                            0xFFECFDF5)
                                                        : const Color(
                                                            0xFFFFF7ED),
                                                  ),
                                                  if (z.freeDeliveryOver > 0 &&
                                                      z.deliveryFee > 0)
                                                    _miniBadge(
                                                      '₺${z.freeDeliveryOver.toInt()}+ Ücretsiz',
                                                      _iosBlue,
                                                      const Color(0xFFEFF6FF),
                                                    ),
                                                  _miniBadge(
                                                    '~${z.estimatedMinutes} dk',
                                                    const Color(0xFF5856D6),
                                                    const Color(0xFFEEF2FF),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(CupertinoIcons.chevron_right,
                                            size: 16, color: Colors.black26),
                                      ],
                                    ),
                                  ),
                                ),
                                if (i < _deliveryZones.length - 1)
                                  _iosHairline(),
                              ],
                            );
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildCoverCard() {
    return GestureDetector(
      onTap: () async {
        final picked = await ImagePicker()
            .pickImage(source: ImageSource.gallery, imageQuality: 85);
        if (picked != null && mounted) {
          setState(() => _storeImage = File(picked.path));
        }
      },
      child: Container(
        height: 165,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_storeImage != null)
              Image.file(_storeImage!, fit: BoxFit.cover)
            else if (_existingImageUrl != null && _existingImageUrl!.isNotEmpty)
              CachedNetworkImage(
                imageUrl: _existingImageUrl!,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _coverPlaceholder(),
              )
            else
              _coverPlaceholder(),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withOpacity(0.55),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 14,
              right: 16,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _storeNameController.text.trim().isEmpty
                              ? 'Mağaza Kapak Fotoğrafı'
                              : _storeNameController.text.trim(),
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 17,
                          ),
                        ),
                        const Text(
                          'Değiştirmek için dokunun',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.24),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(CupertinoIcons.camera_fill,
                        color: Colors.white, size: 19),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _coverPlaceholder() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFFF7A18), Color(0xFFFF9F43)],
          ),
        ),
        child: const Center(
          child: Icon(CupertinoIcons.photo_camera,
              color: Colors.white70, size: 42),
        ),
      );

  Widget _iosSectionHeader(String title) => Padding(
        padding: const EdgeInsets.only(left: 12, bottom: 8),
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
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.035),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: child,
      );

  Widget _iosHairline() => Divider(
        height: 1,
        thickness: 0.6,
        color: Colors.black.withOpacity(0.06),
      );

  Widget _iosIconBadge(IconData icon, Color color) => Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: color.withOpacity(0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 20),
      );

  Widget _iosInlineInput(
    TextEditingController ctrl,
    String hint,
    IconData icon,
    Color iconColor, {
    TextInputType? keyboardType,
    int maxLines = 1,
  }) {
    return Row(
      crossAxisAlignment:
          maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Padding(
          padding: EdgeInsets.only(top: maxLines > 1 ? 12 : 0),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: iconColor),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: ctrl,
            keyboardType: keyboardType,
            maxLines: maxLines,
            style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1C1C1E)),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: Colors.black38, fontSize: 13.5),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _timePill({
    required String label,
    required String time,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: color)),
            const SizedBox(height: 4),
            Text(
              time,
              style: GoogleFonts.inter(
                fontSize: 24,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF1C1C1E),
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paymentSwitchRow({
    required IconData icon,
    required Color color,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          _iosIconBadge(icon, color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1C1C1E),
              ),
            ),
          ),
          CupertinoSwitch(
            value: value,
            activeTrackColor: _iosGreen,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _actionChip({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color.withOpacity(0.11),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniBadge(String text, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          text,
          style: TextStyle(
              fontSize: 10.8, fontWeight: FontWeight.w800, color: fg),
        ),
      );

  Widget _sheetHandle() => Center(
        child: Container(
          width: 42,
          height: 5,
          decoration: BoxDecoration(
            color: Colors.grey.shade300,
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );

  Widget _sheetNumField(
      TextEditingController ctrl, String label, IconData icon) {
    return TextField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11.5),
        prefixIcon: Icon(icon, size: 17, color: _iosOrange),
        filled: true,
        fillColor: _iosBg,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildBottomSaveBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton.icon(
            onPressed: _isSaving ? null : _saveSettings,
            style: ElevatedButton.styleFrom(
              backgroundColor: _iosOrange,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            icon: _isSaving
                ? const CupertinoActivityIndicator(color: Colors.white)
                : const Icon(CupertinoIcons.checkmark_alt_circle_fill),
            label: Text(
              _isSaving ? 'Kaydediliyor...' : 'Tüm Ayarları Kaydet',
              style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900, fontSize: 15.5),
            ),
          ),
        ),
      ),
    );
  }
}
