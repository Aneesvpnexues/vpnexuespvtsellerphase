import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seller_app/data/review_store.dart';
import 'package:seller_app/data/session_store.dart';
import 'package:seller_app/screens/review_ratings_page.dart';

/// BUG: the same placeholder reviews were shown for every seller account.
/// Submitted reviews were also held in one global list, so they leaked into
/// whichever account happened to be open.
void main() {
  setUp(() {
    ReviewStore.instance.clearAll();
    ReviewStore.instance.setSellerId(null);
    SessionStore.instance.endSession();
  });

  test('each account gets its own set of dummy reviews', () {
    ReviewStore.instance.setSellerId('seller-one');
    final List<ReviewEntry> first = ReviewStore.instance.dummyReviews;

    ReviewStore.instance.setSellerId('seller-two');
    final List<ReviewEntry> second = ReviewStore.instance.dummyReviews;

    expect(first, isNotEmpty);
    expect(
      second.map((ReviewEntry r) => r.comment).toList(),
      isNot(first.map((ReviewEntry r) => r.comment).toList()),
    );
  });

  test('switching back to an account restores the same dummy reviews', () {
    ReviewStore.instance.setSellerId('seller-one');
    final List<String> first =
        ReviewStore.instance.dummyReviews.map((ReviewEntry r) => r.comment).toList();

    ReviewStore.instance.setSellerId('seller-two');
    ReviewStore.instance.setSellerId('seller-one');

    expect(
      ReviewStore.instance.dummyReviews.map((ReviewEntry r) => r.comment).toList(),
      first,
    );
  });

  test('submitted reviews belong to the account that wrote them', () {
    const ReviewEntry mine = ReviewEntry(
      initials: 'ME',
      name: 'Mine',
      rating: 5,
      date: '1 Jan 2025',
      comment: 'Only on my account.',
    );

    ReviewStore.instance.setSellerId('seller-one');
    ReviewStore.instance.add(mine);

    expect(ReviewStore.instance.reviews, <ReviewEntry>[mine]);
    expect(
      ReviewStore.instance.reviewCount,
      1 + ReviewStore.instance.dummyReviews.length,
    );

    ReviewStore.instance.setSellerId('seller-two');
    expect(ReviewStore.instance.reviews, isEmpty);

    ReviewStore.instance.setSellerId('seller-one');
    expect(ReviewStore.instance.reviews, <ReviewEntry>[mine]);
  });

  test('identity follows the signed-in phone number', () {
    SessionStore.instance.startSession(
      phone: '+91 90000 11111',
      userName: 'Seller One',
      method: SessionStore.loginMethod,
    );

    expect(ReviewStore.instance.sellerId, '919000011111');
  });

  testWidgets('the page swaps reviewers when the account changes',
      (WidgetTester tester) async {
    ReviewStore.instance.setSellerId('seller-one');
    final String firstName = ReviewStore.instance.dummyReviews.first.name;
    await tester.pumpWidget(const MaterialApp(home: ReviewRatingsPage()));
    expect(find.text(firstName), findsOneWidget);

    ReviewStore.instance.setSellerId('seller-two');
    await tester.pumpAndSettle();
    final String secondName = ReviewStore.instance.dummyReviews.first.name;

    expect(secondName, isNot(firstName));
    expect(find.text(firstName), findsNothing);
    expect(find.text(secondName), findsOneWidget);
  });
}
