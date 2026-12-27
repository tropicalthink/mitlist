import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
import '../../models/group_models.dart';
import '../../providers/chore_provider.dart';
import '../../providers/group_provider.dart';
import '../../theme/spacing.dart';
import '../../utils/chore_catalog.dart';
import '../../utils/chore_day.dart';
import '../../utils/chore_rhythm_label.dart';
import '../../utils/chore_starter.dart';
import '../../utils/friendly_error.dart';
import '../../widgets/animated_check_toggle.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/chore_icon.dart';
import '../../widgets/fitting_title.dart';
import '../../widgets/link_row.dart';
import '../../widgets/mitlist_app_bar.dart';

/// Common chores by room, the usual ones ticked: a home's chores set up in
/// two taps instead of one form per chore. Everything is created
/// offline-first, rotating among everyone and spread over the week.
class ChoreStarterScreen extends ConsumerStatefulWidget {
  const ChoreStarterScreen({
    super.key,
    required this.groupId,
    this.existingChoreNames = const [],
    this.order = const [],
    this.away = const [],
    this.offersPlan = false,
  });

  final String groupId;

  /// Whoever would rather share the cleaning by areas finds the way here.
  final bool offersPlan;

  /// Who lives here, in the order a rotation goes, and who is away: each
  /// chore says at once with whom it starts.
  final List<String> order;
  final List<MemberAway> away;

  /// The household's chores, so the page leaves out what it already has.
  final List<String> existingChoreNames;

  /// What the page answers when a cleaning plan is wanted instead.
  static const Object plan = #plan;

  /// Opens the page; resolves the number of chores added (0 when none), or
  /// [plan].
  static Future<Object> open(
    BuildContext context, {
    required String groupId,
    List<String> existingChoreNames = const [],
    List<String> order = const [],
    List<MemberAway> away = const [],
    bool offersPlan = false,
  }) async {
    final answer = await Navigator.of(context).push<Object>(
      MaterialPageRoute(
        builder: (_) => ChoreStarterScreen(
          groupId: groupId,
          existingChoreNames: existingChoreNames,
          order: order,
          away: away,
          offersPlan: offersPlan,
        ),
      ),
    );
    return answer ?? 0;
  }

  @override
  ConsumerState<ChoreStarterScreen> createState() => _ChoreStarterScreenState();
}

class _ChoreStarterScreenState extends ConsumerState<ChoreStarterScreen> {
  late final Set<String> _have =
      ChoreStarter.alreadyThere(widget.existingChoreNames);
  late final Set<String> _chosen = {
    for (final id in ChoreStarter.preselected)
      if (!_have.contains(id)) id,
  };
  bool _saving = false;

  String get _lang {
    final code = Localizations.localeOf(context).languageCode;
    return ChoreCatalog.languages.contains(code) ? code : 'en';
  }

  Future<void> _add() async {
    if (_saving || _chosen.isEmpty) return;
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context)!;
    try {
      final groupRepo = await ref.read(groupRepositoryProvider.future);
      final group = (await groupRepo.getGroupsOnce())
          .where((g) => g.id == widget.groupId)
          .firstOrNull;
      final zones = group?.choreZones ?? const <String>[];
      final plan = ChoreStarter.build(
        groupId: widget.groupId,
        chosen: _chosen,
        lang: _lang,
        existingZones: zones,
        today: DateTime.now(),
      );
      // Rooms first, so the chores' zones are on the household when the
      // Chores tab draws its zone chips.
      if (plan.zones.length != zones.length) {
        await groupRepo.updateGroupOfflineFirst(
          widget.groupId,
          UpdateGroupRequest(choreZones: plan.zones),
        );
        ref.invalidate(cachedGroupsProvider);
      }
      final choreRepo = await ref.read(choreRepositoryProvider.future);
      final made = <Chore>[];
      for (final request in plan.chores) {
        final rows = await choreRepo.getCurrentChoresOnce(widget.groupId);
        final result = await choreRepo.createOfflineFirst(
          request,
          startsWith: whoStarts(
            rows,
            order: widget.order,
            due: DateTime.now(),
            away: widget.away,
          ),
        );
        made.add(result.chore);
      }
      if (!mounted) return;
      AppToast.undo(
        context,
        message: l10n.choreStarterAdded(made.length),
        onUndo: () async {
          for (final chore in made) {
            await choreRepo.deleteOfflineFirst(
              choreRepo.resolveId(chore.id),
              groupId: widget.groupId,
              name: chore.name,
            );
          }
        },
      );
      Navigator.of(context).pop(plan.chores.length);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final lang = _lang;
    final rooms = [
      for (final room in ChoreStarter.rooms)
        (
          room: room,
          kinds: [
            for (final kind in ChoreStarter.kindsIn(room))
              if (!_have.contains(kind.id)) kind,
          ],
        ),
    ].where((r) => r.kinds.isNotEmpty).toList();

    return Scaffold(
      appBar: MitlistAppBar(
        title: FittingTitle(l10n.choreStarterTitle, style: null, maxLines: 2),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          MitlistSpacing.md,
          MitlistSpacing.sm,
          MitlistSpacing.md,
          MitlistSpacing.lg,
        ),
        children: [
          Text(
            l10n.choreStarterIntro,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (widget.offersPlan)
            LinkRow(
              label: l10n.planMake,
              subtitle: l10n.planWhy,
              onTap: () => Navigator.of(context).pop(ChoreStarterScreen.plan),
            ),
          for (final r in rooms) ...[
            const SizedBox(height: MitlistSpacing.lg),
            Semantics(
              header: true,
              child: Row(
                children: [
                  AppIcon(
                    name: ChoreCatalog.roomIcon(r.room),
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: MitlistSpacing.sm),
                  Expanded(
                    child: Text(
                      ChoreCatalog.roomName(r.room, lang)!,
                      style: theme.textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: MitlistSpacing.xs),
            for (final kind in r.kinds)
              _StarterRow(
                name: kind.nameIn(lang),
                rhythm: choreRhythmLabel(
                    l10n, kind.cadence.frequency, kind.cadence.interval),
                chosen: _chosen.contains(kind.id),
                onChanged: _saving
                    ? null
                    : (on) => setState(() =>
                        on ? _chosen.add(kind.id) : _chosen.remove(kind.id)),
              ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          child: AppButton(
            size: AppButtonSize.lg,
            text: l10n.choreStarterAdd(_chosen.length),
            isLoading: _saving,
            onPressed: _chosen.isEmpty || _saving ? null : _add,
          ),
        ),
      ),
    );
  }
}

class _StarterRow extends StatelessWidget {
  const _StarterRow({
    required this.name,
    required this.rhythm,
    required this.chosen,
    required this.onChanged,
  });

  final String name;
  final String rhythm;
  final bool chosen;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: AppTap(
        button: false,
        ink: true,
        checked: chosen,
        label: '$name, $rhythm',
        onTap: onChanged == null ? null : () => onChanged!(!chosen),
        child: Row(
          children: [
            ExcludeFocus(
              child: ExcludeSemantics(
                child: AnimatedCheckToggle(
                  value: chosen,
                  onChanged: onChanged == null ? null : (v) => onChanged!(v),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.bodyMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      rhythm,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(
                left: MitlistSpacing.sm,
                right: MitlistSpacing.xs,
              ),
              child: ChoreIcon(name: name),
            ),
          ],
        ),
      ),
    );
  }
}
