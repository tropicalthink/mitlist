import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mitlist/l10n/app_localizations_en.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/sheets/list_plan_review_sheet.dart';
import 'package:mitlist/utils/grocery_merge.dart';
import 'package:mitlist/utils/member_stays.dart';
import 'package:mitlist/utils/repeat_offer.dart';

// Days counted across the weekend the clocks change. Run under
// TZ=Europe/Amsterdam (28 March 2027 is 23 hours long, 31 October 25) to
// cover it; in UTC every day is 24 hours.
void main() {
  setUpAll(() => initializeDateFormatting('en'));
  final l10n = AppLocalizationsEn();

  test('milk bought on the short Sunday was bought yesterday, not today', () {
    expect(
        probablyHaveReasonText(
            l10n, BoughtRecently(DateTime(2027, 3, 28, 18)),
            now: DateTime(2027, 3, 29, 9), locale: 'en'),
        l10n.listPlanBoughtYesterday);
  });

  test('a last day two weeks off, over the long Sunday, is still said', () {
    final leaving = leavingSoon([
      GroupMemberProfile(
          userId: 'b',
          displayName: 'Lea',
          role: 'member',
          leavesOn: DateTime(2027, 11, 3)),
    ], now: DateTime(2027, 10, 20, 9));
    expect(leaving, hasLength(1));
  });

  test('a bill two months running, over the short Sunday, offers to repeat',
      () {
    Expense paid(DateTime day) => Expense(
          id: day.toIso8601String(),
          groupId: 'g',
          payerId: 'me',
          amount: 4000,
          baseAmount: 4000,
          fxRate: 1,
          description: 'Cleaner',
          category: 'other',
          currency: 'EUR',
          notes: '',
          date: day,
          createdAt: day,
        );
    final gaps = [
      for (final n in [6, 7, 8])
        repeatRhythm('Cleaner', DateTime(2027, 3, 23 + n),
            [paid(DateTime(2027, 3, 16)), paid(DateTime(2027, 3, 23))]),
    ];
    final winter = [
      for (final n in [6, 7, 8])
        repeatRhythm('Cleaner', DateTime(2027, 1, 23 + n),
            [paid(DateTime(2027, 1, 16)), paid(DateTime(2027, 1, 23))]),
    ];
    expect(gaps, winter);
  });
}
