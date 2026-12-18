// ignore_for_file: deprecated_member_use

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Tek Seferlik Market Sipariş Değerlendirme & Yorum Ekranı
///
/// - Her sipariş (`orderId`) için yalnızca 1 kez yorum yapılabilir (`market_reviews/{orderId}`).
/// - İsim gizleme seçenekleri: Tam İsim, Baş Harf (A*** Y***), Anonim (Gizli Müşteri).
/// - Kayıt sonrası marketin ortalama puanı (`rating`) ve yorum sayısı (`reviewCount`) otomatik güncellenir.
class MarketReviewSheet extends StatefulWidget {
  final String orderId;
  final String marketId;
  final String marketName;
  final String orderNumber;

  const MarketReviewSheet({
    super.key,
    required this.orderId,
    required this.marketId,
    required this.marketName,
    required this.orderNumber,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String orderId,
    required String marketId,
    required String marketName,
    required String orderNumber,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MarketReviewSheet(
        orderId: orderId,
        marketId: marketId,
        marketName: marketName,
        orderNumber: orderNumber,
      ),
    );
  }

  @override
  State<MarketReviewSheet> createState() => _MarketReviewSheetState();
}

class _MarketReviewSheetState extends State<MarketReviewSheet> {
  static const Color _brandPurple = Color(0xFF5D3EBC);

  int _rating = 5;
  String _privacyMode = 'initials'; // full | initials | anonymous
  final TextEditingController _commentCtrl = TextEditingController();
  final Set<String> _selectedTags = {};
  String _rawUserName = 'Müşteri';
  bool _alreadyReviewed = false;
  bool _checking = true;
  bool _submitting = false;

  static const _quickTags = [
    '⚡ Hızlı Teslimat',
    '🥬 Taze Ürünler',
    '📦 Özenli Paketleme',
    '🛵 Kibar Kurye',
    '💰 Uygun Fiyat',
  ];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      _rawUserName = user.displayName?.trim() ?? '';
      try {
        final cDoc = await FirebaseFirestore.instance
            .collection('customers')
            .doc(user.uid)
            .get();
        final d = cDoc.data();
        if (d != null && _rawUserName.isEmpty) {
          _rawUserName =
              (d['fullname'] ?? d['fullName'] ?? d['name'] ?? '').toString().trim();
        }
      } catch (_) {}
      if (_rawUserName.isEmpty) _rawUserName = 'Pazarcık Kullanıcısı';
    }

    // Tek seferlik yorum kontrolü
    try {
      final existing = await FirebaseFirestore.instance
          .collection('market_reviews')
          .doc(widget.orderId)
          .get();
      if (existing.exists) {
        _alreadyReviewed = true;
      }
    } catch (_) {}

    if (mounted) setState(() => _checking = false);
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  static String maskName(String fullName, String mode) {
    final clean = fullName.trim();
    if (mode == 'anonymous' || clean.isEmpty) return 'Gizli Müşteri';
    if (mode == 'full') return clean;
    // Baş harfleri göster: "Ahmet Yılmaz" -> "A*** Y***"
    final parts = clean.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.map((p) {
      if (p.length <= 1) return '$p*';
      return '${p[0].toUpperCase()}***';
    }).join(' ');
  }

  String get _ratingLabel => switch (_rating) {
        1 => 'Çok Kötü 😞',
        2 => 'Geliştirilebilir 😕',
        3 => 'Orta 🙂',
        4 => 'Çok İyi 😊',
        _ => 'Mükemmel! 🤩',
      };

  Future<void> _submit() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Yorum yapmak için giriş yapmalısınız.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final reviewRef = FirebaseFirestore.instance
          .collection('market_reviews')
          .doc(widget.orderId);

      // Sunucuda kesin tek sefer kontrolü
      final check = await reviewRef.get();
      if (check.exists) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Bu sipariş için zaten yorum yaptınız.'),
              backgroundColor: Colors.orange,
            ),
          );
          Navigator.pop(context, false);
        }
        return;
      }

      final displayName = maskName(_rawUserName, _privacyMode);

      await reviewRef.set({
        'orderId': widget.orderId,
        'orderNumber': widget.orderNumber,
        'marketId': widget.marketId,
        'marketName': widget.marketName,
        'reviewerId': user.uid,
        'displayName': displayName,
        'privacyMode': _privacyMode,
        'rating': _rating,
        'comment': _commentCtrl.text.trim(),
        'tags': _selectedTags.toList(),
        'sellerReply': '',
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Siparişi yorumlandı olarak işaretle
      try {
        await FirebaseFirestore.instance
            .collection('orders')
            .doc(widget.orderId)
            .update({
          'isReviewed': true,
          'reviewRating': _rating,
          'reviewedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {}

      // Marketin ortalama puanını ve yorum sayısını canlı hesapla
      try {
        final allReviews = await FirebaseFirestore.instance
            .collection('market_reviews')
            .where('marketId', isEqualTo: widget.marketId)
            .get();
        if (allReviews.docs.isNotEmpty) {
          final count = allReviews.docs.length;
          final sum = allReviews.docs.fold<double>(
              0, (s, d) => s + ((d.data()['rating'] ?? 5) as num).toDouble());
          final avg = double.parse((sum / count).toStringAsFixed(1));
          await FirebaseFirestore.instance
              .collection('markets')
              .doc(widget.marketId)
              .set({
            'rating': avg,
            'reviewCount': count,
          }, SetOptions(merge: true));
        }
      } catch (_) {}

      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Değerlendirmeniz için teşekkürler! ⭐'),
          backgroundColor: Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Yorum gönderilemedi: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: _checking
            ? const SizedBox(
                height: 180,
                child: Center(child: CupertinoActivityIndicator()),
              )
            : _alreadyReviewed
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(CupertinoIcons.checkmark_seal_fill,
                          color: Color(0xFF10B981), size: 48),
                      const SizedBox(height: 12),
                      Text(
                        'Bu siparişi zaten değerlendirdiniz',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w900, fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Güvenilir puanlama için her siparişte yalnızca 1 kez yorum yapılabilir.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5, color: Colors.black54),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(context, false),
                        style: ElevatedButton.styleFrom(
                            backgroundColor: _brandPurple,
                            foregroundColor: Colors.white),
                        child: const Text('Tamam'),
                      ),
                    ],
                  )
                : SingleChildScrollView(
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
                        const SizedBox(height: 14),
                        Text(
                          '⭐ ${widget.marketName} Değerlendir',
                          style: GoogleFonts.inter(
                              fontWeight: FontWeight.w900, fontSize: 17),
                        ),
                        Text(
                          'Sipariş #${widget.orderNumber} • Tek seferlik doğrulanmış yorum',
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.black54),
                        ),
                        const SizedBox(height: 16),

                        // Yıldız Seçici
                        Center(
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: List.generate(5, (i) {
                                  final star = i + 1;
                                  final active = star <= _rating;
                                  return GestureDetector(
                                    onTap: () => setState(() => _rating = star),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4),
                                      child: Icon(
                                        active
                                            ? Icons.star_rounded
                                            : Icons.star_outline_rounded,
                                        size: 40,
                                        color: active
                                            ? Colors.amber
                                            : Colors.grey.shade300,
                                      ),
                                    ),
                                  );
                                }),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _ratingLabel,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: Colors.amber.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Hızlı Etiketler
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _quickTags.map((tag) {
                            final sel = _selectedTags.contains(tag);
                            return FilterChip(
                              selected: sel,
                              label: Text(tag,
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: sel
                                          ? Colors.white
                                          : Colors.black87)),
                              selectedColor: _brandPurple,
                              backgroundColor: const Color(0xFFF1F5F9),
                              checkmarkColor: Colors.white,
                              onSelected: (v) {
                                setState(() {
                                  if (v) {
                                    _selectedTags.add(tag);
                                  } else {
                                    _selectedTags.remove(tag);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),

                        // Yorum Alanı
                        TextField(
                          controller: _commentCtrl,
                          maxLines: 3,
                          decoration: InputDecoration(
                            hintText:
                                'Ürün tazeliği, teslimat hızı ve paketleme nasıldı? (Opsiyonel)',
                            hintStyle: const TextStyle(fontSize: 12.5),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14)),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide:
                                  BorderSide(color: Colors.grey.shade300),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // İsim Gizleme / Görünüm Seçeneği
                        Text(
                          'İSMİNİZ NASIL GÖRÜNSÜN?',
                          style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Colors.black54),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _privacyPill(
                                'initials',
                                'Baş Harf',
                                maskName(_rawUserName, 'initials'),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: _privacyPill(
                                'anonymous',
                                'Gizli',
                                'Gizli Müşteri',
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: _privacyPill(
                                'full',
                                'Tam İsim',
                                _rawUserName,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: _submitting ? null : _submit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _brandPurple,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                            icon: _submitting
                                ? const CupertinoActivityIndicator(
                                    color: Colors.white)
                                : const Icon(Icons.star_rounded),
                            label: Text(
                              _submitting
                                  ? 'Gönderiliyor...'
                                  : 'Yorumu Yayınla ($_rating ⭐)',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w900, fontSize: 14.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _privacyPill(String mode, String title, String preview) {
    final sel = _privacyMode == mode;
    return GestureDetector(
      onTap: () => setState(() => _privacyMode = mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: sel ? _brandPurple.withOpacity(0.1) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: sel ? _brandPurple : Colors.grey.shade300,
            width: sel ? 1.6 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w900,
                color: sel ? _brandPurple : Colors.black87,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              preview,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bir Marketin Tüm Müşteri Yorumlarını Gösteren (ve Esnafın Yanıtlayabildiği) Alt Sayfa
class MarketReviewsListSheet extends StatelessWidget {
  final String marketId;
  final String marketName;
  final String marketOwnerId;

  const MarketReviewsListSheet({
    super.key,
    required this.marketId,
    required this.marketName,
    required this.marketOwnerId,
  });

  static void show(
    BuildContext context, {
    required String marketId,
    required String marketName,
    required String marketOwnerId,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MarketReviewsListSheet(
        marketId: marketId,
        marketName: marketName,
        marketOwnerId: marketOwnerId,
      ),
    );
  }

  Future<void> _replyToReview(BuildContext context, DocumentReference ref) async {
    final ctrl = TextEditingController();
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Yoruma Yanıt Ver'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: ctrl,
            placeholder: 'Müşteriye yanıtınız...',
            maxLines: 3,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            child: const Text('Vazgeç'),
            onPressed: () => Navigator.pop(ctx, false),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            child: const Text('Gönder'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await ref.update({
        'sellerReply': ctrl.text.trim(),
        'sellerRepliedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final isOwner = currentUid.isNotEmpty && currentUid == marketOwnerId;

    return Container(
      height: MediaQuery.of(context).size.height * 0.76,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.star_rounded, color: Colors.amber, size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$marketName Yorumları',
                    style: GoogleFonts.inter(
                        fontWeight: FontWeight.w900, fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('market_reviews')
                  .where('marketId', isEqualTo: marketId)
                  .limit(100)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CupertinoActivityIndicator());
                }
                final docs = List<QueryDocumentSnapshot>.from(snap.data!.docs);
                docs.sort((a, b) {
                  final at = (a.data() as Map<String, dynamic>)['createdAt'];
                  final bt = (b.data() as Map<String, dynamic>)['createdAt'];
                  final ad = at is Timestamp
                      ? at.toDate()
                      : DateTime.fromMillisecondsSinceEpoch(0);
                  final bd = bt is Timestamp
                      ? bt.toDate()
                      : DateTime.fromMillisecondsSinceEpoch(0);
                  return bd.compareTo(ad);
                });

                if (docs.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Henüz değerlendirme yok.\nTeslim edilen siparişlerden 1 saat sonra müşteriler yorum yapabilir ⭐',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black45, height: 1.4),
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final doc = docs[i];
                    final d = doc.data() as Map<String, dynamic>;
                    final rating = ((d['rating'] ?? 5) as num).toInt();
                    final name = (d['displayName'] ?? 'Gizli Müşteri').toString();
                    final comment = (d['comment'] ?? '').toString();
                    final reply = (d['sellerReply'] ?? '').toString();
                    final tags = (d['tags'] is List)
                        ? (d['tags'] as List).map((e) => e.toString()).toList()
                        : const <String>[];

                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5)),
                              const Spacer(),
                              Row(
                                children: List.generate(
                                  5,
                                  (s) => Icon(
                                    s < rating
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    size: 16,
                                    color: Colors.amber,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (tags.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 5,
                              runSpacing: 4,
                              children: tags
                                  .map((t) => Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFEDE9FE),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(t,
                                            style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF5D3EBC))),
                                      ))
                                  .toList(),
                            ),
                          ],
                          if (comment.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(comment,
                                style: const TextStyle(
                                    fontSize: 13,
                                    color: Colors.black87,
                                    height: 1.4)),
                          ],
                          if (reply.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.grey.shade200),
                              ),
                              child: Text(
                                '🏪 Market Yanıtı: $reply',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF334155)),
                              ),
                            ),
                          ] else if (isOwner) ...[
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () =>
                                    _replyToReview(context, doc.reference),
                                child: const Text('Yanıtla',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ],
                        ],
                      ),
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
