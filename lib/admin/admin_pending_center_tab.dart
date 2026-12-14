// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'admin_phone_verification_tab.dart';

/// Bu dosyayı BusinessAddPage'de işletme eklenirken de çağırın:
///
///   await AdminNotificationService.instance.notifyAdmin(
///     title: '🏢 Yeni İşletme Başvurusu',
///     body: businessName,
///     type: AdminNotifType.businessApply,
///     docId: docRef.id,
///   );

class AdminPendingCenterTab extends StatelessWidget {
  const AdminPendingCenterTab({Key? key}) : super(key: key);

  static const String usersCollection = 'customers';
  static const String businessesCollection = 'businesses';
  static const String corporateApplicationsCollection =
      'corporate_seller_applications';
  static const String classifiedAdsCollection = 'classified_ads';
  static const String cekGonderCollection = 'cek_gonder_reports';

  bool _isPendingApplication(Map<String, dynamic> data) {
    final status = (data['status'] ?? data['applicationStatus'] ?? 'pending')
        .toString()
        .toLowerCase();
    final approved = data['isApproved'] == true ||
        data['sellerApproved'] == true ||
        data['corporateSellerApproved'] == true;

    return !approved && status != 'approved' && status != 'rejected';
  }

  bool _isVendorApplication(Map<String, dynamic> data) {
    final applicationType = (data['applicationType'] ?? '').toString();
    final role = (data['role'] ?? '').toString();
    return applicationType == 'vendor' ||
        role == 'vendor_pending' ||
        role == 'seller_pending';
  }

  Future<void> _approveCorporateSeller(BuildContext context,
      String applicationId, Map<String, dynamic> data) async {
    final uid = (data['uid'] ?? data['userId'] ?? '').toString();
    final categories = data['requestedCategories'] ?? ['Emlak', 'Sıfır Ürün'];
    final isVendor = _isVendorApplication(data);
    final isMarket =
        (data['applicationType'] ?? '').toString() == 'market' ||
            (data['storeType'] ?? '').toString() == 'market' ||
            (data['role'] ?? '').toString() == 'market_pending';
    final storeName = _pick(data, [
      'storeName',
      'businessName',
      'companyName',
      'restaurantName',
      'applicantName',
      'fullName',
      'fullname',
      'name'
    ]);
    final storePhone =
        _pick(data, ['storePhone', 'phone', 'phoneNumber', 'officePhone']);
    final storeAddress =
        _pick(data, ['storeAddress', 'address', 'businessAddress']);
    final storeMapLink =
        _pick(data, ['storeMapLink', 'mapLink', 'googleMapsLink']);
    final taxNumber = _pick(data, ['taxNumber', 'taxId', 'taxNo']);

    final batch = FirebaseFirestore.instance.batch();

    batch.set(
      FirebaseFirestore.instance
          .collection(corporateApplicationsCollection)
          .doc(applicationId),
      {
        'status': 'approved',
        'applicationStatus': 'approved',
        'isApproved': true,
        'approvedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    if (uid.isNotEmpty) {
      if (isMarket) {
        final iban = (data['ibanNumber'] ?? '').toString().trim();
        batch.set(
          FirebaseFirestore.instance.collection('markets').doc(uid),
          {
            'ownerId': uid,
            'name': storeName.isNotEmpty ? storeName : 'Pazarcık Market',
            'description': 'Taze market ürünleri dakikalar içinde kapınızda!',
            'logoUrl': '',
            'coverUrl': '',
            'phone': storePhone,
            'address': storeAddress.isNotEmpty
                ? storeAddress
                : 'Pazarcık / Kahramanmaraş',
            'mapLink': storeMapLink,
            'taxNumber': taxNumber,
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
            'bankName': (data['bankName'] ?? 'Ziraat Bankası').toString(),
            'ibanHolderName': (data['ibanHolderName'] ?? '').toString(),
            'workingHours': '08:00 - 23:30',
            'status': 'active',
            'approvedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
        batch.set(
          FirebaseFirestore.instance.collection(usersCollection).doc(uid),
          {
            'isMarketOwner': true,
            'marketApproved': true,
            'marketStatus': 'approved',
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      } else {
        batch.set(
          FirebaseFirestore.instance.collection(usersCollection).doc(uid),
          isVendor
              ? {
                  'role': 'satici',
                  'isSeller': true,
                  'isApproved': true,
                  'sellerApproved': true,
                  'sellerStatus': 'approved',
                  'applicationStatus': 'approved',
                  if (storeName.isNotEmpty) 'storeName': storeName,
                  if (storeName.isNotEmpty) 'businessName': storeName,
                  if (storePhone.isNotEmpty) 'storePhone': storePhone,
                  if (storePhone.isNotEmpty) 'phone': storePhone,
                  if (storeAddress.isNotEmpty) 'storeAddress': storeAddress,
                  if (storeAddress.isNotEmpty) 'address': storeAddress,
                  if (storeMapLink.isNotEmpty) 'storeMapLink': storeMapLink,
                  if (taxNumber.isNotEmpty) 'taxNumber': taxNumber,
                  'restaurantStatus': data['restaurantStatus'] ?? 'active',
                  'isStoreOpen': data['isStoreOpen'] ?? true,
                  'workingDays': data['workingDays'] ??
                      ['Pzt', 'Sal', 'Car', 'Per', 'Cum', 'Cmt', 'Paz'],
                  'avgPrepTime': data['avgPrepTime'] ?? 30,
                  'approvedAt': FieldValue.serverTimestamp(),
                  'updatedAt': FieldValue.serverTimestamp(),
                }
              : {
                  'role': 'kurumsal_satici',
                  'isSeller': true,
                  'isApproved': true,
                  'sellerApproved': true,
                  'corporateSellerApproved': true,
                  'corporateSellerStatus': 'approved',
                  'allowedCorporateCategories': categories,
                  'updatedAt': FieldValue.serverTimestamp(),
                },
          SetOptions(merge: true),
        );
      }
    }

    await batch.commit();

    if (uid.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('notifications').add({
          'to': uid,
          'title': isVendor
              ? '🎉 Esnaf Başvurunuz Onaylandı!'
              : '🎉 Kurumsal Satıcı Başvurunuz Onaylandı!',
          'body': isVendor
              ? 'Tebrikler! Esnaf mağaza başvurunuz onaylandı. Artık menü ve ürünlerinizi yönetebilirsiniz.'
              : 'Tebrikler! Kurumsal satıcı başvurunuz onaylandı. Artık ilanlarınızı yönetebilirsiniz.',
          'message': isVendor
              ? 'Tebrikler! Esnaf mağaza başvurunuz onaylandı.'
              : 'Tebrikler! Kurumsal satıcı başvurunuz onaylandı.',
          'type': 'corporate_approved',
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        debugPrint("Bildirim hatası: $e");
      }
    }

    _toast(
        context, isVendor ? 'Esnaf onaylandı.' : 'Kurumsal satıcı onaylandı.',
        Colors.green);
  }

  Future<void> _rejectCorporateSeller(BuildContext context,
      String applicationId, Map<String, dynamic> data) async {
    final uid = (data['uid'] ?? data['userId'] ?? '').toString();
    final isVendor = _isVendorApplication(data);
    final isMarket =
        (data['applicationType'] ?? '').toString() == 'market' ||
            (data['storeType'] ?? '').toString() == 'market' ||
            (data['role'] ?? '').toString() == 'market_pending';

    final batch = FirebaseFirestore.instance.batch();

    batch.set(
      FirebaseFirestore.instance
          .collection(corporateApplicationsCollection)
          .doc(applicationId),
      {
        'status': 'rejected',
        'applicationStatus': 'rejected',
        'isApproved': false,
        'rejectedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    if (uid.isNotEmpty) {
      batch.set(
        FirebaseFirestore.instance.collection(usersCollection).doc(uid),
        isMarket
            ? {
                'isMarketOwner': false,
                'marketApproved': false,
                'marketStatus': 'rejected',
                'updatedAt': FieldValue.serverTimestamp(),
              }
            : {
                'role': 'customer',
                'isApproved': false,
                'sellerApproved': false,
                'corporateSellerApproved': false,
                'sellerStatus': 'rejected',
                'corporateSellerStatus': 'rejected',
                'applicationStatus': 'rejected',
                'updatedAt': FieldValue.serverTimestamp(),
              },
        SetOptions(merge: true),
      );
    }

    await batch.commit();

    if (uid.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('notifications').add({
          'to': uid,
          'title': isVendor
              ? '❌ Esnaf Başvurunuz Reddedildi'
              : '❌ Kurumsal Satıcı Başvurunuz Reddedildi',
          'body':
              'Yaptığınız başvuru yönetim tarafından incelenmiş ve uygun bulunmayarak reddedilmiştir.',
          'message':
              'Yaptığınız başvuru yönetim tarafından incelenmiş ve uygun bulunmayarak reddedilmiştir.',
          'type': 'corporate_rejected',
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        debugPrint("Bildirim hatası: $e");
      }
    }

    _toast(context, 'Başvuru reddedildi.', Colors.orange);
  }

  Future<void> _updateDocStatus(
    BuildContext context,
    String collection,
    String docId,
    String status,
  ) async {
    await FirebaseFirestore.instance.collection(collection).doc(docId).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    _toast(context, 'Durum güncellendi: $status', Colors.green);
  }

  Future<void> _approvePendingBusiness(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
  ) async {
    await FirebaseFirestore.instance
        .collection(businessesCollection)
        .doc(docId)
        .update({
      'status': 'approved',
      'isActive': true,
      'approvedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final editorId =
        (data['editorId'] ?? data['ownerId'] ?? data['userId'] ?? '')
            .toString();
    final title =
        _pick(data, ['name', 'businessName', 'title'], fallback: 'İşletme');

    if (editorId.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('notifications').add({
          'to': editorId,
          'title': '🎉 İşletme Başvurunuz Onaylandı!',
          'body':
              'Tebrikler! $title işletme kaydınız onaylanarak Pazarcık Rehberi\'nde yayına alındı.',
          'message': 'Tebrikler! $title işletme kaydınız onaylandı.',
          'type': 'business_approved',
          'businessId': docId,
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        debugPrint("Bildirim hatası: $e");
      }
    }

    _toast(context, 'İşletme onaylandı ve yayına alındı.', Colors.green);
  }

  Future<void> _rejectPendingBusiness(
    BuildContext context,
    String docId,
    Map<String, dynamic> data,
  ) async {
    final editorId =
        (data['editorId'] ?? data['ownerId'] ?? data['userId'] ?? '')
            .toString();
    final title =
        _pick(data, ['name', 'businessName', 'title'], fallback: 'İşletme');

    // Kalıcı olarak sil
    await FirebaseFirestore.instance
        .collection(businessesCollection)
        .doc(docId)
        .delete();

    if (editorId.isNotEmpty) {
      try {
        await FirebaseFirestore.instance.collection('notifications').add({
          'to': editorId,
          'title': '❌ İşletme Başvurunuz Reddedildi',
          'body':
              '$title için yaptığınız işletme kaydı başvurusu yönetim tarafından uygun bulunmayarak reddedilmiştir.',
          'message':
              '$title için yaptığınız işletme kaydı başvurusu reddedildi.',
          'type': 'business_rejected',
          'isRead': false,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        debugPrint("Bildirim hatası: $e");
      }
    }

    _toast(context, 'İşletme başvurusu reddedildi ve silindi.', Colors.orange);
  }

  void _toast(BuildContext context, String msg, Color color) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: ListView(
        padding: const EdgeInsets.all(16),
        physics: const BouncingScrollPhysics(),
        children: [
          Text(
            'Bekleyen İşlemler',
            style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          const Text(
            'Onay bekleyen başvurular, ilanlar ve içerikler burada toplanır.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 18),
          _buildPhoneVerificationBanner(context),
          _buildCorporateApplications(context),
          _buildBusinessApplications(context),
          _buildPendingAds(context),
          _buildCekGonderReports(context),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildPhoneVerificationBanner(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('phone_verification_requests')
          .limit(60)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        final docs = snapshot.data!.docs;
        final pendingDocs = docs.where((doc) {
          final d = doc.data() as Map<String, dynamic>;
          final st = (d['status'] ?? 'pending').toString().toLowerCase().trim();
          return st != 'approved' && st != 'rejected' && st != 'cancelled';
        }).toList();

        if (pendingDocs.isEmpty) return const SizedBox.shrink();

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6366F1), Color(0xFF4F46E5)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF6366F1).withOpacity(0.3),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(CupertinoIcons.phone_fill,
                    color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${pendingDocs.length} Telefon Doğrulama Onayı Bekliyor',
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Kullanıcılar SMS/kod sorunu veya onay talebi bildirdi.',
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    CupertinoPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(
                          title: const Text('Telefon Doğrulama Yönetimi',
                              style: TextStyle(
                                  color: Colors.black87,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16)),
                          backgroundColor: Colors.white,
                          elevation: 0,
                          leading: const CupertinoNavigationBarBackButton(
                              color: Colors.black),
                        ),
                        body: const AdminPhoneVerificationTab(),
                      ),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF4F46E5),
                  elevation: 0,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('İncele ➔',
                    style:
                        TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCorporateApplications(BuildContext context) {
    return _SectionCard(
      title: 'Kurumsal Satıcı Başvuruları',
      icon: CupertinoIcons.checkmark_shield_fill,
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection(corporateApplicationsCollection)
            .snapshots(),
        builder: (ctx, snapshot) {
          return _buildSnapshotList(
            ctx,
            snapshot,
            emptyText: 'Bekleyen kurumsal satıcı başvurusu yok.',
            itemBuilder: (doc, data) {
              final title = _pick(
                  data,
                  [
                    'businessName',
                    'storeName',
                    'companyName',
                    'applicantName',
                    'fullName'
                  ],
                  fallback: 'Başvuru');
              final subtitle = _pick(data, [
                'storePhone',
                'phone',
                'phoneNumber',
                'officePhone',
                'taxNumber',
                'taxId'
              ]);
              final badge =
                  _isVendorApplication(data) ? 'Esnaf' : 'Kurumsal';

              return _PendingTile(
                title: title,
                subtitle: subtitle,
                badge: badge,
                onApprove: () => _approveCorporateSeller(ctx, doc.id, data),
                onReject: () => _rejectCorporateSeller(ctx, doc.id, data),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildBusinessApplications(BuildContext context) {
    return _SectionCard(
      title: 'İşletme / Kurum Başvuruları',
      icon: CupertinoIcons.building_2_fill,
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection(businessesCollection)
            .where('status', isEqualTo: 'pending')
            .snapshots(),
        builder: (ctx, snapshot) {
          return _buildSnapshotList(
            ctx,
            snapshot,
            emptyText: 'Bekleyen işletme başvurusu yok.',
            itemBuilder: (doc, data) {
              final title = _pick(data, ['name', 'businessName', 'title'],
                  fallback: 'İşletme');
              final subtitle = _pick(data, ['category', 'address', 'phone']);

              return _PendingTile(
                title: title,
                subtitle: subtitle,
                badge: data['type']?.toString() ?? 'İşletme',
                onApprove: () =>
                    _approvePendingBusiness(ctx, doc.id, data),
                onReject: () =>
                    _rejectPendingBusiness(ctx, doc.id, data),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildPendingAds(BuildContext context) {
    return _SectionCard(
      title: 'Bekleyen İlanlar',
      icon: CupertinoIcons.doc_text_fill,
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection(classifiedAdsCollection)
            .where('status', isEqualTo: 'pending')
            .snapshots(),
        builder: (ctx, snapshot) {
          return _buildSnapshotList(
            ctx,
            snapshot,
            emptyText: 'Onay bekleyen ilan yok.',
            itemBuilder: (doc, data) {
              final title = _pick(data, ['title'], fallback: 'İlan');
              final subtitle =
                  '${data['category'] ?? '-'} / ${data['price'] ?? 0} TL';

              return _PendingTile(
                title: title,
                subtitle: subtitle,
                badge: 'İlan',
                onApprove: () => _updateDocStatus(
                    ctx, classifiedAdsCollection, doc.id, 'active'),
                onReject: () => _updateDocStatus(
                    ctx, classifiedAdsCollection, doc.id, 'rejected'),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildCekGonderReports(BuildContext context) {
    return _SectionCard(
      title: 'Çek Gönder Bildirimleri',
      icon: CupertinoIcons.camera_fill,
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection(cekGonderCollection)
            .where('status', isEqualTo: 'pending')
            .snapshots(),
        builder: (ctx, snapshot) {
          return _buildSnapshotList(
            ctx,
            snapshot,
            emptyText: 'Bekleyen Çek Gönder kaydı yok.',
            itemBuilder: (doc, data) {
              final title = _pick(data, ['title', 'subject', 'category'],
                  fallback: 'Çek Gönder');
              final subtitle =
                  _pick(data, ['description', 'address', 'userName']);

              return _PendingTile(
                title: title,
                subtitle: subtitle,
                badge: 'Talep',
                onApprove: () => _updateDocStatus(
                    ctx, cekGonderCollection, doc.id, 'reviewed'),
                onReject: () => _updateDocStatus(
                    ctx, cekGonderCollection, doc.id, 'rejected'),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildSnapshotList(
    BuildContext context,
    AsyncSnapshot<QuerySnapshot> snapshot, {
    required String emptyText,
    required Widget Function(
            QueryDocumentSnapshot doc, Map<String, dynamic> data)
        itemBuilder,
  }) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CupertinoActivityIndicator()),
      );
    }

    if (snapshot.hasError) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text('Hata: ${snapshot.error}'),
      );
    }

    var docs = snapshot.data?.docs ?? [];

    if (emptyText.contains('kurumsal')) {
      docs = docs.where((doc) {
        return _isPendingApplication(doc.data() as Map<String, dynamic>);
      }).toList();
    }

    if (docs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(CupertinoIcons.checkmark_circle_fill,
                color: Colors.green, size: 16),
            const SizedBox(width: 8),
            Text(emptyText, style: const TextStyle(color: Colors.black45)),
          ],
        ),
      );
    }

    return Column(
      children: docs.map((doc) {
        final data = doc.data() as Map<String, dynamic>;
        return itemBuilder(doc, data);
      }).toList(),
    );
  }

  String _pick(Map<String, dynamic> data, List<String> keys,
      {String fallback = ''}) {
    for (final key in keys) {
      final value = data[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }
    return fallback;
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withOpacity(0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, color: const Color(0xFF6366F1)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, fontSize: 15)),
            ),
          ]),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _PendingTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badge;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _PendingTile({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.onApprove,
    required this.onReject,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(badge,
                    style: const TextStyle(
                        color: Colors.orange,
                        fontSize: 11,
                        fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
            ],
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.black54, fontSize: 13)),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onReject,
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('Reddet'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: onApprove,
                  style:
                      ElevatedButton.styleFrom(backgroundColor: Colors.green),
                  child: const Text('Onayla'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
