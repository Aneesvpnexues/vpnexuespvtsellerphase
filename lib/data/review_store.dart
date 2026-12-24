import 'package:flutter/foundation.dart';

import 'order_date_format.dart';
import 'session_store.dart';
import 'seller_profile_store.dart';
import 'supabase_product_api.dart';

/// One review submitted from the Write a Review screen, or one placeholder
/// review supplied for a seller account.
class ReviewEntry {
  const ReviewEntry({
    required this.initials,
    required this.name,
    required this.rating,
    required this.date,
    required this.comment,
  });

  final String initials;
  final String name;
  final int rating;
  final String date;
  final String comment;
}

/// Placeholder reviews are grouped into separate sets so two seller accounts
/// never show the same customers/comments by default.
///
/// The built-in Login account keeps the original set (index 0) so its screen
/// is unchanged; every other account gets its own set. [reservedIndexes]
/// pins a few well-known local identities, and any other seller gets a set
/// chosen from a hash of its id (with a free-slot fallback when two ids hash
/// to the same set).
class DummyReviewCatalog {
  const DummyReviewCatalog._();

  static const Map<String, int> reservedIndexes = <String, int>{
    '9876543210': 0,
    '919876543210': 0,
    'rameshkumar': 1,
  };

  static const List<List<ReviewEntry>> sets = <List<ReviewEntry>>[
    // 0 — original set, shown by the built-in Login account.
    <ReviewEntry>[
      ReviewEntry(
        initials: 'AN',
        name: 'Anees',
        rating: 5,
        date: '14 Mar 2024',
        comment: 'Fresh tomatoes every time and quick delivery. Excellent quality!',
      ),
      ReviewEntry(
        initials: 'JH',
        name: 'Jhon',
        rating: 5,
        date: '10 Mar 2024',
        comment: 'Best seller in the market. Always delivers on time.',
      ),
      ReviewEntry(
        initials: 'AJ',
        name: 'Anjith',
        rating: 4,
        date: '2 Mar 2024',
        comment: 'Good produce overall. Packing could be better.',
      ),
      ReviewEntry(
        initials: 'SE',
        name: 'Senthil',
        rating: 5,
        date: '25 Feb 2024',
        comment: 'Consistent quality on every single order.',
      ),
    ],

    // 1
    <ReviewEntry>[
      ReviewEntry(
        initials: 'KP',
        name: 'Kavya Prakash',
        rating: 4,
        date: '21 Mar 2024',
        comment: 'Onions and potatoes arrived fresh. Weights were accurate.',
      ),
      ReviewEntry(
        initials: 'RM',
        name: 'Ravi Menon',
        rating: 5,
        date: '18 Mar 2024',
        comment: 'Regular buyer here — the greens stay fresh for two days.',
      ),
      ReviewEntry(
        initials: 'SS',
        name: 'Sumathi S',
        rating: 3,
        date: '8 Mar 2024',
        comment: 'Good stock, but the delivery was a day late.',
      ),
      ReviewEntry(
        initials: 'DT',
        name: 'Deepa T',
        rating: 5,
        date: '1 Mar 2024',
        comment: 'Neat packaging and polite handling at pickup.',
      ),
    ],

    // 2
    <ReviewEntry>[
      ReviewEntry(
        initials: 'GK',
        name: 'Gokul Krishnan',
        rating: 5,
        date: '19 Mar 2024',
        comment: 'Brinjal and tomato quality was excellent for our canteen.',
      ),
      ReviewEntry(
        initials: 'ML',
        name: 'Meera Lakshmi',
        rating: 4,
        date: '12 Mar 2024',
        comment: 'Fair prices and clean produce. Will order again.',
      ),
      ReviewEntry(
        initials: 'PN',
        name: 'Prakash N',
        rating: 5,
        date: '5 Mar 2024',
        comment: 'The cartons were well labelled, made counting easy.',
      ),
      ReviewEntry(
        initials: 'VS',
        name: 'Vijayalakshmi',
        rating: 4,
        date: '27 Feb 2024',
        comment: 'Fresh stock every week, no complaints from our kitchen.',
      ),
    ],

    // 3
    <ReviewEntry>[
      ReviewEntry(
        initials: 'AR',
        name: 'Arun Raj',
        rating: 5,
        date: '22 Mar 2024',
        comment: 'Sweet corn was tender and the order was ready on time.',
      ),
      ReviewEntry(
        initials: 'NT',
        name: 'Nithya T',
        rating: 4,
        date: '16 Mar 2024',
        comment: 'Good grading on the carrots; a couple were small.',
      ),
      ReviewEntry(
        initials: 'SK',
        name: 'Suresh Kumar',
        rating: 5,
        date: '9 Mar 2024',
        comment: 'Reliable supplier for our hostel mess.',
      ),
      ReviewEntry(
        initials: 'BM',
        name: 'Bharathy M',
        rating: 3,
        date: '3 Mar 2024',
        comment: 'Quality is fine, would like faster confirmation on orders.',
      ),
    ],

    // 4
    <ReviewEntry>[
      ReviewEntry(
        initials: 'CS',
        name: 'Chandrasekar S',
        rating: 5,
        date: '20 Mar 2024',
        comment: 'Potatoes and onions lasted well beyond a week.',
      ),
      ReviewEntry(
        initials: 'LP',
        name: 'Lakshmi P',
        rating: 4,
        date: '13 Mar 2024',
        comment: 'Fresh harvest, though the bags could be sturdier.',
      ),
      ReviewEntry(
        initials: 'MK',
        name: 'Manoj K',
        rating: 5,
        date: '6 Mar 2024',
        comment: 'Best rate in the area for bulk vegetables.',
      ),
      ReviewEntry(
        initials: 'RS',
        name: 'Rekha S',
        rating: 4,
        date: '28 Feb 2024',
        comment: 'Sorted and packed neatly. Driver was helpful.',
      ),
    ],

    // 5
    <ReviewEntry>[
      ReviewEntry(
        initials: 'AA',
        name: 'Anand A',
        rating: 4,
        date: '17 Mar 2024',
        comment: 'Cabbage and cauliflower were firm and clean.',
      ),
      ReviewEntry(
        initials: 'JJ',
        name: 'Jaya J',
        rating: 5,
        date: '11 Mar 2024',
        comment: 'Our shop customers keep asking for this produce.',
      ),
      ReviewEntry(
        initials: 'NN',
        name: 'Naveen N',
        rating: 5,
        date: '4 Mar 2024',
        comment: 'Dispatch was quick and the invoice matched the order.',
      ),
      ReviewEntry(
        initials: 'PP',
        name: 'Poongodi P',
        rating: 3,
        date: '26 Feb 2024',
        comment: 'Good quality overall, one item was short by a kilo.',
      ),
    ],

    // 6
    <ReviewEntry>[
      ReviewEntry(
        initials: 'BB',
        name: 'Balaji B',
        rating: 5,
        date: '23 Mar 2024',
        comment: 'Green chillies were fresh and nicely packed.',
      ),
      ReviewEntry(
        initials: 'GG',
        name: 'Gayathri G',
        rating: 4,
        date: '15 Mar 2024',
        comment: 'Consistent supply for our restaurant, minor size variation.',
      ),
      ReviewEntry(
        initials: 'HH',
        name: 'Hariharan H',
        rating: 5,
        date: '7 Mar 2024',
        comment: 'Very responsive seller, resolved a replacement quickly.',
      ),
      ReviewEntry(
        initials: 'II',
        name: 'Indira I',
        rating: 5,
        date: '29 Feb 2024',
        comment: 'Excellent produce and timely pickup every visit.',
      ),
    ],

    // 7
    <ReviewEntry>[
      ReviewEntry(
        initials: 'DD',
        name: 'Dhivya D',
        rating: 4,
        date: '24 Mar 2024',
        comment: 'Beans and peas were crisp, packing can improve a little.',
      ),
      ReviewEntry(
        initials: 'EE',
        name: 'Elango E',
        rating: 5,
        date: '14 Mar 2024',
        comment: 'Great value for the quantity we ordered.',
      ),
      ReviewEntry(
        initials: 'FF',
        name: 'Fathima F',
        rating: 5,
        date: '2 Mar 2024',
        comment: 'Clean sorting and no damaged items at all.',
      ),
      ReviewEntry(
        initials: 'RR',
        name: 'Ranjith R',
        rating: 4,
        date: '24 Feb 2024',
        comment: 'Good experience, will place another order soon.',
      ),
    ],
  ];

  /// Stable starting set for [sellerId].
  static int preferredIndex(String sellerId) {
    final int? reserved = reservedIndexes[sellerId];
    if (reserved != null) return reserved % sets.length;

    // FNV-1a: same id always maps to the same set, without String.hashCode
    // varying between runs.
    int hash = 2166136261;
    for (int i = 0; i < sellerId.length; i++) {
      hash ^= sellerId.codeUnitAt(i);
      hash = (hash * 16777619) & 0xFFFFFFFF;
    }
    return hash % sets.length;
  }
}

/// Reviews for the signed-in seller only.
///
/// Both submitted reviews and placeholder reviews are keyed by a stable seller
/// id, so signing into another account can never show the first account's
/// rows. Newest submitted reviews come first, followed by that account's
/// placeholder reviews.
class ReviewStore extends ChangeNotifier {
  ReviewStore();

  static final ReviewStore instance = ReviewStore();

  final Map<String, List<ReviewEntry>> _submitted =
      <String, List<ReviewEntry>>{};
  final Map<String, int> _dummyIndexes = <String, int>{};

  /// Reviews fetched from Supabase `seller_reviews`, keyed by the same
  /// normalized seller id the rest of this store uses.
  final Map<String, List<ReviewEntry>> _remote =
      <String, List<ReviewEntry>>{};

  bool _loading = false;

  /// Whether a live fetch is in flight (the rating surfaces keep showing the
  /// last known numbers until it completes).
  bool get loading => _loading;

  /// Pulls the active seller's buyer reviews from Supabase once per session.
  ///
  /// Never throws: a missing migration, offline device or empty table keeps
  /// the in-memory/placeholder behaviour instead of breaking Profile.
  Future<void> refresh() async {
    if (_loading) return;
    final String activeKey = sellerId;
    _loading = true;
    notifyListeners();
    try {
      for (final String candidate in _serverIds) {
        final List<Map<String, dynamic>> rows =
            await SupabaseProductApi().fetchReviews(candidate);
        if (rows.isEmpty) continue;
        _remote[activeKey] = <ReviewEntry>[
          for (final Map<String, dynamic> row in rows)
            if (_fromRow(row) case final ReviewEntry entry) entry,
        ];
        break;
      }
    } catch (_) {
      // Keep whatever is already on screen; placeholders fill the gap.
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Candidate ids a buyer flow could have written into
  /// `seller_reviews.seller_user_id`, most specific first.
  List<String> get _serverIds {
    final SessionStore session = SessionStore.instance;
    final SellerProfileStore profile = SellerProfileStore.instance;
    return <String>{
      session.uid.trim(),
      session.testOrderSellerId.trim(),
      profile.userId.trim(),
      session.phone.trim(),
      profile.mobile.trim(),
    }.where((String id) => id.isNotEmpty).toList(growable: false);
  }

  static ReviewEntry? _fromRow(Map<String, dynamic> row) {
    final int rating = (row['rating'] as num?)?.toInt() ?? 0;
    if (rating < 1 || rating > 5) return null;
    final String name = (row['reviewer_name'] ?? '').toString().trim();
    final String displayName = name.isEmpty ? 'Buyer' : name;
    final String comment = (row['comment'] ?? '').toString().trim();
    if (comment.isEmpty) return null;
    final DateTime? createdAt = DateTime.tryParse(
      (row['created_at'] ?? '').toString(),
    );
    final List<String> words = displayName
        .split(RegExp(r'\s+'))
        .where((String word) => word.isNotEmpty)
        .toList(growable: false);
    final String initials = words.isEmpty
        ? 'B'
        : words.take(2).map((String word) => word[0].toUpperCase()).join();
    return ReviewEntry(
      initials: initials,
      name: displayName,
      rating: rating,
      date: createdAt == null ? '' : OrderDateFormat.formatDate(createdAt),
      comment: comment,
    );
  }

  /// Test hook: pin the seller id instead of reading the active session.
  /// Set to null to go back to resolving the signed-in seller.
  @visibleForTesting
  void setSellerId(String? sellerId) {
    _sellerIdOverride = sellerId == null ? null : _normalize(sellerId);
    notifyListeners();
  }

  String? _sellerIdOverride;

  /// Stable key for the account whose reviews are currently displayed.
  ///
  /// Phone is preferred because it identifies the seller across a sign-up
  /// session (registration id) and a later OTP login (Firebase uid). The ids
  /// are fallbacks for accounts whose phone has not been recorded yet.
  String get sellerId {
    if (_sellerIdOverride != null) return _sellerIdOverride!;

    final SessionStore session = SessionStore.instance;
    final SellerProfileStore profile = SellerProfileStore.instance;
    for (final String candidate in <String>[
      session.phone,
      session.uid,
      profile.userId,
      profile.mobile,
      session.userName,
      profile.name,
    ]) {
      final String normalized = _normalize(candidate);
      if (normalized.isNotEmpty) return normalized;
    }
    return 'guest';
  }

  /// Reviews written from the Write a Review screen for [sellerId].
  List<ReviewEntry> submittedFor(String sellerId) =>
      List<ReviewEntry>.unmodifiable(
        _submitted[_normalize(sellerId)] ?? const <ReviewEntry>[],
      );

  /// Placeholder reviews belonging to [sellerId] alone.
  List<ReviewEntry> dummyFor(String sellerId) {
    final String key = _normalize(sellerId);
    final int index = _dummyIndexes.putIfAbsent(key, () => _freeIndex(key));
    return DummyReviewCatalog.sets[index];
  }

  /// Reviews fetched from Supabase for [sellerId], newest first.
  List<ReviewEntry> remoteFor(String sellerId) =>
      List<ReviewEntry>.unmodifiable(
        _remote[_normalize(sellerId)] ?? const <ReviewEntry>[],
      );

  /// Real reviews for the active seller: server rows first, then anything
  /// written on this device.
  List<ReviewEntry> get reviews =>
      <ReviewEntry>[...remoteFor(sellerId), ...submittedFor(sellerId)];

  /// Placeholder reviews for the active seller.
  List<ReviewEntry> get dummyReviews => dummyFor(sellerId);

  /// Everything the active seller's Review & Ratings page shows.
  ///
  /// Real buyer reviews from Supabase win outright; the in-memory submissions
  /// are appended. Until the backend has any row for this seller, the
  /// placeholder set keeps the screen populated (original behaviour).
  List<ReviewEntry> get allReviews {
    final List<ReviewEntry> remote = remoteFor(sellerId);
    final List<ReviewEntry> submitted = submittedFor(sellerId);
    if (remote.isNotEmpty) {
      return <ReviewEntry>[...remote, ...submitted];
    }
    return <ReviewEntry>[...dummyFor(sellerId), ...submitted];
  }

  int get reviewCount => allReviews.length;

  double get averageRating {
    final List<ReviewEntry> all = allReviews;
    if (all.isEmpty) return 0;
    return all.fold<int>(0, (int sum, ReviewEntry r) => sum + r.rating) /
        all.length;
  }

  /// Counts for 5, 4, 3, 2 and 1 stars respectively.
  List<int> get starCounts {
    final List<int> counts = List<int>.filled(5, 0);
    for (final ReviewEntry review in allReviews) {
      if (review.rating >= 1 && review.rating <= 5) {
        counts[5 - review.rating]++;
      }
    }
    return counts;
  }

  /// Adds [review] to the active seller's list.
  void add(ReviewEntry review) => addFor(sellerId, review);

  void addFor(String sellerId, ReviewEntry review) {
    final String key = _normalize(sellerId);
    final List<ReviewEntry> list =
        _submitted.putIfAbsent(key, () => <ReviewEntry>[]);
    list.insert(0, review);
    notifyListeners();
  }

  /// Clears the active seller's submitted reviews (used by tests).
  void clear() => clearFor(sellerId);

  void clearFor(String sellerId) {
    final String key = _normalize(sellerId);
    if (_submitted.remove(key) == null) return;
    notifyListeners();
  }

  /// Clears every account. Used by tests to start from a clean slate.
  @visibleForTesting
  void clearAll() {
    _submitted.clear();
    _remote.clear();
    _dummyIndexes.clear();
    notifyListeners();
  }

  /// Picks a set no other seller on this device is already using, so two
  /// accounts never land on the same dummy reviews even if their ids hash to
  /// the same slot.
  int _freeIndex(String key) {
    final int preferred = DummyReviewCatalog.preferredIndex(key);
    final Set<int> used = _dummyIndexes.values.toSet();
    if (!used.contains(preferred)) return preferred;
    for (int offset = 1; offset <= DummyReviewCatalog.sets.length; offset++) {
      final int candidate =
          (preferred + offset) % DummyReviewCatalog.sets.length;
      if (!used.contains(candidate)) return candidate;
    }
    return preferred;
  }

  static String _normalize(String value) => value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
}
