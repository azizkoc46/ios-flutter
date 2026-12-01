// ignore_for_file: deprecated_member_use

import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Birleşik Şikayet, Talep ve Rapor Yönetim Merkezi
///
/// Tüm koleksiyonları tek ekranda, Firestore composite index gerektirmeden
/// canlı olarak birleştirir ve yönetir:
///   1. `complaints` (Profil -> İstek & Şikayet sayfasının yazdığı koleksiyon)
///   2. `requests_complaints` (Eski/alternatif istek & şikayet koleksiyonu)
///   3. `sikayetler` (Dernek / Yorum şikayetleri)
///   4. `group_reports` (Meydan gönderi şikayetleri)
class SikayetYonetimPage extends StatefulWidget {
  final bool embedded;

  const SikayetYonetimPage({Key? key, this.embedded = false}) : super(key: key);

  @override
  State<SikayetYonetimPage> createState() => _SikayetYonetimPageState();
}

class _SikayetYonetimPageState extends State<SikayetYonetimPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  static const _functionsBase =
      'https://us-central1-pazarcik-portal-7faf2.cloudfunctions.net';

  String _filter = 'pending';
  String _search = '';

  final Map<String, Map<String, dynamic>> _userCache = {};
  final Set<String> _fetchingUsers = {};

  final Map<String, String> _filters = const {
    'pending': 'Bekleyenler',
    'all': 'Tümü',
    'deletion': 'Hesap Silme',
    'resolved': 'Çözülenler',
    'reports': 'İçerik Şikayetleri',
  };

  void _ensureUserLoaded(String uid) {
    if (uid.isEmpty ||
        uid == 'anonymous' ||
        _userCache.containsKey(uid) ||
        _fetchingUsers.contains(uid)) {
      return;
    }
    _fetchingUsers.add(uid);
    FirebaseFirestore.instance
        .collection('customers')
        .doc(uid)
        .get()
        .then((doc) {
      if (!mounted) return;
      setState(() {
        _userCache[uid] = doc.data() ?? <String, dynamic>{};
      });
    }).catchError((_) {
      _fetchingUsers.remove(uid);
    });
  }

  DateTime _extractDate(Map<String, dynamic> d) {
    final raw = d['createdAt'] ??
        d['date'] ??
        d['submittedAt'] ??
        d['timestamp'] ??
        d['repliedAt'];
    if (raw is Timestamp) return raw.toDate();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) {
      return DateTime.tryParse(raw) ?? DateTime.fromMillisecondsSinceEpoch(0);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  bool _isAnsweredOrResolved(_UnifiedComplaintItem item) {
    final st = item.status.toLowerCase().trim();
    final hasReply = item.adminReply.trim().isNotEmpty;
    return hasReply ||
        st == 'resolved' ||
        st == 'answered' ||
        st == 'closed' ||
        st == 'completed' ||
        st == 'çözüldü';
  }

  bool _isDeletionRequest(_UnifiedComplaintItem item) {
    final text =
        '${item.category} ${item.subject} ${item.message}'.toLowerCase();
    return text.contains('hesap sil') ||
        text.contains('hesabımı sil') ||
        text.contains('hesabimi sil') ||
        text.contains('üyelik sil') ||
        text.contains('uyelik sil') ||
        text.contains('üyeliğimi sil') ||
        text.contains('uyeligimi sil') ||
        text.contains('hesabı kapat') ||
        text.contains('hesabi kapat') ||
        text.contains('account delet') ||
        text.contains('delete account');
  }

  Future<void> _updateStatus(
    _UnifiedComplaintItem item,
    String newStatus,
  ) async {
    try {
      await FirebaseFirestore.instance
          .collection(item.collection)
          .doc(item.docId)
          .set({
        'status': newStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      _markNotificationSeen(item.docId);
      _snack('Durum güncellendi ✅', Colors.green);
    } catch (e) {
      _snack('Durum güncellenemedi: $e', Colors.red);
    }
  }

  Future<void> _deleteRecord(_UnifiedComplaintItem item) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Kaydı Sil'),
        content: const Text(
            'Bu şikayet/talep kaydı kalıcı olarak silinsin mi?'),
        actions: [
          CupertinoDialogAction(
            child: const Text('Vazgeç'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('Sil'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await FirebaseFirestore.instance
          .collection(item.collection)
          .doc(item.docId)
          .delete();
      _markNotificationSeen(item.docId);
      _snack('Kayıt silindi.', Colors.orange);
    } catch (e) {
      _snack('Silme hatası: $e', Colors.red);
    }
  }

  Future<void> _deleteUserAccountFromComplaint(
    _UnifiedComplaintItem item,
    String displayName,
  ) async {
    final uid = item.uid;
    if (uid.isEmpty || uid == 'anonymous') {
      _snack('Bu kayıtta geçerli kullanıcı ID bulunmuyor.', Colors.orange);
      return;
    }

    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Kullanıcı Hesabını Kalıcı Sil'),
        content: Text(
          '"$displayName" ($uid) kullanıcısının Firebase Auth hesabı ve tüm verileri kalıcı olarak silinecek.\n\nBu işlem geri alınamaz! Devam edilsin mi?',
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Vazgeç'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            child: const Text('Hesabı Sil'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) throw Exception('Yönetici oturumu bulunamadı.');

      final resp = await http
          .post(
            Uri.parse('$_functionsBase/adminDeleteUser'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'data': {'uid': uid}
            }),
          )
          .timeout(const Duration(seconds: 60));

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode >= 400 || body['error'] != null) {
        final msg = body['error']?['message'] ?? 'HTTP ${resp.statusCode}';
        throw Exception(msg);
      }

      // Talep kaydı hâlâ duruyorsa çözüldü olarak işaretle
      try {
        await FirebaseFirestore.instance
            .collection(item.collection)
            .doc(item.docId)
            .set({
          'status': 'resolved',
          'adminReply': 'Hesap silme talebiniz yönetici tarafından işleme alınarak hesabınız silindi.',
          'repliedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {}

      _markNotificationSeen(item.docId);
      final docs = body['result']?['deletedDocuments'] ?? 0;
      _snack('Kullanıcı hesabı kalıcı olarak silindi ($docs kayıt temizlendi) ✅',
          Colors.green);
    } catch (e) {
      _snack('Hesap silinemedi: $e', Colors.red);
    }
  }

  Future<void> _markNotificationSeen(String docId) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('admin_notifications_log')
          .where('docId', isEqualTo: docId)
          .get();
      for (final d in snap.docs) {
        await d.reference.update({'seen': true});
      }
    } catch (_) {}
  }

  Future<void> _openMedia(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _snack(String msg, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: color,
      behavior: SnackBarBehavior.floating,
    ));
  }

  List<_UnifiedComplaintItem> _mergeSnapshots({
    required QuerySnapshot? complaintsSnap,
    required QuerySnapshot? legacySnap,
    required QuerySnapshot? sikayetlerSnap,
    required QuerySnapshot? groupReportsSnap,
  }) {
    final items = <_UnifiedComplaintItem>[];

    void addFrom(QuerySnapshot? snap, String col) {
      if (snap == null) return;
      for (final doc in snap.docs) {
        final data = doc.data() as Map<String, dynamic>;
        final uid = (data['uid'] ??
                data['userId'] ??
                data['reporterId'] ??
                data['reportedUserId'] ??
                '')
            .toString()
            .trim();
        final cached = _userCache[uid];
        if (uid.isNotEmpty && cached == null) {
          _ensureUserLoaded(uid);
        }

        final userName = _pickFirst([
          data['userName'],
          data['fullName'],
          data['fullname'],
          data['name'],
          cached?['fullname'],
          cached?['fullName'],
          cached?['name'],
          cached?['displayName'],
          data['reportedBy'],
        ], fallback: uid.isNotEmpty ? 'Kayıtlı Kullanıcı' : 'İsimsiz Kullanıcı');

        final userEmail = _pickFirst([
          data['email'],
          data['userEmail'],
          data['reportedBy'],
          cached?['email'],
        ]);

        final userPhone = _pickFirst([
          data['userPhone'],
          data['phone'],
          data['phoneNumber'],
          cached?['phone'],
          cached?['phoneNumber'],
        ]);

        final category = _pickFirst([
          data['category'],
          data['type'],
          if (col == 'group_reports') 'Meydan Şikayeti',
          if (col == 'sikayetler') 'İçerik Şikayeti',
        ], fallback: 'Talep / Şikayet');

        final subject = _pickFirst([
          data['subject'],
          data['title'],
          data['reason'],
          category,
        ], fallback: 'Konu Belirtilmemiş');

        final message = _pickFirst([
          data['message'],
          data['content'],
          data['description'],
          data['body'],
          data['reason'],
        ]);

        final status = (data['status'] ?? 'pending').toString();
        final adminReply = (data['adminReply'] ?? '').toString();
        final mediaUrl = _pickFirst([
          data['mediaUrl'],
          data['imageUrl'],
          data['photoUrl'],
        ]);

        items.add(_UnifiedComplaintItem(
          collection: col,
          docId: doc.id,
          uid: uid,
          userName: userName,
          userEmail: userEmail,
          userPhone: userPhone,
          category: category,
          subject: subject,
          message: message,
          status: status,
          adminReply: adminReply,
          mediaUrl: mediaUrl,
          createdAt: _extractDate(data),
          rawData: data,
        ));
      }
    }

    addFrom(complaintsSnap, 'complaints');
    addFrom(legacySnap, 'requests_complaints');
    addFrom(sikayetlerSnap, 'sikayetler');
    addFrom(groupReportsSnap, 'group_reports');

    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  String _pickFirst(List<dynamic> values, {String fallback = ''}) {
    for (final v in values) {
      if (v != null && v.toString().trim().isNotEmpty) {
        return v.toString().trim();
      }
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final bodyContent = StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('complaints')
          .limit(200)
          .snapshots(),
      builder: (context, complaintsSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('requests_complaints')
              .limit(200)
              .snapshots(),
          builder: (context, legacySnap) {
            return StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('sikayetler')
                  .limit(150)
                  .snapshots(),
              builder: (context, sikayetlerSnap) {
                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance
                      .collection('group_reports')
                      .limit(150)
                      .snapshots(),
                  builder: (context, groupReportsSnap) {
                    final waiting = complaintsSnap.connectionState ==
                            ConnectionState.waiting &&
                        legacySnap.connectionState == ConnectionState.waiting &&
                        !complaintsSnap.hasData &&
                        !legacySnap.hasData;

                    if (waiting) {
                      return const Center(
                          child: CupertinoActivityIndicator(radius: 14));
                    }

                    final allItems = _mergeSnapshots(
                      complaintsSnap: complaintsSnap.data,
                      legacySnap: legacySnap.data,
                      sikayetlerSnap: sikayetlerSnap.data,
                      groupReportsSnap: groupReportsSnap.data,
                    );

                    final pendingCount = allItems
                        .where((it) => !_isAnsweredOrResolved(it))
                        .length;
                    final resolvedCount = allItems
                        .where((it) => _isAnsweredOrResolved(it))
                        .length;
                    final deletionCount = allItems
                        .where((it) => _isDeletionRequest(it))
                        .length;
                    final reportCount = allItems
                        .where((it) =>
                            it.collection == 'sikayetler' ||
                            it.collection == 'group_reports')
                        .length;

                    var filtered = allItems.where((it) {
                      switch (_filter) {
                        case 'pending':
                          return !_isAnsweredOrResolved(it);
                        case 'resolved':
                          return _isAnsweredOrResolved(it);
                        case 'deletion':
                          return _isDeletionRequest(it);
                        case 'reports':
                          return it.collection == 'sikayetler' ||
                              it.collection == 'group_reports';
                        default:
                          return true;
                      }
                    }).toList();

                    if (_search.isNotEmpty) {
                      filtered = filtered.where((it) {
                        final hay =
                            '${it.userName} ${it.userEmail} ${it.userPhone} ${it.uid} ${it.category} ${it.subject} ${it.message}'
                                .toLowerCase();
                        return hay.contains(_search);
                      }).toList();
                    }

                    return Column(
                      children: [
                        // ── Özet Sayaçlar ──
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildStatMini(
                                  label: 'Bekleyen',
                                  count: pendingCount,
                                  color: Colors.redAccent,
                                  icon: CupertinoIcons.bell_fill,
                                  active: _filter == 'pending',
                                  onTap: () =>
                                      setState(() => _filter = 'pending'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildStatMini(
                                  label: 'Hesap Silme',
                                  count: deletionCount,
                                  color: Colors.deepOrange,
                                  icon: CupertinoIcons.person_badge_minus_fill,
                                  active: _filter == 'deletion',
                                  onTap: () =>
                                      setState(() => _filter = 'deletion'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildStatMini(
                                  label: 'Çözülen',
                                  count: resolvedCount,
                                  color: Colors.green,
                                  icon: CupertinoIcons.checkmark_circle_fill,
                                  active: _filter == 'resolved',
                                  onTap: () =>
                                      setState(() => _filter = 'resolved'),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // ── Arama ──
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: CupertinoSearchTextField(
                            placeholder:
                                'Konu, mesaj, isim, e-posta veya telefon ara...',
                            onChanged: (v) =>
                                setState(() => _search = v.toLowerCase().trim()),
                          ),
                        ),

                        // ── Filtre Chips ──
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 6),
                          child: SizedBox(
                            height: 36,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: _filters.entries.map((e) {
                                final selected = _filter == e.key;
                                final badgeCount = switch (e.key) {
                                  'pending' => pendingCount,
                                  'deletion' => deletionCount,
                                  'resolved' => resolvedCount,
                                  'reports' => reportCount,
                                  _ => allItems.length,
                                };
                                return GestureDetector(
                                  onTap: () =>
                                      setState(() => _filter = e.key),
                                  child: Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 13, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? const Color(0xFF6366F1)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                        color: selected
                                            ? const Color(0xFF6366F1)
                                            : Colors.black.withOpacity(0.08),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          e.value,
                                          style: TextStyle(
                                            color: selected
                                                ? Colors.white
                                                : Colors.black87,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 12,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: selected
                                                ? Colors.white.withOpacity(0.25)
                                                : Colors.grey.shade200,
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                          child: Text(
                                            '$badgeCount',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w900,
                                              color: selected
                                                  ? Colors.white
                                                  : Colors.black54,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),

                        // ── Liste ──
                        Expanded(
                          child: filtered.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        CupertinoIcons.tray,
                                        size: 54,
                                        color: Colors.grey.shade300,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        _search.isNotEmpty
                                            ? 'Aramaya uygun kayıt bulunamadı.'
                                            : (_filter == 'pending'
                                                ? 'Bekleyen şikayet veya talep yok 🎉'
                                                : 'Bu kategoride kayıt bulunmuyor.'),
                                        style: const TextStyle(
                                          color: Colors.black45,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.builder(
                                  padding:
                                      const EdgeInsets.fromLTRB(16, 6, 16, 90),
                                  itemCount: filtered.length,
                                  itemBuilder: (context, index) {
                                    final item = filtered[index];
                                    return _buildComplaintCard(item);
                                  },
                                ),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );

    if (widget.embedded) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        body: bodyContent,
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'Şikayet & Talepler',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0.5,
      ),
      body: bodyContent,
    );
  }

  Widget _buildStatMini({
    required String label,
    required int count,
    required Color color,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: active ? color.withOpacity(0.14) : color.withOpacity(0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? color : color.withOpacity(0.18),
            width: active ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                      color: color,
                    ),
                  ),
                  Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: color.withOpacity(0.85),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _getStatusDetails(_UnifiedComplaintItem item) {
    if (_isAnsweredOrResolved(item)) {
      return {'text': 'Cevaplandı / Çözüldü ✅', 'color': Colors.green};
    }
    switch (item.status.toLowerCase().trim()) {
      case 'read':
      case 'reviewed':
        return {'text': 'Okundu 👀', 'color': Colors.blue};
      case 'on_hold':
        return {'text': 'İncelemede ⏳', 'color': Colors.orange};
      default:
        return {'text': 'Yeni / Bekliyor 🔴', 'color': Colors.redAccent};
    }
  }

  String _sourceLabel(String col) {
    switch (col) {
      case 'complaints':
        return 'İstek & Şikayet';
      case 'requests_complaints':
        return 'Talep Formu';
      case 'sikayetler':
        return 'Yorum / Topluluk';
      case 'group_reports':
        return 'Meydan Raporu';
      default:
        return col;
    }
  }

  Widget _buildComplaintCard(_UnifiedComplaintItem item) {
    final isAnswered = _isAnsweredOrResolved(item);
    final isDeletion = _isDeletionRequest(item);
    final statusInfo = _getStatusDetails(item);
    final statusColor = statusInfo['color'] as Color;
    final dt = item.createdAt;
    final dateStr = dt.millisecondsSinceEpoch > 0
        ? '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}'
        : '';

    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDeletion
              ? Colors.deepOrange.withOpacity(0.5)
              : (!isAnswered
                  ? Colors.redAccent.withOpacity(0.28)
                  : Colors.grey.shade200),
          width: isDeletion || !isAnswered ? 1.4 : 1,
        ),
      ),
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        initiallyExpanded: !isAnswered,
        backgroundColor: Colors.white,
        collapsedBackgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: CircleAvatar(
          backgroundColor: isDeletion
              ? Colors.deepOrange.shade50
              : (item.category.toLowerCase().contains('talep') ||
                      item.category.toLowerCase().contains('istek')
                  ? Colors.blue.shade50
                  : Colors.red.shade50),
          child: Icon(
            isDeletion
                ? CupertinoIcons.person_badge_minus_fill
                : (item.category.toLowerCase().contains('talep') ||
                        item.category.toLowerCase().contains('istek')
                    ? Icons.lightbulb_outline
                    : Icons.warning_amber_rounded),
            color: isDeletion
                ? Colors.deepOrange.shade700
                : (item.category.toLowerCase().contains('talep') ||
                        item.category.toLowerCase().contains('istek')
                    ? Colors.blue.shade700
                    : Colors.red.shade700),
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                item.subject,
                style:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
            if (isDeletion)
              Container(
                margin: const EdgeInsets.only(left: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.deepOrange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.deepOrange.shade200),
                ),
                child: Text(
                  'HESAP SİLME',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: Colors.deepOrange.shade800,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 9, color: statusColor),
                  const SizedBox(width: 4),
                  Text(
                    statusInfo['text'] as String,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${item.category} • ${_sourceLabel(item.collection)}',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.black54,
                  ),
                ),
              ),
              if (dateStr.isNotEmpty)
                Text(
                  dateStr,
                  style: const TextStyle(fontSize: 10.5, color: Colors.black45),
                ),
            ],
          ),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Kullanıcı Bilgisi Kartı ──
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(CupertinoIcons.person_alt_circle,
                              size: 36, color: Colors.blueGrey),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.userName,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14),
                                ),
                                if (item.userEmail.isNotEmpty)
                                  Text(
                                    item.userEmail,
                                    style: TextStyle(
                                        color: Colors.grey.shade700,
                                        fontSize: 12),
                                  ),
                                if (item.userPhone.isNotEmpty)
                                  Text(
                                    item.userPhone,
                                    style: const TextStyle(
                                        color: Color(0xFF0F172A),
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5),
                                  ),
                              ],
                            ),
                          ),
                          if (item.userPhone.isNotEmpty)
                            IconButton(
                              tooltip: "WhatsApp'tan Yaz",
                              icon: const Icon(CupertinoIcons.chat_bubble_fill,
                                  color: Color(0xFF25D366), size: 20),
                              onPressed: () async {
                                final clean = item.userPhone
                                    .replaceAll(RegExp(r'\D'), '');
                                final full = clean.startsWith('90')
                                    ? clean
                                    : (clean.startsWith('0')
                                        ? '9$clean'
                                        : '90$clean');
                                final url = Uri.parse(
                                    'https://wa.me/$full?text=${Uri.encodeComponent('Merhaba ${item.userName}, Pazarcık Portal talebiniz hakkında yazıyoruz.')}');
                                if (await canLaunchUrl(url)) {
                                  await launchUrl(url,
                                      mode: LaunchMode.externalApplication);
                                }
                              },
                            ),
                        ],
                      ),
                      if (item.uid.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        GestureDetector(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: item.uid));
                            _snack('Kullanıcı ID kopyalandı 📋',
                                Colors.blueGrey);
                          },
                          child: Row(
                            children: [
                              Text(
                                'UID: ${item.uid}',
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.black45,
                                    fontFamily: 'monospace'),
                              ),
                              const SizedBox(width: 6),
                              const Icon(CupertinoIcons.doc_on_doc,
                                  size: 12, color: Colors.black45),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // ── Mesaj İçeriği ──
                Text(
                  'MESAJ İÇERİĞİ:',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.blueGrey.shade400,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: SelectableText(
                    item.message.isNotEmpty
                        ? item.message
                        : 'Mesaj içeriği belirtilmemiş.',
                    style: const TextStyle(
                      fontSize: 14,
                      color: Colors.black87,
                      height: 1.45,
                    ),
                  ),
                ),

                // ── Ekli Medya ──
                if (item.mediaUrl.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: () => _openMedia(item.mediaUrl),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.blue.shade100),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.perm_media_outlined,
                              color: Colors.blue.shade700, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            'Ekli Dosyayı Gör (Resim/Video)',
                            style: TextStyle(
                              color: Colors.blue.shade700,
                              fontWeight: FontWeight.bold,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                const Divider(height: 26),

                // ── Durum & Hızlı İşlemler ──
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!isAnswered) ...[
                      OutlinedButton.icon(
                        onPressed: () => _updateStatus(item, 'read'),
                        icon: const Icon(Icons.done_all, size: 16),
                        label: const Text('Okundu',
                            style: TextStyle(fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.blue),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _updateStatus(item, 'on_hold'),
                        icon: const Icon(Icons.pause_circle_outline, size: 16),
                        label: const Text('Beklemeye Al',
                            style: TextStyle(fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.orange),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _updateStatus(item, 'resolved'),
                        icon: const Icon(Icons.check_circle_outline, size: 16),
                        label: const Text('Çözüldü İşaretle',
                            style: TextStyle(fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.green),
                      ),
                    ],
                    if (item.uid.isNotEmpty && item.uid != 'anonymous')
                      OutlinedButton.icon(
                        onPressed: () => _deleteUserAccountFromComplaint(
                            item, item.userName),
                        icon: const Icon(CupertinoIcons.person_badge_minus,
                            size: 16),
                        label: const Text('Kullanıcı Hesabını Sil',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.deepOrange.shade800,
                          side: BorderSide(color: Colors.deepOrange.shade300),
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => _deleteRecord(item),
                      icon: const Icon(CupertinoIcons.trash, size: 15),
                      label: const Text('Kaydı Sil',
                          style: TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: BorderSide(color: Colors.red.shade200),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // ── Cevap Bölümü ──
                if (item.adminReply.trim().isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.green.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.admin_panel_settings,
                                color: Colors.green.shade700, size: 16),
                            const SizedBox(width: 5),
                            Text(
                              'YÖNETİCİ CEVABI:',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.green.shade700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          item.adminReply,
                          style: const TextStyle(
                              fontSize: 14, color: Colors.black87),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  _AdminCevapInput(
                    collection: item.collection,
                    docId: item.docId,
                    userId: item.uid,
                    onReplied: () => _markNotificationSeen(item.docId),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UnifiedComplaintItem {
  final String collection;
  final String docId;
  final String uid;
  final String userName;
  final String userEmail;
  final String userPhone;
  final String category;
  final String subject;
  final String message;
  final String status;
  final String adminReply;
  final String mediaUrl;
  final DateTime createdAt;
  final Map<String, dynamic> rawData;

  const _UnifiedComplaintItem({
    required this.collection,
    required this.docId,
    required this.uid,
    required this.userName,
    required this.userEmail,
    required this.userPhone,
    required this.category,
    required this.subject,
    required this.message,
    required this.status,
    required this.adminReply,
    required this.mediaUrl,
    required this.createdAt,
    required this.rawData,
  });
}

class _AdminCevapInput extends StatefulWidget {
  final String collection;
  final String docId;
  final String userId;
  final VoidCallback? onReplied;

  const _AdminCevapInput({
    required this.collection,
    required this.docId,
    required this.userId,
    this.onReplied,
  });

  @override
  State<_AdminCevapInput> createState() => _AdminCevapInputState();
}

class _AdminCevapInputState extends State<_AdminCevapInput> {
  final TextEditingController _cevapController = TextEditingController();
  bool _isSending = false;

  @override
  void dispose() {
    _cevapController.dispose();
    super.dispose();
  }

  Future<void> _cevapGonder() async {
    final text = _cevapController.text.trim();
    if (text.isEmpty) return;
    setState(() => _isSending = true);

    try {
      // 1. İlgili koleksiyondaki şikayete cevabı ekle ve durumu çözüldü yap
      await FirebaseFirestore.instance
          .collection(widget.collection)
          .doc(widget.docId)
          .set({
        'adminReply': text,
        'status': 'resolved',
        'repliedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // 2. Kullanıcıya uygulama içi + push bildirimi gönder
      if (widget.userId.isNotEmpty && widget.userId != 'anonymous') {
        try {
          await FirebaseFirestore.instance.collection('notifications').add({
            'to': widget.userId,
            'title': 'Şikayetiniz / Talebiniz Cevaplandı 📢',
            'message': text,
            'time': FieldValue.serverTimestamp(),
            'isRead': false,
            'type': 'complaint_reply',
          });
        } catch (_) {}

        try {
          await FirebaseFirestore.instance
              .collection('user_notification_requests')
              .add({
            'targetUid': widget.userId,
            'title': 'Şikayetiniz / Talebiniz Cevaplandı 📢',
            'body': text,
            'type': 'complaint_reply',
            'status': 'queued',
            'createdAt': FieldValue.serverTimestamp(),
          });
        } catch (_) {}
      }

      widget.onReplied?.call();

      if (mounted) {
        _cevapController.clear();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Cevap başarıyla iletildi! ✅'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Cevap gönderilemedi: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'VATANDAŞA CEVAP YAZ:',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Colors.blueGrey.shade400,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _cevapController,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: 'Talebi / şikayeti yanıtlayan mesajınızı yazın...',
            hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
            filled: true,
            fillColor: Colors.white,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFF6366F1)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: ElevatedButton.icon(
            onPressed: _isSending ? null : _cevapGonder,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6366F1),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            icon: _isSending
                ? const CupertinoActivityIndicator(color: Colors.white)
                : const Icon(Icons.send_rounded, size: 18),
            label: Text(
              _isSending ? 'Gönderiliyor...' : 'Cevapla ve Bildirim Gönder',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }
}
