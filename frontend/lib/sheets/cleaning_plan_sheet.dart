import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import '../moments/moment_director.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import '../utils/area_week.dart';
import '../utils/calendar_days.dart';
import '../utils/chore_catalog.dart';
import '../utils/chore_note.dart' show choreList;
import '../utils/chore_words.dart';
import '../utils/cleaning_draft.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_button.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_tap.dart';
import '../widgets/chip.dart';
import '../widgets/chores/choices.dart';
import '../widgets/chores/person_chip.dart';
import '../widgets/chores/plan_table.dart';
import '../widgets/chores/pressed_blanks.dart';
import '../widgets/chores/writing.dart';
import '../widgets/link_row.dart';
import '../widgets/member_search.dart';
import '../widgets/steady_page.dart';
import '../widgets/whole_words.dart';

/// Writing a household's cleaning plan down, and changing it. It is the plan
/// itself, there from the first frame: a sentence that says when everybody
/// swaps and who is in it, and its table. Whatever can be another is pressed,
/// with its choices right over the button, and the table says at once what
/// comes of it.
class CleaningPlanSheet extends StatefulWidget {
  const CleaningPlanSheet({
    super.key,
    required this.draft,
    required this.people,
    this.dirty,
  });

  final CleaningDraft draft;
  final ChorePeople people;
  final ValueNotifier<bool>? dirty;

  /// Answers the plan to save, or [stop].
  static Future<Object?> show(
    BuildContext context, {
    required String groupId,
    required List<String> living,
    required ChorePeople people,
    required List<CurrentChore> chores,
    List<String> zones = const [],
    List<MemberAway> away = const [],
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final code = Localizations.localeOf(context).languageCode;
    final lang = ChoreCatalog.languages.contains(code) ? code : 'en';
    final now = DateTime.now();
    final draft = switch (cleaningPlanOf(chores)) {
      final plan? => CleaningDraft.of(plan,
          lang: lang, living: living, chores: chores, zones: zones, now: now),
      null => CleaningDraft.fresh(
          groupId: groupId,
          lang: lang,
          living: living,
          chores: chores,
          zones: zones,
          away: away,
          today: now),
    };
    final dirty = ValueNotifier<bool>(false);
    final answer = showAppBottomSheet<Object>(
      context: context,
      title: l10n.planTitle,
      isDirtyListenable: dirty,
      bodyScrolls: false,
      body: CleaningPlanSheet(draft: draft, people: people, dirty: dirty),
    );
    unawaited(answer.whenComplete(dirty.dispose));
    return answer;
  }

  /// The plan is to end.
  static const Object stop = #stop;

  @override
  State<CleaningPlanSheet> createState() => _CleaningPlanSheetState();
}

/// What can be pressed beside the areas, which are blanks by their id.
enum _Blank { every, day, who, off }

class _CleaningPlanSheetState extends State<CleaningPlanSheet>
    with PressedBlanks<Object, CleaningPlanSheet> {
  /// An area or a subtask is being named over the button.
  bool _naming = false;

  CleaningDraft get _draft => widget.draft;

  void _change(VoidCallback change, {bool closing = false}) {
    MomentDirector.of(context).touch();
    setState(change);
    widget.dirty?.value = _draft.was == null || _draft.changed;
    if (closing) close();
  }

  void _toggle(Object blank) => toggle(blank, opening: () => _naming = false);

  void _addArea(String name) {
    DraftArea? added;
    _change(() {
      _naming = false;
      added = _draft.add(name);
    });
    if (added case final area?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) bringIntoView(area.id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final height = MediaQuery.sizeOf(context).height;
    return CallbackShortcuts(
      bindings: {
        if (open != null)
          const SingleActivator(LogicalKeyboardKey.escape): close,
      },
      child: SteadyPage(
        // Room for the choices, so that the table stays in sight over them.
        least: (height * 0.9).clamp(0, 800) - MitlistSpacing.xxl,
        footAtRest: open == null && !_naming,
        onTapBeside: () {
          FocusManager.instance.primaryFocus?.unfocus();
          close();
        },
        page: Padding(
          padding: const EdgeInsets.fromLTRB(
              MitlistSpacing.lg, 0, MitlistSpacing.lg, MitlistSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _page(l10n),
          ),
        ),
        foot: TextFieldTapRegion(
          child: foot(
            state: (open, _naming),
            choices: _choices(l10n),
            button: ({required beside}) => AppButton(
              size: beside ? AppButtonSize.md : AppButtonSize.lg,
              text: _draft.was == null ? l10n.planStart : l10n.commonSave,
              onPressed: _draft.areas.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(_draft),
            ),
          ),
        ),
      ),
    );
  }

  Widget _blank(_Blank blank, String what, String words) => KeyedSubtree(
        key: keyOf(blank),
        child: SentenceBlank(
          key: ValueKey('plan-blank-${blank.name}'),
          what: what,
          words: words,
          open: open == blank,
          onTap: () => _toggle(blank),
        ),
      );

  List<Widget> _page(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final draft = _draft;
    final plan = draft.plan;
    final now = draft.now(plan);
    final was = draft.was;
    final doneBy = {
      if (was != null)
        for (final c in draft.chores)
          if (was.area(c.chore.id) != null)
            c.chore.id: AreaWeek.of(c, was, me: widget.people.me).done?.by,
    };
    final same = draft.same;
    return [
      WrittenSentence(
        words:
            l10n.planSwapEvery(WrittenSentence.gap(0), WrittenSentence.gap(1)),
        blanks: [
          _blank(_Blank.every, l10n.choreHowOften,
              l10n.planEveryWeeks(draft.every)),
          _blank(_Blank.day, l10n.choreWhichDay, DayRow.name(l10n, draft.day)),
        ],
      ),
      WrittenSentence(
        words: l10n.planWho(WrittenSentence.gap(0)),
        blanks: [_blank(_Blank.who, l10n.planWhoLabel, _whoWords(l10n))],
      ),
      const SizedBox(height: MitlistSpacing.xs),
      PlanTable(
        plan: plan,
        now: {
          for (final MapEntry(:key, :value) in now.entries)
            key: (who: value, doneBy: doneBy[key]),
        },
        people: widget.people,
        names: {for (final a in draft.areas) a.id: a.name},
        nameStyle: writtenStyle(context, size: _nameSize),
        name: (id) =>
            _areaName(l10n, draft.areas.firstWhere((a) => a.id == id)),
        off: draft.spare ? _offName(l10n, theme) : null,
      ),
      if (same.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: MitlistSpacing.md),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            spacing: MitlistSpacing.md,
            children: [
              Text(
                (draft.keep ? l10n.planKeeps : l10n.planTakes)(
                    choreList(l10n, [for (final chore in same) chore.name])),
                style: quiet,
              ),
              PlanWord(
                draft.keep ? l10n.planTakesPut : l10n.planTakesKeep,
                onTap: () => _change(() => draft.keep = !draft.keep),
              ),
            ],
          ),
        ),
      if (was != null) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.md),
          child: Text(
            daysBetween(was.weekOn, was.swapsOn) == 7
                ? l10n.planStays
                : l10n.planStaysUntil(
                    DateFormat.MMMd(l10n.localeName).format(plan.swapsOn)),
            style: quiet,
          ),
        ),
        LinkRow(
          label: l10n.planStop,
          chevron: false,
          color: theme.colorScheme.error,
          onTap: () => Navigator.of(context).pop(CleaningPlanSheet.stop),
        ),
      ],
    ];
  }

  static const double _nameSize = 17;

  /// "everyone", or "you, Ana and Jonas".
  String _whoWords(AppLocalizations l10n) => _draft.everyone
      ? l10n.planEveryone
      : choreList(l10n, [
          for (final id in _draft.living)
            if (_draft.who.contains(id) && widget.people.isMe(id))
              l10n.activityYou.toLowerCase(),
          for (final id in _draft.living)
            if (_draft.who.contains(id) && !widget.people.isMe(id))
              widget.people.called(l10n, id),
        ]);

  Widget _areaName(AppLocalizations l10n, DraftArea area) {
    final theme = Theme.of(context);
    final parts = [for (final part in area.has) part.title].join(', ');
    return KeyedSubtree(
      key: keyOf(area.id),
      child: _Pressed(
        key: ValueKey('plan-name-${area.id}'),
        words: area.name,
        style: writtenStyle(context, size: _nameSize),
        said: parts.isEmpty ? area.name : '${area.name}: $parts',
        open: open == area.id,
        onTap: () => _toggle(area.id),
        under: parts.isEmpty
            ? null
            : Text(
                parts,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
      ),
    );
  }

  Widget _offName(AppLocalizations l10n, ThemeData theme) => KeyedSubtree(
        key: keyOf(_Blank.off),
        child: _Pressed(
          key: const ValueKey('plan-blank-off'),
          words: _draft.share ? l10n.planNoWeekOff : l10n.planWeekOff,
          style: theme.textTheme.bodyLarge!.copyWith(
              fontWeight: FontWeight.w500,
              color: theme.colorScheme.onSurfaceVariant),
          open: open == _Blank.off,
          onTap: () => _toggle(_Blank.off),
        ),
      );

  // ---- What can be chosen ----------------------------------------------------

  Widget _choices(AppLocalizations l10n) {
    final draft = _draft;
    return switch (open) {
      _Blank.every => ChipsOver(children: [
          for (final weeks in const [1, 2, 4])
            AppChip(
              label: toBeginningOfSentenceCase(
                  l10n.planEveryWeeks(weeks), l10n.localeName),
              selected: draft.every == weeks,
              onSelected: (_) =>
                  _change(() => draft.every = weeks, closing: true),
            ),
        ]),
      _Blank.day => DayRow(
          selected: (day) => day == draft.day,
          onTap: (day) => _change(() => draft.day = day, closing: true),
        ),
      _Blank.who => _whoChips(l10n),
      _Blank.off => RowsOver(rows: [
          ChoiceRow(
            title: l10n.planOffTitle,
            hint: l10n.planOffWhy,
            chosen: !draft.share,
            oneOf: true,
            onTap: () => _change(() => draft.share = false, closing: true),
          ),
          ChoiceRow(
            title: l10n.planShareTitle,
            hint: l10n.planShareWhy,
            chosen: draft.share,
            oneOf: true,
            onTap: () => _change(() => draft.share = true, closing: true),
          ),
        ]),
      final String id =>
        _areaChips(l10n, draft.areas.firstWhere((area) => area.id == id)),
      _ => _areasToAdd(l10n),
    };
  }

  Widget _areasToAdd(AppLocalizations l10n) {
    if (_naming) {
      return ChipsOver(children: [
        NewZoneField(
          hint: l10n.planAreaHint,
          name: l10n.planAreaNew,
          onDone: (name) => name.trim().isEmpty
              ? setState(() => _naming = false)
              : _addArea(name),
        ),
      ]);
    }
    return SideScroll(children: [
      for (final name in _draft.offered)
        AppChip(
          key: ValueKey('plan-add-$name'),
          label: name,
          leading: const AppIcon(name: 'plus', size: 14),
          semanticHint: l10n.commonAdd,
          onSelected: (_) => _addArea(name),
        ),
      if (_draft.areas.length < CleaningDraft.mostAreas) _other(l10n),
    ]);
  }

  Widget _other(AppLocalizations l10n) => AppChip(
        key: const ValueKey('plan-add-other'),
        label: l10n.planOther,
        leading: const AppIcon(name: 'plus', size: 14),
        onSelected: (_) => setState(() => _naming = true),
      );

  Widget _areaChips(AppLocalizations l10n, DraftArea area) =>
      ChipsOver(children: [
        for (final part in area.parts)
          AppChip(
            key: ValueKey('plan-part-${part.title}'),
            label: part.title,
            selected: part.on,
            onSelected: (_) => _change(() => part.on = !part.on),
          ),
        if (_naming)
          NewZoneField(
            hint: l10n.choreDetailNewSubtask,
            name: l10n.choreDetailNewSubtask,
            onDone: (title) => _change(() {
              _naming = false;
              _draft.addPart(area, title);
            }),
          )
        else if (area.has.length < CleaningDraft.mostParts)
          _other(l10n),
        // On a line of its own, away from what is pressed one by one.
        Row(children: [
          Flexible(
            child: PlanWord(
              l10n.planAreaRemove(area.name),
              color: Theme.of(context).colorScheme.error,
              onTap: () {
                close();
                _change(() => _draft.remove(area));
              },
            ),
          ),
        ]),
      ]);

  Widget _whoChips(AppLocalizations l10n) {
    final draft = _draft;
    Widget person(String id) => PersonChip(
          id: id,
          people: widget.people,
          selected: draft.who.contains(id),
          onTap: () => _change(() => draft.pick(id)),
        );
    final big = isBigHousehold(draft.living.length);
    return ChipsOver(children: [
      AppChip(
        label: l10n.choreWhoEveryone,
        selected: draft.everyone,
        onSelected: (_) => _change(draft.pickAll, closing: true),
      ),
      if (!big)
        for (final id in widget.people.living)
          if (draft.living.contains(id)) person(id),
      if (big)
        HouseholdPeopleList(
          wrap: true,
          spacing: MitlistSpacing.sm,
          people: [
            for (final id in widget.people.living)
              (id: id, name: widget.people.fullNames[id] ?? ''),
          ],
          itemBuilder: (context, id) => person(id),
        ),
    ]);
  }
}

/// Words that can be pressed to say them differently, over a broken line.
class _Pressed extends StatelessWidget {
  const _Pressed({
    super.key,
    required this.words,
    required this.style,
    required this.open,
    required this.onTap,
    this.said,
    this.under,
  });

  final String words;
  final TextStyle style;
  final bool open;
  final VoidCallback onTap;

  /// What a screen reader calls it.
  final String? said;
  final Widget? under;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppTap(
      onTap: onTap,
      expanded: open,
      label: said ?? words,
      hint: AppLocalizations.of(context)!.commonChange,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Underlined(
              broken: !open,
              color:
                  open ? theme.colorScheme.primary : theme.colorScheme.outline,
              child: Padding(
                padding: const EdgeInsets.only(bottom: MitlistSpacing.xs),
                child: WholeWords(
                  words,
                  maxLines: 4,
                  style: open
                      ? style.copyWith(
                          color: MitlistTones.of(context).primaryText)
                      : style,
                ),
              ),
            ),
            if (under case final under?)
              Padding(
                padding: const EdgeInsets.only(top: MitlistSpacing.xs),
                child: under,
              ),
          ],
        ),
      ),
    );
  }
}
