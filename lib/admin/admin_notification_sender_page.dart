// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pazarcik_portal/services/user_notification_service.dart';

class AdminNotificationSenderPage extends StatefulWidget {
  const AdminNotificationSenderPage({Key? key}) : super(key: key);

  @override
  State<AdminNotificationSenderPage> createState() =>
      _AdminNotificationSenderPageState();
}

class _AdminNotificationSenderPageState
    extends State<AdminNotificationSenderPage> {
  final _formKey = GlobalKey<FormState>();

  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final _linkController = TextEditingController();

  final _targetIdController = TextEditingController();
  final _targetLabelController = TextEditingController();
  final _targetExtraIdController = TextEditingController();

  final List<TextEditingController> _pollControllers = [
    TextEditingController(),
    TextEditingController(),
  ];

  String _selectedType = 'Duyuru';
  String _selectedTargetType = 'none';

  File? _selectedImage;
  bool _isLoading = false;

  final Color adminColor = const Color(0xFF0056D2);
  final Color bgGrey = const Color(0xFFF2F2F7);
  static const String _projectId = 'pazarcik-portal-7faf2';

  final Map<String, String> _targetLabels = const {
    'none': 'Yönlendirme Yok (Sadece Bilgi)',
    'url': '🌐 Web / Sosyal Medya Linki (Yukarıdaki Bağlantıya Gider)',
    'meydan': '🏛️ Pazarcık Meydan (Akış)',
    'jobs': '💼 İş İlanları Sayfası',
    'add_job': '➕ İş İlanı Ekle Sayfası',
    'classified_ads': '🛍️ Sahibinden İlanlar',
    'add_ad': '➕ Sahibinden İlan Ver',
    'businesses': '🏢 Esnaf & İşletme Rehberi',
    'add_business': '➕ Yeni İşletme Ekle',
    'news': '📰 Haberler Sayfası',
    'pharmacy': '💊 Nöbetçi Eczaneler',
    'announcements': '📢 Duyurular & Bülten',
    'cek_gonder': '📸 Çek Gönder',
    'profile': '👤 Profil Sayfası',
    'notifications': '🔔 Bildirim Merkezi',
    'job': '💼 Belirli Bir İş İlanı (Listeden Seç)',
    'ad': '🛍️ Belirli Bir Sahibinden İlanı (Listeden Seç)',
    'business': '🏢 Belirli Bir İşletme (Listeden Seç)',
    'seller': '🏪 Belirli Bir Mağaza/Esnaf (Listeden Seç)',
    'meydan_post': '💬 Belirli Bir Meydan Gönderisi (Listeden Seç)',
    'group': '👥 Belirli Bir Grup (Listeden Seç)',
    'group_poll': '📊 Grup Anketi (Gruptan Seç)',
    'food_store': '🍔 Belirli Bir Yemek Mağazası (Listeden Seç)',
    'food_product': '🍕 Belirli Bir Yemek Ürünü (Listeden Seç)',
  };

  @override
  void initState() {
    super.initState();
    assert(() {
      _sendPushMessageToTopic;
      return true;
    }());
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _linkController.dispose();
    _targetIdController.dispose();
    _targetLabelController.dispose();
    _targetExtraIdController.dispose();

    for (final c in _pollControllers) {
      c.dispose();
    }

    super.dispose();
  }

  String _normalizeUrl(String raw) {
    String url = raw.trim();

    if (url.isEmpty) return "";

    if (url.startsWith("@")) {
      final username = url.replaceFirst("@", "");
      return "https://instagram.com/$username";
    }

    if (url.startsWith("instagram.com/") || url.startsWith("www.")) {
      return "https://$url";
    }

    if (!url.startsWith("http://") && !url.startsWith("https://")) {
      return "https://$url";
    }

    return url;
  }

  bool _needsPicker(String type) {
    return [
      'ad',
      'seller',
      'business',
      'job',
      'meydan_post',
      'group',
      'group_poll',
      'food_store',
      'food_product',
    ].contains(type);
  }

  String _targetCollectionForType(String type) {
    switch (type) {
      case 'ad':
        return 'classified_ads';
      case 'seller':
        return 'customers';
      case 'business':
        return 'businesses';
      case 'job':
        return 'job_postings';
      case 'meydan_post':
        return 'meydan_posts';
      case 'group':
        return 'groups';
      case 'group_poll':
        return 'group_posts';
      case 'food_store':
        return 'sellers';
      case 'food_product':
        return 'products';
      default:
        return '';
    }
  }

  String _effectiveTargetType(String linkUrl) {
    if (_selectedTargetType != 'none') return _selectedTargetType;
    if (linkUrl.isNotEmpty) return 'url';
    return 'none';
  }

  _TargetPickerConfig? _pickerConfig(String type) {
    switch (type) {
      case 'group_poll':
        return const _TargetPickerConfig(
          collection: 'group_posts',
          titleFields: ['content', 'authorName'],
          subtitleFields: ['authorName'],
        );
      case 'ad':
        return const _TargetPickerConfig(
          collection: 'classified_ads',
          titleFields: ['title'],
          subtitleFields: ['category', 'subCategory', 'price'],
          filters: {'status': 'active'},
        );
      case 'seller':
        return const _TargetPickerConfig(
          collection: 'customers',
          titleFields: ['businessName', 'storeName', 'fullName', 'name'],
          subtitleFields: ['phone', 'phoneNumber'],
          filters: {'corporateSellerApproved': true},
        );
      case 'business':
        return const _TargetPickerConfig(
          collection: 'businesses',
          titleFields: ['name', 'businessName', 'title'],
          subtitleFields: ['category', 'address'],
        );
      case 'job':
        return const _TargetPickerConfig(
          collection: 'job_postings',
          titleFields: ['title', 'position'],
          subtitleFields: ['companyName', 'phone', 'location'],
        );
      case 'meydan_post':
        return const _TargetPickerConfig(
          collection: 'meydan_posts',
          titleFields: ['title', 'content', 'body'],
          subtitleFields: ['authorName', 'category'],
        );
      case 'group':
        return const _TargetPickerConfig(
          collection: 'groups',
          titleFields: ['name', 'title'],
          subtitleFields: ['description'],
        );
      case 'food_store':
        return const _TargetPickerConfig(
          collection: 'sellers',
          titleFields: [
            'storeName',
            'businessName',
            'shopName',
            'companyName',
            'name',
            'fullName',
            'fullname',
          ],
          subtitleFields: [
            'phone',
            'phoneNumber',
            'address',
            'businessAddress',
            'category',
          ],
        );
      case 'food_product':
        return const _TargetPickerConfig(
          collection: 'products',
          titleFields: ['name', 'title'],
          subtitleFields: ['storeName', 'category', 'price'],
        );
      default:
        return null;
    }
  }

  Future<String> _getAccessToken() async {
    throw UnsupportedError(
        'Push gonderimi Firebase Functions kuyruğuna taşındı.');
  }

  Future<void> _sendPushMessageToTopic({
    required String notificationId,
    required String title,
    required String body,
    required String type,
    required String targetType,
    required String targetId,
    required String targetLabel,
    required String targetExtraId,
    required String targetCollection,
    required String linkUrl,
    required String imageUrl,
  }) async {
    final token = await _getAccessToken();

    final response = await http.post(
      Uri.parse(
        'https://fcm.googleapis.com/v1/projects/$_projectId/messages:send',
      ),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'message': {
          'topic': 'pazarcik_duyuru',
          'notification': {
            'title': title,
            'body': body,
            if (imageUrl.isNotEmpty) 'image': imageUrl,
          },
          'data': {
            'click_action': 'FLUTTER_NOTIFICATION_CLICK',
            'notificationId': notificationId,
            'type': type,
            'targetType': targetType,
            'targetId': targetId,
            'targetLabel': targetLabel,
            'targetExtraId': targetExtraId,
            'targetCollection': targetCollection,
            'linkUrl': linkUrl,
            'imageUrl': imageUrl,
          },
          'android': {
            'priority': 'high',
            'notification': {
              'sound': 'default',
              if (imageUrl.isNotEmpty) 'image': imageUrl,
            },
          },
          'apns': {
            'payload': {
              'aps': {'sound': 'default', 'badge': 1},
            },
          },
        },
      }),
    );

    if (response.statusCode != 200) {
      throw Exception("FCM gönderim hatası: ${response.body}");
    }
  }

  Future<void> _pickImage() async {
    final pickedFile = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 72,
    );

    if (pickedFile != null) {
      setState(() => _selectedImage = File(pickedFile.path));
    }
  }

  void _openTargetPicker() {
    final config = _pickerConfig(_selectedTargetType);
    if (config == null) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) {
        return _TargetPickerSheet(
          title: _targetLabels[_selectedTargetType] ?? "Kayıt Seç",
          collection: config.collection,
          titleFields: config.titleFields,
          subtitleFields: config.subtitleFields,
          filters: config.filters,
          onSelected: (id, label, extraId) {
            setState(() {
              _targetIdController.text = id;
              _targetLabelController.text = label;
              _targetExtraIdController.text = extraId ?? '';
            });
          },
        );
      },
    );
  }

  Future<void> _sendNotification() async {
    if (!_formKey.currentState!.validate()) return;

    if (_selectedType == 'Anket') {
      final options = _pollControllers
          .map((c) => c.text.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      if (options.length < 2) {
        _showToast("Anket için en az 2 seçenek girmelisiniz.", Colors.red);
        return;
      }
    }

    if (_needsPicker(_selectedTargetType) &&
        _targetIdController.text.trim().isEmpty) {
      _showToast("Lütfen yönlendirilecek kaydı seçin.", Colors.red);
      return;
    }

    setState(() => _isLoading = true);

    try {
      String imageUrl = "";

      if (_selectedImage != null) {
        final fileName = DateTime.now().millisecondsSinceEpoch.toString();
        final ref = FirebaseStorage.instance
            .ref()
            .child('notifications/images/$fileName.jpg');

        await ref.putFile(_selectedImage!);
        imageUrl = await ref.getDownloadURL();
      }

      final linkUrl = _normalizeUrl(_linkController.text);
      final targetType = _effectiveTargetType(linkUrl);
      final targetCollection = _targetCollectionForType(targetType);

      final pollOptions = _selectedType == 'Anket'
          ? _pollControllers
              .map((c) => c.text.trim())
              .where((e) => e.isNotEmpty)
              .toList()
          : <String>[];

      final targetLabel = _targetLabelController.text.trim().isNotEmpty
          ? _targetLabelController.text.trim()
          : (_targetLabels[targetType] ?? '');

      final docRef =
          await FirebaseFirestore.instance.collection('app_notifications').add({
        'title': _titleController.text.trim(),
        'body': _bodyController.text.trim(),
        'type': _selectedType,
        'imageUrl': imageUrl,
        'linkUrl': linkUrl,
        'targetType': targetType,
        'targetId': _targetIdController.text.trim(),
        'targetLabel': targetLabel,
        'targetExtraId': _targetExtraIdController.text.trim(),
        'targetCollection': targetCollection,
        'pollOptions': pollOptions,
        'senderId': FirebaseAuth.instance.currentUser?.uid ?? 'admin',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'isActive': true,
        'pushStatus': 'queued',
        'readCount': 0,
      });

      await FirebaseFirestore.instance
          .collection('notification_send_requests')
          .add({
        'notificationId': docRef.id,
        'title': _titleController.text.trim(),
        'body': _bodyController.text.trim(),
        'type': _selectedType,
        'targetType': targetType,
        'targetId': _targetIdController.text.trim(),
        'targetLabel': targetLabel,
        'targetExtraId': _targetExtraIdController.text.trim(),
        'targetCollection': targetCollection,
        'linkUrl': linkUrl,
        'imageUrl': imageUrl,
        'pollOptions': pollOptions,
        'topic': 'pazarcik_duyuru',
        'requestedBy': FirebaseAuth.instance.currentUser?.uid ?? 'admin',
        'requestedAt': FieldValue.serverTimestamp(),
        'status': 'queued',
      });

      if (!mounted) return;

      _showSuccessDialog();
      _clearForm();
    } catch (e) {
      _showToast("Hata oluştu: $e", Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _clearForm() {
    _titleController.clear();
    _bodyController.clear();
    _linkController.clear();
    _targetIdController.clear();
    _targetLabelController.clear();
    _targetExtraIdController.clear();

    for (final c in _pollControllers) {
      c.clear();
    }

    setState(() {
      _selectedImage = null;
      _selectedType = 'Duyuru';
      _selectedTargetType = 'none';
    });
  }

  Future<void> _toggleNotificationStatus(String docId, bool current) async {
    await FirebaseFirestore.instance
        .collection('app_notifications')
        .doc(docId)
        .update({
      'isActive': !current,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _deleteNotification(String docId) async {
    final confirm = await showCupertinoDialog<bool>(
      context: context,
      builder: (_) => CupertinoAlertDialog(
        title: const Text("Bildirimi Sil"),
        content:
            const Text("Bu bildirimi kalıcı olarak silmek istiyor musunuz?"),
        actions: [
          CupertinoDialogAction(
            child: const Text("Vazgeç"),
            onPressed: () => Navigator.pop(context, false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text("Sil"),
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    await FirebaseFirestore.instance
        .collection('app_notifications')
        .doc(docId)
        .delete();
  }

  void _showReadUsers(String notificationId, {String notifTitle = ''}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NotificationAudienceSheet(
        notificationId: notificationId,
        notificationTitle: notifTitle,
        adminColor: adminColor,
      ),
    );
  }

  void _showPollResults(String notificationId, List pollOptions) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AdminBottomSheet(
        title: "Anket Sonuçları",
        child: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('app_notifications')
              .doc(notificationId)
              .collection('votes')
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: CupertinoActivityIndicator());
            }

            final docs = snapshot.data!.docs;
            final Map<String, int> counts = {
              for (final option in pollOptions) option.toString(): 0,
            };

            for (final doc in docs) {
              final data = doc.data() as Map<String, dynamic>;
              final choice = (data['choice'] ?? '').toString();

              if (counts.containsKey(choice)) {
                counts[choice] = counts[choice]! + 1;
              }
            }

            final total = docs.length;

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  "Toplam oy: $total",
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 16),
                ...counts.entries.map((entry) {
                  final percent =
                      total == 0 ? 0.0 : (entry.value / total).clamp(0.0, 1.0);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.key,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              "${entry.value} oy",
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: percent,
                            minHeight: 8,
                            backgroundColor: Colors.black12,
                            color: adminColor,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showNotificationActions(String docId, bool isActive) {
    showCupertinoModalPopup(
      context: context,
      builder: (_) => CupertinoActionSheet(
        title: const Text("Bildirim İşlemleri"),
        actions: [
          CupertinoActionSheetAction(
            child: Text(isActive ? "Pasife Al" : "Aktif Et"),
            onPressed: () {
              Navigator.pop(context);
              _toggleNotificationStatus(docId, isActive);
            },
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            child: const Text("Sil"),
            onPressed: () {
              Navigator.pop(context);
              _deleteNotification(docId);
            },
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          child: const Text("İptal"),
          onPressed: () => Navigator.pop(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgGrey,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: Text(
          "Bildirim Yönetimi",
          style: GoogleFonts.inter(
            color: Colors.black,
            fontWeight: FontWeight.w900,
            fontSize: 16,
          ),
        ),
        leading: IconButton(
          icon: const Icon(CupertinoIcons.left_chevron, color: Colors.black),
          onPressed: () => Navigator.pop(context),
        ),
      ),
          body: _isLoading
              ? const Center(child: CupertinoActivityIndicator(radius: 15))
              : DefaultTabController(
                  length: 3,
                  child: Column(
                    children: [
                      Container(
                        color: Colors.white,
                        child: const TabBar(
                          labelColor: Color(0xFF0056D2),
                          unselectedLabelColor: Colors.grey,
                          indicatorColor: Color(0xFF0056D2),
                          isScrollable: false,
                          labelStyle: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 12.5),
                          tabs: [
                            Tab(text: "Yeni Gönder"),
                            Tab(text: "Genel & Okunma"),
                            Tab(text: "Kişisel Takip"),
                          ],
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            _buildCreateForm(),
                            _buildSentNotifications(),
                            _buildPersonalNotificationsAudit(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildCreateForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      physics: const BouncingScrollPhysics(),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle("BİLDİRİM TÜRÜ"),
            _buildTypeSelector(),
            const SizedBox(height: 22),
            _buildSectionTitle("İÇERİK"),
            _buildTextField(
              _titleController,
              "Bildirim başlığı",
              CupertinoIcons.textbox,
            ),
            _buildTextField(
              _bodyController,
              "Açıklama / mesaj detayı",
              CupertinoIcons.text_alignleft,
              maxLines: 4,
            ),
            const SizedBox(height: 10),
            _buildSectionTitle("DIŞ BAĞLANTI"),
            _buildOptionalTextField(
              _linkController,
              "Instagram profili, web sitesi veya dış bağlantı",
              CupertinoIcons.link,
            ),
            const SizedBox(height: 10),
            _buildSectionTitle("UYGULAMA İÇİ YÖNLENDİRME"),
            _buildTargetSelector(),
            if (_needsPicker(_selectedTargetType)) _buildTargetPickButton(),
            if (_selectedTargetType != 'none' &&
                !_needsPicker(_selectedTargetType))
              _buildStaticTargetInfo(),
            if (_selectedType == 'Anket') _buildPollOptions(),
            const SizedBox(height: 22),
            _buildSectionTitle("GÖRSEL"),
            _buildImageUploader(),
            const SizedBox(height: 32),
            _buildSubmitButton(),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildSentNotifications() {
    return Column(
      children: [
        _buildGlobalPermissionOverviewBanner(),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('app_notifications')
                .orderBy('createdAt', descending: true)
                .limit(50)
                .snapshots(),
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const Center(child: CupertinoActivityIndicator());
              }

              final docs = snapshot.data!.docs;

              if (docs.isEmpty) {
                return const Center(child: Text("Henüz bildirim gönderilmedi."));
              }

              return StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('customers')
                    .snapshots(),
                builder: (context, custSnap) {
                  final totalCustomers = custSnap.data?.docs.length ?? 0;

                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    physics: const BouncingScrollPhysics(),
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data() as Map<String, dynamic>;

                      final title = (data['title'] ?? '').toString();
                      final body = (data['body'] ?? '').toString();
                      final type = (data['type'] ?? 'Duyuru').toString();
                      final linkUrl = (data['linkUrl'] ?? '').toString();
                      final targetType =
                          (data['targetType'] ?? 'none').toString();
                      final targetLabel =
                          (data['targetLabel'] ?? '').toString();
                      final pushStatus = (data['pushStatus'] ?? '').toString();
                      final isActive = data['isActive'] == true;
                      final pollOptions = data['pollOptions'] as List? ?? [];
                      final directSent =
                          (data['directSuccessCount'] as num?)?.toInt();
                      final Timestamp? createdAt = data['createdAt'];

                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border:
                              Border.all(color: Colors.black.withOpacity(0.05)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _miniBadge(type, adminColor),
                                _miniBadge(
                                  isActive ? "Aktif" : "Pasif",
                                  isActive ? Colors.green : Colors.orange,
                                ),
                                if (pushStatus.isNotEmpty)
                                  _miniBadge(
                                    pushStatus == 'sent'
                                        ? "Push Gönderildi"
                                        : pushStatus,
                                    pushStatus == 'sent'
                                        ? Colors.green
                                        : Colors.blueGrey,
                                  ),
                                if (directSent != null && directSent > 0)
                                  _miniBadge(
                                      "📲 $directSent Cihaz", Colors.teal),
                                if (linkUrl.isNotEmpty)
                                  _miniBadge("Dış Link", Colors.purple),
                                if (targetType != 'none' && targetType != 'url')
                                  _miniBadge(
                                    targetLabel.isNotEmpty
                                        ? targetLabel
                                        : (_targetLabels[targetType] ??
                                            targetType),
                                    Colors.deepPurple,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                if (createdAt != null)
                                  Text(
                                    DateFormat('dd MMM HH:mm', 'tr_TR')
                                        .format(createdAt.toDate()),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.black45,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.black54),
                            ),
                            const SizedBox(height: 12),
                            // Canlı Okuyan / Okumayan Sayaç Özeti
                            StreamBuilder<QuerySnapshot>(
                              stream: FirebaseFirestore.instance
                                  .collection('app_notifications')
                                  .doc(doc.id)
                                  .collection('reads')
                                  .snapshots(),
                              builder: (context, readSnap) {
                                final readCount =
                                    readSnap.data?.docs.length ??
                                        ((data['readCount'] as num?)?.toInt() ??
                                            0);
                                final unreadCount = totalCustomers > readCount
                                    ? (totalCustomers - readCount)
                                    : 0;
                                final pct = totalCustomers > 0
                                    ? (readCount / totalCustomers)
                                        .clamp(0.0, 1.0)
                                    : 0.0;

                                return Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(13),
                                    border: Border.all(
                                        color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                              CupertinoIcons
                                                  .checkmark_seal_fill,
                                              size: 15,
                                              color: Color(0xFF10B981)),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Okuyan: $readCount',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                          const SizedBox(width: 14),
                                          const Icon(CupertinoIcons.clock_fill,
                                              size: 15,
                                              color: Color(0xFFEF4444)),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Okumayan: $unreadCount',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFFDC2626),
                                            ),
                                          ),
                                          const Spacer(),
                                          Text(
                                            '%${(pct * 100).toStringAsFixed(0)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w900,
                                              color: adminColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 7),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(99),
                                        child: LinearProgressIndicator(
                                          value: pct,
                                          minHeight: 6,
                                          backgroundColor:
                                              const Color(0xFFE2E8F0),
                                          color: const Color(0xFF10B981),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => _showReadUsers(
                                      doc.id,
                                      notifTitle: title,
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor:
                                          adminColor.withOpacity(0.1),
                                      foregroundColor: adminColor,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    icon: const Icon(CupertinoIcons.person_2_fill,
                                        size: 17),
                                    label: const Text(
                                      "Kim Okudu / Okumadı?",
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ),
                                if (type == 'Anket') ...[
                                  const SizedBox(width: 8),
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        _showPollResults(doc.id, pollOptions),
                                    icon: const Icon(Icons.poll_outlined,
                                        size: 17),
                                    label: const Text("Anket"),
                                  ),
                                ],
                                const SizedBox(width: 6),
                                CupertinoButton(
                                  padding: EdgeInsets.zero,
                                  child: const Icon(
                                      CupertinoIcons.ellipsis_vertical),
                                  onPressed: () => _showNotificationActions(
                                    doc.id,
                                    isActive,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  /// Üstte kaç kullanıcının bildirim izninin açık (fcmToken kayıtlı) / kaçının kapalı olduğunu özetler
  Widget _buildGlobalPermissionOverviewBanner() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('customers').snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final docs = snap.data!.docs;
        int tokenActive = 0;
        int explicitDenied = 0;
        for (final d in docs) {
          final m = d.data() as Map<String, dynamic>;
          final tk = (m['fcmToken'] ?? '').toString().trim();
          final st = (m['notifPermissionStatus'] ?? '').toString();
          if (tk.length > 20 && st != 'denied') {
            tokenActive++;
          }
          if (st == 'denied' || m['notificationsEnabled'] == false) {
            explicitDenied++;
          }
        }
        final noToken = docs.length - tokenActive;

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: adminColor.withOpacity(0.15)),
          ),
          child: Row(
            children: [
              _statPill(
                label: 'Toplam Üye',
                value: '${docs.length}',
                color: adminColor,
                icon: CupertinoIcons.person_3_fill,
              ),
              const SizedBox(width: 8),
              _statPill(
                label: 'Bildirimi Açık',
                value: '$tokenActive',
                color: const Color(0xFF10B981),
                icon: CupertinoIcons.bell_fill,
              ),
              const SizedBox(width: 8),
              _statPill(
                label: 'İzni Kapalı / Yok',
                value: '$noToken${explicitDenied > 0 ? " ($explicitDenied red)" : ""}',
                color: const Color(0xFFF59E0B),
                icon: CupertinoIcons.bell_slash_fill,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _statPill({
    required String label,
    required String value,
    required Color color,
    required IconData icon,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 13, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Kişiye özel gönderilen bildirimlerin (notifications koleksiyonu) kim tarafından okunup okunmadığını gösterir
  Widget _buildPersonalNotificationsAudit() {
    return _PersonalNotificationsAuditView(adminColor: adminColor);
  }

  Widget _buildTargetSelector() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.black.withOpacity(0.05)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _selectedTargetType,
          isExpanded: true,
          items: _targetLabels.entries.map((entry) {
            return DropdownMenuItem<String>(
              value: entry.key,
              child: Text(
                entry.value,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            );
          }).toList(),
          onChanged: (value) {
            if (value == null) return;

            setState(() {
              _selectedTargetType = value;
              _targetIdController.clear();
              _targetLabelController.clear();
              _targetExtraIdController.clear();
            });
          },
        ),
      ),
    );
  }

  Widget _buildTargetPickButton() {
    final hasSelection = _targetIdController.text.trim().isNotEmpty;
    final label = _targetLabelController.text.trim();

    return GestureDetector(
      onTap: _openTargetPicker,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: Colors.black.withOpacity(0.05)),
        ),
        child: Row(
          children: [
            Icon(
              hasSelection
                  ? CupertinoIcons.checkmark_circle_fill
                  : CupertinoIcons.search,
              color: hasSelection ? Colors.green : adminColor,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                hasSelection ? "Seçildi: $label" : "Kayıt seç",
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: hasSelection ? Colors.green : Colors.black87,
                ),
              ),
            ),
            const Icon(CupertinoIcons.chevron_right, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildStaticTargetInfo() {
    final isUrl = _selectedTargetType == 'url';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEBF3FF),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: adminColor.withOpacity(0.15)),
      ),
      child: Row(
        children: [
          Icon(
            isUrl ? CupertinoIcons.link : CupertinoIcons.info_circle_fill,
            color: adminColor,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isUrl
                  ? "Kullanıcılar yukarıdaki 'Dış Bağlantı' alanında belirtilen web veya sosyal medya linkine yönlendirilir."
                  : "Bu hedef için liste seçimi gerekmez. Bildirime tıklandığında doğrudan ${_targetLabels[_selectedTargetType]} açılır.",
              style: TextStyle(
                color: adminColor,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPollOptions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(child: _buildSectionTitle("ANKET SEÇENEKLERİ")),
            if (_pollControllers.length < 5)
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _pollControllers.add(TextEditingController());
                  });
                },
                icon: Icon(
                  CupertinoIcons.add_circled_solid,
                  color: adminColor,
                  size: 16,
                ),
                label: Text(
                  "Seçenek Ekle",
                  style: TextStyle(color: adminColor, fontSize: 12),
                ),
              ),
          ],
        ),
        ...List.generate(_pollControllers.length, (index) {
          return Row(
            children: [
              Expanded(
                child: _buildTextField(
                  _pollControllers[index],
                  "${index + 1}. seçenek",
                  CupertinoIcons.list_bullet,
                ),
              ),
              if (_pollControllers.length > 2)
                IconButton(
                  icon: const Icon(
                    CupertinoIcons.minus_circle_fill,
                    color: Colors.red,
                  ),
                  onPressed: () {
                    setState(() {
                      _pollControllers[index].dispose();
                      _pollControllers.removeAt(index);
                    });
                  },
                ),
            ],
          );
        }),
      ],
    );
  }

  Widget _buildTypeSelector() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
      ),
      child: CupertinoSegmentedControl<String>(
        padding: const EdgeInsets.all(5),
        groupValue: _selectedType,
        selectedColor: adminColor,
        borderColor: Colors.transparent,
        pressedColor: adminColor.withOpacity(0.16),
        children: {
          'Duyuru': _segmentText("Duyuru"),
          'Anket': _segmentText("Anket"),
        },
        onValueChanged: (val) => setState(() => _selectedType = val),
      ),
    );
  }

  Widget _segmentText(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        text,
        style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 5, bottom: 8),
      child: Text(
        title,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w900,
          color: Colors.black45,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String hint,
    IconData icon, {
    int maxLines = 1,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.black.withOpacity(0.05)),
      ),
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        validator: (v) => v!.trim().isEmpty ? "Bu alan zorunludur" : null,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          prefixIcon: maxLines == 1
              ? Icon(icon, color: adminColor.withOpacity(0.65), size: 20)
              : null,
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.black26, fontSize: 14),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.all(16),
        ),
      ),
    );
  }

  Widget _buildOptionalTextField(
    TextEditingController controller,
    String hint,
    IconData icon,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.black.withOpacity(0.05)),
      ),
      child: TextFormField(
        controller: controller,
        validator: (_) => null,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: adminColor.withOpacity(0.65), size: 20),
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.black26, fontSize: 14),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.all(16),
        ),
      ),
    );
  }

  Widget _buildImageUploader() {
    return GestureDetector(
      onTap: _pickImage,
      child: Container(
        height: 158,
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: adminColor.withOpacity(0.25), width: 1.4),
        ),
        child: _selectedImage != null
            ? Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: Image.file(
                      _selectedImage!,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                  ),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedImage = null),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          CupertinoIcons.xmark_circle_fill,
                          color: Colors.red,
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    CupertinoIcons.photo_on_rectangle,
                    color: adminColor.withOpacity(0.5),
                    size: 40,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "Galeriden görsel seçin",
                    style: TextStyle(
                      color: adminColor.withOpacity(0.75),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: adminColor,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
        onPressed: _sendNotification,
        icon: const Icon(CupertinoIcons.paperplane_fill, color: Colors.white),
        label: Text(
          "KULLANICILARA GÖNDER",
          style: GoogleFonts.inter(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 14,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }

  Widget _miniBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  void _showToast(String message, Color color) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showSuccessDialog() {
    showCupertinoDialog(
      context: context,
      builder: (_) => CupertinoAlertDialog(
        title: const Text("Başarıyla Gönderildi"),
        content: const Text(
          "Bildirim sisteme kaydedildi ve kullanıcılara push olarak gönderildi.",
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text("Tamam"),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}

class _AdminBottomSheet extends StatelessWidget {
  final String title;
  final Widget child;

  const _AdminBottomSheet({
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.78,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.black12,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

class _TargetPickerConfig {
  final String collection;
  final List<String> titleFields;
  final List<String> subtitleFields;
  final Map<String, dynamic> filters;

  const _TargetPickerConfig({
    required this.collection,
    required this.titleFields,
    required this.subtitleFields,
    this.filters = const {},
  });
}

class _TargetPickerSheet extends StatefulWidget {
  final String title;
  final String collection;
  final List<String> titleFields;
  final List<String> subtitleFields;
  final Map<String, dynamic> filters;
  final void Function(String id, String label, String? extraId) onSelected;

  const _TargetPickerSheet({
    required this.title,
    required this.collection,
    required this.titleFields,
    required this.subtitleFields,
    required this.filters,
    required this.onSelected,
  });

  @override
  State<_TargetPickerSheet> createState() => _TargetPickerSheetState();
}

class _TargetPickerSheetState extends State<_TargetPickerSheet> {
  String search = "";

  String _firstValue(Map<String, dynamic> data, List<String> fields) {
    for (final field in fields) {
      final value = data[field];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }
    return "";
  }

  @override
  Widget build(BuildContext context) {
    Query query = FirebaseFirestore.instance.collection(widget.collection);

    widget.filters.forEach((key, value) {
      query = query.where(key, isEqualTo: value);
    });

    query = query.limit(80);

    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.82,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.black12,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.title,
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 17,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: CupertinoSearchTextField(
                placeholder: "Ara",
                onChanged: (v) => setState(() => search = v.toLowerCase()),
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: query.snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CupertinoActivityIndicator());
                  }

                  var docs = snapshot.data!.docs;

                  if (search.isNotEmpty) {
                    docs = docs.where((doc) {
                      final data = doc.data() as Map<String, dynamic>;
                      final title =
                          _firstValue(data, widget.titleFields).toLowerCase();
                      final subtitle = _firstValue(data, widget.subtitleFields)
                          .toLowerCase();
                      return title.contains(search) ||
                          subtitle.contains(search);
                    }).toList();
                  }

                  if (docs.isEmpty) {
                    return const Center(child: Text("Kayıt bulunamadı."));
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data() as Map<String, dynamic>;

                      final rawLabel = _firstValue(data, widget.titleFields);
                      final label = rawLabel.isEmpty ? "Başlıksız" : rawLabel;
                      final subtitle = _firstValue(data, widget.subtitleFields);

                      final extraId = (data['storeId'] ??
                              data['sellerId'] ??
                              data['ownerId'] ??
                              '')
                          .toString();

                      return ListTile(
                        leading: const CircleAvatar(
                          child: Icon(CupertinoIcons.link),
                        ),
                        title: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: subtitle.isEmpty
                            ? null
                            : Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                        trailing: const Icon(CupertinoIcons.chevron_right),
                        onTap: () {
                          widget.onSelected(doc.id, label, extraId);
                          Navigator.pop(context);
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Kim Okudu / Kim Okumadı Detaylı Yönetici Paneli Çekmecesi
// ─────────────────────────────────────────────────────────────────────────────
class _NotificationAudienceSheet extends StatefulWidget {
  final String notificationId;
  final String notificationTitle;
  final Color adminColor;

  const _NotificationAudienceSheet({
    required this.notificationId,
    required this.notificationTitle,
    required this.adminColor,
  });

  @override
  State<_NotificationAudienceSheet> createState() =>
      _NotificationAudienceSheetState();
}

class _NotificationAudienceSheetState
    extends State<_NotificationAudienceSheet> {
  String _search = '';
  int _selectedTab = 0; // 0: Okuyanlar, 1: Okumayanlar
  bool _onlyNotifDisabledInUnread = false;

  String _resolveCustomerName(Map<String, dynamic> d) {
    for (final k in ['fullName', 'fullname', 'name', 'businessName', 'storeName']) {
      final v = (d[k] ?? '').toString().trim();
      if (v.isNotEmpty) return v;
    }
    final email = (d['email'] ?? '').toString().trim();
    if (email.isNotEmpty) return email;
    return 'İsimsiz Üye';
  }

  String _resolveCustomerContact(Map<String, dynamic> d) {
    final phone = (d['phone'] ?? d['phoneNumber'] ?? '').toString().trim();
    final email = (d['email'] ?? '').toString().trim();
    if (phone.isNotEmpty && email.isNotEmpty) return '$phone • $email';
    if (phone.isNotEmpty) return phone;
    if (email.isNotEmpty) return email;
    return '';
  }

  Future<void> _remindSingleUser(String uid, String userName) async {
    try {
      await UserNotificationService.instance.sendNotificationToUser(
        targetUid: uid,
        title: widget.notificationTitle.isNotEmpty
            ? '🔔 Hatırlatma: ${widget.notificationTitle}'
            : '🔔 Okunmamış Önemli Bildiriminiz Var',
        body:
            'Pazarcık Portal üzerinden gönderilen duyuruyu henüz incelemediniz. Detaylar için dokunun.',
        type: 'admin_reminder',
        docId: widget.notificationId,
        extraData: {
          'notificationId': widget.notificationId,
          'targetType': 'notifications',
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$userName kullanıcısına özel hatırlatma gönderildi.'),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Hatırlatma gönderilemedi: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.86,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('app_notifications')
              .doc(widget.notificationId)
              .collection('reads')
              .snapshots(),
          builder: (context, readsSnap) {
            return StreamBuilder<QuerySnapshot>(
              stream:
                  FirebaseFirestore.instance.collection('customers').snapshots(),
              builder: (context, custSnap) {
                if (!readsSnap.hasData || !custSnap.hasData) {
                  return const Center(child: CupertinoActivityIndicator());
                }

                final readDocs = readsSnap.data!.docs;
                final customerDocs = custSnap.data!.docs;

                final Map<String, Map<String, dynamic>> customerMap = {
                  for (final c in customerDocs)
                    c.id: (c.data() as Map<String, dynamic>),
                };

                final Map<String, Map<String, dynamic>> readsByUid = {};
                for (final r in readDocs) {
                  final rd = r.data() as Map<String, dynamic>;
                  final uid = (rd['uid'] ?? r.id).toString();
                  readsByUid[uid] = rd;
                }

                // 1) OKUYANLAR LİSTESİ (En son okuyandan eskiye)
                final List<Map<String, dynamic>> readEntries = [];
                readsByUid.forEach((uid, rd) {
                  final cData = customerMap[uid] ?? {};
                  final nameFromRead = (rd['userName'] ?? '').toString().trim();
                  final displayName = cData.isNotEmpty
                      ? _resolveCustomerName(cData)
                      : (nameFromRead.isNotEmpty ? nameFromRead : uid);
                  final contact = cData.isNotEmpty
                      ? _resolveCustomerContact(cData)
                      : [
                          (rd['userPhone'] ?? '').toString().trim(),
                          (rd['userEmail'] ?? '').toString().trim()
                        ].where((s) => s.isNotEmpty).join(' • ');

                  readEntries.add({
                    'uid': uid,
                    'name': displayName,
                    'contact': contact,
                    'readAt': rd['readAt'] as Timestamp?,
                    'source': (rd['source'] ?? 'inbox').toString(),
                    'platform': (rd['platform'] ??
                            cData['notifPlatform'] ??
                            '')
                        .toString(),
                  });
                });

                readEntries.sort((a, b) {
                  final t1 = a['readAt'] as Timestamp?;
                  final t2 = b['readAt'] as Timestamp?;
                  if (t1 == null && t2 == null) return 0;
                  if (t1 == null) return 1;
                  if (t2 == null) return -1;
                  return t2.compareTo(t1);
                });

                // 2) OKUMAYANLAR LİSTESİ
                final List<Map<String, dynamic>> unreadEntries = [];
                for (final c in customerDocs) {
                  if (readsByUid.containsKey(c.id)) continue;
                  final cData = c.data() as Map<String, dynamic>;
                  final fcmToken =
                      (cData['fcmToken'] ?? '').toString().trim();
                  final permStatus =
                      (cData['notifPermissionStatus'] ?? '').toString();
                  final hasActivePush =
                      fcmToken.length > 20 && permStatus != 'denied';

                  unreadEntries.add({
                    'uid': c.id,
                    'name': _resolveCustomerName(cData),
                    'contact': _resolveCustomerContact(cData),
                    'hasActivePush': hasActivePush,
                    'permStatus': permStatus,
                    'lastActive': cData['lastActive'] as Timestamp?,
                  });
                }

                unreadEntries.sort((a, b) {
                  final t1 = a['lastActive'] as Timestamp?;
                  final t2 = b['lastActive'] as Timestamp?;
                  if (t1 == null && t2 == null) {
                    return (a['name'] as String)
                        .compareTo(b['name'] as String);
                  }
                  if (t1 == null) return 1;
                  if (t2 == null) return -1;
                  return t2.compareTo(t1);
                });

                final filteredReads = readEntries.where((e) {
                  if (_search.isEmpty) return true;
                  final q = _search.toLowerCase();
                  return (e['name'] as String).toLowerCase().contains(q) ||
                      (e['contact'] as String).toLowerCase().contains(q) ||
                      (e['uid'] as String).toLowerCase().contains(q);
                }).toList();

                final filteredUnreads = unreadEntries.where((e) {
                  if (_onlyNotifDisabledInUnread &&
                      (e['hasActivePush'] == true)) {
                    return false;
                  }
                  if (_search.isEmpty) return true;
                  final q = _search.toLowerCase();
                  return (e['name'] as String).toLowerCase().contains(q) ||
                      (e['contact'] as String).toLowerCase().contains(q) ||
                      (e['uid'] as String).toLowerCase().contains(q);
                }).toList();

                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.black12,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                      child: Column(
                        children: [
                          Text(
                            widget.notificationTitle.isNotEmpty
                                ? widget.notificationTitle
                                : 'Bildirim Okunma Raporu',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 12),
                          // Sekme Seçici: Okuyanlar vs Okumayanlar
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () =>
                                        setState(() => _selectedTab = 0),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: _selectedTab == 0
                                            ? Colors.white
                                            : Colors.transparent,
                                        borderRadius:
                                            BorderRadius.circular(11),
                                        boxShadow: _selectedTab == 0
                                            ? [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withOpacity(0.06),
                                                  blurRadius: 6,
                                                )
                                              ]
                                            : null,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          const Icon(
                                            CupertinoIcons
                                                .checkmark_circle_fill,
                                            size: 16,
                                            color: Color(0xFF10B981),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Okuyanlar (${readEntries.length})',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                              color: _selectedTab == 0
                                                  ? const Color(0xFF059669)
                                                  : Colors.black54,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () =>
                                        setState(() => _selectedTab = 1),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: _selectedTab == 1
                                            ? Colors.white
                                            : Colors.transparent,
                                        borderRadius:
                                            BorderRadius.circular(11),
                                        boxShadow: _selectedTab == 1
                                            ? [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withOpacity(0.06),
                                                  blurRadius: 6,
                                                )
                                              ]
                                            : null,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          const Icon(
                                            CupertinoIcons.eye_slash_fill,
                                            size: 16,
                                            color: Color(0xFFEF4444),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Okumayanlar (${unreadEntries.length})',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                              color: _selectedTab == 1
                                                  ? const Color(0xFFDC2626)
                                                  : Colors.black54,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          CupertinoSearchTextField(
                            placeholder: 'İsim, telefon veya e-posta ara...',
                            onChanged: (v) => setState(() => _search = v.trim()),
                          ),
                          if (_selectedTab == 1) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                FilterChip(
                                  selected: _onlyNotifDisabledInUnread,
                                  label: const Text(
                                    'Sadece Bildirimi Kapalı Olanlar',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700),
                                  ),
                                  selectedColor:
                                      const Color(0xFFF59E0B).withOpacity(0.2),
                                  onSelected: (v) => setState(
                                      () => _onlyNotifDisabledInUnread = v),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: _selectedTab == 0
                          ? _buildReadsList(filteredReads)
                          : _buildUnreadsList(filteredUnreads),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildReadsList(List<Map<String, dynamic>> list) {
    if (list.isEmpty) {
      return const Center(
        child: Text(
          'Henüz bu bildirimi okuyan kullanıcı bulunmuyor.',
          style: TextStyle(color: Colors.black45, fontWeight: FontWeight.w600),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = list[index];
        final ts = item['readAt'] as Timestamp?;
        final timeStr = ts != null
            ? DateFormat('dd MMM yyyy • HH:mm', 'tr_TR').format(ts.toDate())
            : 'Az önce';
        final source = (item['source'] ?? '').toString();
        final sourceLabel = source == 'push_click'
            ? '📲 Push Bildirime Tıkladı'
            : (source == 'poll_vote'
                ? '📊 Ankete Oy Verdi'
                : '🔔 Bildirim Kutusunda Okudu');

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FDF4),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFBBF7D0)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: const Color(0xFF10B981).withOpacity(0.15),
                child: const Icon(
                  CupertinoIcons.checkmark_seal_fill,
                  color: Color(0xFF059669),
                  size: 19,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['name'] as String,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    if ((item['contact'] as String).isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item['contact'] as String,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      '$sourceLabel • $timeStr',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUnreadsList(List<Map<String, dynamic>> list) {
    if (list.isEmpty) {
      return const Center(
        child: Text(
          'Harika! Tüm üyeler okumuş veya filtreye uygun sonuç yok.',
          style: TextStyle(color: Colors.black45, fontWeight: FontWeight.w600),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = list[index];
        final hasPush = item['hasActivePush'] == true;
        final uid = item['uid'] as String;
        final name = item['name'] as String;

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFECACA)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: const Color(0xFFEF4444).withOpacity(0.12),
                child: const Icon(
                  CupertinoIcons.clock_fill,
                  color: Color(0xFFDC2626),
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    if ((item['contact'] as String).isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item['contact'] as String,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.black54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          hasPush
                              ? CupertinoIcons.bell_fill
                              : CupertinoIcons.bell_slash_fill,
                          size: 12,
                          color: hasPush
                              ? const Color(0xFF059669)
                              : const Color(0xFFD97706),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            hasPush
                                ? 'Bildirim Açık (Henüz Tıklamadı)'
                                : 'Bildirim İzni Kapalı / Token Yok',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: hasPush
                                  ? const Color(0xFF059669)
                                  : const Color(0xFFD97706),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => _remindSingleUser(uid, name),
                style: TextButton.styleFrom(
                  backgroundColor: widget.adminColor,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                icon: const Icon(CupertinoIcons.bell, size: 13),
                label: const Text(
                  'Hatırlat',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Kişisel Bildirimler (notifications koleksiyonu) Okundu / Okunmadı Takibi
// ─────────────────────────────────────────────────────────────────────────────
class _PersonalNotificationsAuditView extends StatefulWidget {
  final Color adminColor;
  const _PersonalNotificationsAuditView({required this.adminColor});

  @override
  State<_PersonalNotificationsAuditView> createState() =>
      _PersonalNotificationsAuditViewState();
}

class _PersonalNotificationsAuditViewState
    extends State<_PersonalNotificationsAuditView> {
  String _filter = 'all'; // all, read, unread
  String _search = '';

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('customers').snapshots(),
      builder: (context, custSnap) {
        final Map<String, Map<String, dynamic>> customerMap = {
          for (final d in (custSnap.data?.docs ?? []))
            d.id: (d.data() as Map<String, dynamic>),
        };

        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('notifications')
              .limit(120)
              .snapshots(),
          builder: (context, notifSnap) {
            if (!notifSnap.hasData) {
              return const Center(child: CupertinoActivityIndicator());
            }

            final rawDocs = List<QueryDocumentSnapshot>.from(notifSnap.data!.docs);
            rawDocs.sort((a, b) {
              final ad = a.data() as Map<String, dynamic>;
              final bd = b.data() as Map<String, dynamic>;
              final t1 = (ad['createdAt'] ?? ad['time']) as Timestamp?;
              final t2 = (bd['createdAt'] ?? bd['time']) as Timestamp?;
              if (t1 == null && t2 == null) return 0;
              if (t1 == null) return 1;
              if (t2 == null) return -1;
              return t2.compareTo(t1);
            });

            int readTotal = 0;
            int unreadTotal = 0;
            for (final doc in rawDocs) {
              final d = doc.data() as Map<String, dynamic>;
              if (d['isRead'] == true) {
                readTotal++;
              } else {
                unreadTotal++;
              }
            }

            final filtered = rawDocs.where((doc) {
              final d = doc.data() as Map<String, dynamic>;
              final isRead = d['isRead'] == true;
              if (_filter == 'read' && !isRead) return false;
              if (_filter == 'unread' && isRead) return false;

              if (_search.isNotEmpty) {
                final q = _search.toLowerCase();
                final toUid = (d['to'] ?? d['uid'] ?? '').toString();
                final c = customerMap[toUid] ?? {};
                final cName = (c['fullName'] ??
                        c['fullname'] ??
                        c['name'] ??
                        c['email'] ??
                        toUid)
                    .toString()
                    .toLowerCase();
                final cPhone =
                    (c['phone'] ?? c['phoneNumber'] ?? '').toString().toLowerCase();
                final title = (d['title'] ?? '').toString().toLowerCase();
                final body =
                    (d['body'] ?? d['message'] ?? '').toString().toLowerCase();
                return cName.contains(q) ||
                    cPhone.contains(q) ||
                    title.contains(q) ||
                    body.contains(q);
              }
              return true;
            }).toList();

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    children: [
                      CupertinoSearchTextField(
                        placeholder: 'Alıcı adı, telefon veya başlık ara...',
                        onChanged: (v) => setState(() => _search = v.trim()),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _filterChip('all', 'Tümü (${rawDocs.length})',
                              widget.adminColor),
                          const SizedBox(width: 8),
                          _filterChip('read', 'Okunan ($readTotal)',
                              const Color(0xFF10B981)),
                          const SizedBox(width: 8),
                          _filterChip('unread', 'Okunmayan ($unreadTotal)',
                              const Color(0xFFEF4444)),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text(
                            'Kayıt bulunamadı.',
                            style: TextStyle(color: Colors.black45),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final d =
                                filtered[index].data() as Map<String, dynamic>;
                            final isRead = d['isRead'] == true;
                            final toUid =
                                (d['to'] ?? d['uid'] ?? '').toString();
                            final c = customerMap[toUid] ?? {};
                            final recipientName = (c['fullName'] ??
                                    c['fullname'] ??
                                    c['name'] ??
                                    c['email'] ??
                                    (toUid.isNotEmpty
                                        ? toUid
                                        : 'Bilinmeyen Alıcı'))
                                .toString();
                            final recipientPhone =
                                (c['phone'] ?? c['phoneNumber'] ?? '')
                                    .toString();
                            final title =
                                (d['title'] ?? 'Bildirim').toString();
                            final body =
                                (d['body'] ?? d['message'] ?? '').toString();
                            final createdTs =
                                (d['createdAt'] ?? d['time']) as Timestamp?;
                            final readTs = d['readAt'] as Timestamp?;

                            return Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isRead
                                      ? const Color(0xFFBBF7D0)
                                      : const Color(0xFFFECACA),
                                  width: 1.3,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isRead
                                              ? const Color(0xFFDCFCE7)
                                              : const Color(0xFFFEE2E2),
                                          borderRadius:
                                              BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          isRead ? '✓ OKUNDU' : '⏳ OKUNMADI',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            color: isRead
                                                ? const Color(0xFF15803D)
                                                : const Color(0xFFB91C1C),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          recipientPhone.isNotEmpty
                                              ? '$recipientName ($recipientPhone)'
                                              : recipientName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                      if (createdTs != null)
                                        Text(
                                          DateFormat('dd MMM HH:mm', 'tr_TR')
                                              .format(createdTs.toDate()),
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: Colors.black45,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (body.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      body,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.black54,
                                      ),
                                    ),
                                  ],
                                  if (isRead && readTs != null) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      'Okunma Zamanı: ${DateFormat('dd MMM yyyy HH:mm', 'tr_TR').format(readTs.toDate())}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF059669),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _filterChip(String key, String label, Color color) {
    final selected = _filter == key;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _filter = key),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? color : Colors.white,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? color : Colors.black12,
            ),
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: selected ? Colors.white : Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
