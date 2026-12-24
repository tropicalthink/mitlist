import 'dart:convert';
import 'dart:io';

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
  // The line stands under a name that is also "You": a French or Spanish verb
  // in the third person ("Toi / A coché le lait") reads wrong there.
  test('feed lines read right under "You" in French and Spanish', () {
    for (final (lang, verb) in [
      ('fr', RegExp(r'^(A|Dit|Était|Habite) ')),
      ('es', RegExp(r'^(Se |Le )?\S+(ó|jo) ')),
    ]) {
      final arb =
          (jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync()) as Map)
              .cast<String, dynamic>();
      expect([
        for (final MapEntry(:key, :value) in arb.entries)
          // Said to "you" by someone else, never by you.
          if (key.startsWith('activity') &&
              !key.endsWith('You') &&
              verb.hasMatch('$value'))
            key,
      ], isEmpty, reason: lang);
    }
  });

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
        'Still living here · today');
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
        '“That was me”: Alex · today');
    expect(formatActivityLine(_line('member_merged'), en),
        'The same person as Alex · today');
    expect(formatActivityLine(_line('member_merged'), de),
        'Dieselbe Person wie Alex · heute');
  });
}
