import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/services/activity_service.dart';
import 'package:mitlist/utils/hub_helpers.dart';

// The household's own changes in the feed (D-82, include=household).

ActivityLogModel _line(String type,
        {String? title, String? context, String? target = 'u3'}) =>
    ActivityLogModel.fromJson({
      'id': 'h1',
      'group_id': 'g1',
      'type': type,
      if (title != null) 'title': title,
      if (context != null) 'context': context,
      'user_id': 'u2',
      'user_name': 'Sam',
      if (target != null) 'target_user_id': target,
      if (target != null) 'target_user_name': 'Alex',
      'entity_type': 'member',
      'entity_id': 'm1',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  test('the app asks for the household lines', () {
    expect(activityFeedInclude.split(','), contains('household'));
  });

  test('removals, moved-out asks and answers read as what happened', () {
    expect(formatActivityLine(_line('member_removed'), en),
        'Removed Alex · today');
    expect(formatActivityLine(_line('member_restored'), en),
        'Put Alex back · today');
    expect(formatActivityLine(_line('moved_out_asked'), en),
        'Said Alex moved out · today');
    expect(
        formatActivityLine(_line('moved_out_asked'), de, currentUserId: 'u3'),
        'Sagt, du bist ausgezogen · heute');
    expect(formatActivityLine(_line('still_lives_here'), en),
        'Still lives here · today');
    expect(formatActivityLine(_line('moved_out_withdrawn'), en),
        'Alex stays after all · today');
  });

  test('a household edit names a new name, else says settings', () {
    expect(
        formatActivityLine(
            _line('household_edited',
                title: 'Linden St', context: 'name,currency', target: null),
            en),
        'Renamed the household to Linden St · today');
    expect(
        formatActivityLine(
            _line('household_edited',
                title: 'Linden St', context: 'currency', target: null),
            en),
        "Changed the household's settings · today");
    expect(
        formatActivityLine(
            _line('section_edited', title: 'Floor 2', target: null), en),
        'Changed the section Floor 2 · today');
  });

  test('"That was me" lines (D-83) are asked for and read as what happened',
      () {
    expect(activityFeedInclude.split(','), contains('member_merge'));
    expect(formatActivityLine(_line('member_claimed'), en),
        'Said Alex was them · today');
    expect(formatActivityLine(_line('member_merged'), en),
        'Was Alex on another phone · today');
    expect(formatActivityLine(_line('member_merged'), de),
        'War Alex auf einem anderen Handy · heute');
  });
}
