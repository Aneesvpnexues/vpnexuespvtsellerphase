import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/review_store.dart';
import '../data/seller_profile_store.dart';
import '../data/session_store.dart';
import '../l10n/app_strings.dart';
import '../theme/app_colors.dart';
import '../widgets/hover_press.dart';
import '../widgets/page_header.dart';

class ReviewRatingsPage extends StatefulWidget {
  const ReviewRatingsPage({super.key});

  @override
  State<ReviewRatingsPage> createState() => _ReviewRatingsPageState();
}

enum _ReviewSort { newest, oldest, highest, lowest }

class _ReviewRatingsPageState extends State<ReviewRatingsPage> {
  _ReviewSort _sort = _ReviewSort.newest;
  bool _showAll = false;
  final Map<String, String> _replies = <String, String>{};
  String _repliesSellerId = '';

  @override
  void initState() {
    super.initState();
    _loadReplies();
    ReviewStore.instance.addListener(_handleStoreChanged);
    SessionStore.instance.addListener(_handleStoreChanged);
    SellerProfileStore.instance.addListener(_handleStoreChanged);
  }

  @override
  void dispose() {
    ReviewStore.instance.removeListener(_handleStoreChanged);
    SessionStore.instance.removeListener(_handleStoreChanged);
    SellerProfileStore.instance.removeListener(_handleStoreChanged);
    super.dispose();
  }

  void _handleStoreChanged() {
    final String sellerId = ReviewStore.instance.sellerId;
    if (sellerId != _repliesSellerId) {
      _loadReplies();
    }
  }

  String get _replyStorageKey =>
      'seller_review_replies_v1_${ReviewStore.instance.sellerId}';

  String _replyKey(_Review review) =>
      '${review.name}\u0001${review.date}\u0001${review.rating}\u0001${review.comment}';

  Future<void> _loadReplies() async {
    final String sellerId = ReviewStore.instance.sellerId;
    _repliesSellerId = sellerId;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_replyStorageKey);
      final Map<String, String> next = <String, String>{};
      if (raw != null && raw.isNotEmpty) {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final MapEntry<Object?, Object?> entry in decoded.entries) {
            final String key = entry.key?.toString() ?? '';
            final String value = entry.value?.toString() ?? '';
            if (key.isNotEmpty && value.trim().isNotEmpty) {
              next[key] = value;
            }
          }
        }
      }
      if (!mounted || _repliesSellerId != sellerId) return;
      setState(() {
        _replies
          ..clear()
          ..addAll(next);
      });
    } catch (_) {
      // Keep in-memory replies when local storage is unavailable.
    }
  }

  Future<void> _persistReplies() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_replyStorageKey, jsonEncode(_replies));
    } catch (_) {
      // Reply remains visible in memory for the current session.
    }
  }

  List<_Review> _allReviews() {
    final List<ReviewEntry> entries = ReviewStore.instance.allReviews;
    final List<_Review> list = <_Review>[
      for (int i = 0; i < entries.length; i++)
        _Review(
          id: 'user-$i-${entries[i].name}',
          initials: entries[i].initials,
          name: entries[i].name,
          rating: entries[i].rating,
          date: entries[i].date,
          timestamp: 2000000000 - i,
          comment: entries[i].comment,
        ),
    ];

    switch (_sort) {
      case _ReviewSort.newest:
        list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      case _ReviewSort.oldest:
        list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      case _ReviewSort.highest:
        list.sort((a, b) => b.rating.compareTo(a.rating));
      case _ReviewSort.lowest:
        list.sort((a, b) => a.rating.compareTo(b.rating));
    }
    return list;
  }

  String _sortLabel(BuildContext context, _ReviewSort sort) {
    return switch (sort) {
      _ReviewSort.newest => AppStrings.trOf(context, 'Newest'),
      _ReviewSort.oldest => AppStrings.trOf(context, 'Oldest'),
      _ReviewSort.highest => AppStrings.trOf(context, 'Highest'),
      _ReviewSort.lowest => AppStrings.trOf(context, 'Lowest'),
    };
  }

  Future<void> _openReplyDialog(_Review review) async {
    final String replyKey = _replyKey(review);
    final TextEditingController controller = TextEditingController(
      text: _replies[replyKey] ?? '',
    );
    String? result;
    try {
      result = await showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) {
          return AlertDialog(
            backgroundColor: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              '${AppStrings.trOf(context, 'Reply')} - ${review.name}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            content: TextField(
              controller: controller,
              maxLines: 3,
              autofocus: true,
              decoration: InputDecoration(
                hintText: AppStrings.trOf(context, 'Write your reply...'),
                filled: true,
                fillColor: AppColors.fieldFillSoft,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(AppStrings.trOf(context, 'Cancel')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.darkGreenInk,
                  foregroundColor: AppColors.limeAccent,
                ),
                onPressed: () =>
                    Navigator.of(dialogContext).pop(controller.text.trim()),
                child: Text(AppStrings.trOf(context, 'Send')),
              ),
            ],
          );
        },
      );
    } finally {
      // Dispose after the dialog's exit animation completes; disposing
      // immediately after pop can crash while the route is still animating.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        controller.dispose();
      });
    }

    if (!mounted || result == null || result.trim().isEmpty) return;
    final String reply = result.trim();
    setState(() => _replies[replyKey] = reply);
    await _persistReplies();
    if (!mounted) return;

    final String name = review.name.trim().isEmpty
        ? AppStrings.trOf(context, 'the customer')
        : review.name.trim();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AppStrings.trOf(
              context,
              'Reply sent successfully to $name.',
            ),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _reportReview(_Review review) {
    if (!mounted) return;
    final String name = review.name.trim().isEmpty
        ? AppStrings.trOf(context, 'this customer')
        : review.name.trim();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            AppStrings.trOf(
              context,
              'Report submitted for $name\'s review. Thank you for your feedback.',
            ),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.dashboardBg,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            ReviewStore.instance,
            SessionStore.instance,
            SellerProfileStore.instance,
          ]),
          builder: (BuildContext context, _) {
            final List<_Review> all = _allReviews();
            final List<_Review> visible =
                _showAll ? all : all.take(3).toList();
            final bool hasMore = all.length > 3;

            return CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate(<Widget>[
                      _HeaderBar(
                        title: AppStrings.trOf(context, 'Reviews & Ratings'),
                      ),
                      const SizedBox(height: 18),
                      const _RatingSummaryCard(),
                      const SizedBox(height: 20),
                      Row(
                        children: <Widget>[
                          Text(
                            AppStrings.trOf(context, 'Reviews'),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          _SortPill(
                            label: _sortLabel(context, _sort),
                            selected: _sort,
                            onSelected: (_ReviewSort value) {
                              setState(() => _sort = value);
                            },
                            labelFor: (s) => _sortLabel(context, s),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (visible.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.cardWhite,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            AppStrings.trOf(context, 'No reviews yet'),
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.listSubtitle,
                            ),
                          ),
                        )
                      else
                        for (final _Review review in visible)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: _ReviewCard(
                              review: review,
                              replyText: _replies[_replyKey(review)],
                              onReply: () => _openReplyDialog(review),
                              onReport: () => _reportReview(review),
                            ),
                          ),
                      if (hasMore) ...<Widget>[
                        const SizedBox(height: 4),
                        Center(
                          child: _MoreReviewsButton(
                            expanded: _showAll,
                            onTap: () => setState(() => _showAll = !_showAll),
                          ),
                        ),
                      ],
                    ]),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// --------------------------------------------------
// HEADER BAR
// --------------------------------------------------

class _HeaderBar extends StatelessWidget {
  const _HeaderBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Semantics(
          button: true,
          label: 'Back',
          child: GestureDetector(
            key: PageHeader.backKey,
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).maybePop(),
            child: HoverPress.icon(
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.arrow_back,
                  size: 18,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------
// RATING SUMMARY CARD
// --------------------------------------------------

class _RatingSummaryCard extends StatelessWidget {
  const _RatingSummaryCard();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // The seller id comes from the active session/profile, so switching
      // accounts rebuilds the summary with that account's numbers.
      listenable: Listenable.merge(<Listenable>[
        ReviewStore.instance,
        SessionStore.instance,
        SellerProfileStore.instance,
      ]),
      builder: (BuildContext context, _) {
        final ReviewStore store = ReviewStore.instance;
        final int totalCount = store.reviewCount;
        final double average = store.averageRating;
        final List<int> starCounts = store.starCounts;
        final int maxCount =
            starCounts.fold<int>(0, (a, b) => a > b ? a : b);

        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                Color(0xFF0E3E21),
                Color(0xFF15512B),
                Color(0xFF1E6337),
              ],
            ),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x180B341B),
                blurRadius: 16,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: <Widget>[
                Positioned(
                  right: -45,
                  top: -55,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: const BoxDecoration(
                      color: Color(0x1F6CC07F),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          flex: 46,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                AppStrings.trOf(context, 'Average rating'),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFFDCE7DF),
                                ),
                              ),
                              const SizedBox(height: 10),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      average.toStringAsFixed(1),
                                      style: const TextStyle(
                                        fontSize: 44,
                                        fontWeight: FontWeight.w800,
                                        height: 1.0,
                                        letterSpacing: -0.8,
                                        color: Color(0xFFC9EA6D),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Text(
                                      '/ 5',
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFC9EA6D),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.star_rounded,
                                      color: Color(0xFFC9EA6D),
                                      size: 28,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '$totalCount ${AppStrings.trOf(context, totalCount == 1 ? 'Review' : 'Reviews')}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFFDCE7DF),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          margin: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          color: const Color(0x26FFFFFF),
                        ),
                        Expanded(
                          flex: 54,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: List<Widget>.generate(5, (int index) {
                              final int stars = 5 - index;
                              final int count = starCounts[index];
                              final double progress =
                                  maxCount == 0 ? 0.0 : count / maxCount;

                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4.5),
                                child: Row(
                                  children: <Widget>[
                                    SizedBox(
                                      width: 12,
                                      child: Text(
                                        '$stars',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.star_rounded,
                                      size: 14,
                                      color: Color(0xFFC9EA6D),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          height: 8,
                                          color: const Color(0x2BFFFFFF),
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: progress,
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color:
                                                    const Color(0xFFC9EA6D),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    SizedBox(
                                      width: 34,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: <Widget>[
                                          if (count > 0) ...<Widget>[
                                            Icon(
                                              count > 1
                                                  ? Icons.group_outlined
                                                  : Icons.person_outline,
                                              size: 13,
                                              color: const Color(0xFFDCE7DF),
                                            ),
                                            const SizedBox(width: 4),
                                          ],
                                          Text(
                                            '$count',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// --------------------------------------------------
// SORT DROPDOWN PILL
// --------------------------------------------------

class _SortPill extends StatelessWidget {
  const _SortPill({
    required this.label,
    required this.selected,
    required this.onSelected,
    required this.labelFor,
  });

  final String label;
  final _ReviewSort selected;
  final ValueChanged<_ReviewSort> onSelected;
  final String Function(_ReviewSort) labelFor;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_ReviewSort>(
      initialValue: selected,
      onSelected: onSelected,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<_ReviewSort>>[
        for (final _ReviewSort sort in _ReviewSort.values)
          PopupMenuItem<_ReviewSort>(
            value: sort,
            child: Text(
              labelFor(sort),
              style: TextStyle(
                fontSize: 13,
                fontWeight: sort == selected ? FontWeight.w700 : FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFE7F0DC),
          borderRadius: BorderRadius.circular(20),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x0F000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: AppColors.textPrimary,
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// REVIEW MODEL & CARD
// --------------------------------------------------

class _Review {
  const _Review({
    required this.id,
    required this.initials,
    required this.name,
    required this.rating,
    required this.date,
    required this.timestamp,
    required this.comment,
  });

  final String id;
  final String initials;
  final String name;
  final int rating;
  final String date;
  final int timestamp;
  final String comment;
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.review,
    required this.onReply,
    required this.onReport,
    this.replyText,
  });

  final _Review review;
  final String? replyText;
  final VoidCallback onReply;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: BoxDecoration(
        color: AppColors.cardWhite,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x0D000000)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: Color(0xFFE6F1DC),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  review.initials,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0E2B19),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            review.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          review.date,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w400,
                            color: Color(0xFF6F7671),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: List<Widget>.generate(5, (int index) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: Icon(
                            Icons.star_rounded,
                            size: 16,
                            color: index < review.rating
                                ? const Color(0xFF1A5A32)
                                : const Color(0xFFDCDEDB),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      review.comment,
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: Color(0xFF2B302C),
                      ),
                    ),
                    if (replyText != null && replyText!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F8ED),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          replyText!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF154929),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(
            height: 1,
            thickness: 1,
            color: Color(0xFFEDEDEB),
          ),
          const SizedBox(height: 4),
          Row(
            children: <Widget>[
              Expanded(
                child: InkWell(
                  onTap: onReply,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const Icon(
                          Icons.reply_rounded,
                          size: 17,
                          color: Color(0xFF154929),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          AppStrings.trOf(context, 'Reply'),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF154929),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 18,
                color: const Color(0xFFEEEEEE),
              ),
              Expanded(
                child: InkWell(
                  onTap: onReport,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 17,
                          color: Color(0xFFC94436),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          AppStrings.trOf(context, 'Report'),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFC94436),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------
// MORE REVIEWS BUTTON
// --------------------------------------------------

class _MoreReviewsButton extends StatelessWidget {
  const _MoreReviewsButton({
    required this.expanded,
    required this.onTap,
  });

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFE5F0DA),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: const Color(0xFF144225),
              ),
              const SizedBox(width: 6),
              Text(
                expanded
                    ? AppStrings.trOf(context, 'Show Less')
                    : AppStrings.trOf(context, 'More Reviews'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF144225),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
