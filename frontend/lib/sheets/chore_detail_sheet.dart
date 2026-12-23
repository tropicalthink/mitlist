import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../theme/spacing.dart';
import '../theme/typography.dart';
import '../widgets/app_bottom_sheet.dart';
import '../widgets/app_divider.dart';
import '../widgets/app_button.dart';
import '../widgets/app_button_pair.dart';
import '../widgets/app_card.dart';
import '../widgets/app_dialog.dart';
import '../widgets/animated_check_toggle.dart';
import '../widgets/app_icon.dart';
import '../widgets/app_input.dart';
import '../widgets/chip.dart';

/// The figures only the server knows about a chore: how often it was done,
/// when and by whom.
class ChoreDetailStats {
  const ChoreDetailStats({
    this.trackedCount,
    this.lastTrackedAt,
    this.lastDoneByLabel,
    this.averageFrequencyHours,
  });

  final int? trackedCount;
  final DateTime? lastTrackedAt;
  final String? lastDoneByLabel;
  final double? averageFrequencyHours;
}

class ChoreDetailSheet extends StatefulWidget {
  const ChoreDetailSheet({
    super.key,
    required this.choreId,
    required this.title,
    required this.statusLabel,
    required this.assignee,
    this.nextAssignee,
    this.frequencyLabel,
    this.zone,
    required this.dueDate,
    this.trackedCount,
    this.lastTrackedAt,
    this.lastDoneByLabel,
    this.averageFrequencyHours,
    this.subtasks = const [],
    this.statsLater,
    this.subtasksLater,
    this.supplies = const [],
    this.onMarkDone,
    this.onSkip,
    this.onRescheduleTomorrow,
    this.onUndo,
    this.onToggleSubtask,
    this.onAddSubtask,
    this.onDeleteSubtask,
    this.onReorderSubtasks,
    this.onAddSuppliesToList,
    this.onEdit,
    this.onDelete,
  });

  final String choreId;
  final String title;
  final String statusLabel;
  final String assignee;

  /// Who the turn passes to after the current assignee, when the rotation is
  /// deterministic — the same "→ next" cue the queue tile shows.
  final String? nextAssignee;

  /// Human rhythm label ("Every 2 weeks", "As needed"); the one fact the sheet
  /// was missing about a recurring chore.
  final String? frequencyLabel;

  /// Household zone (kitchen, bathroom, ...) the chore is filed under.
  final String? zone;
  final DateTime dueDate;
  final int? trackedCount;
  final DateTime? lastTrackedAt;
  final String? lastDoneByLabel;
  final double? averageFrequencyHours;
  final List<ChoreSubtask> subtasks;

  /// Server figures that arrive after the sheet opened from the cache; they
  /// replace the ones given directly.
  final Future<ChoreDetailStats?>? statsLater;

  /// The server's subtasks, arriving after the sheet opened with the cached
  /// ones. Ignored once the person has changed a subtask here.
  final Future<List<ChoreSubtask>?>? subtasksLater;
  final List<String> supplies;
  final VoidCallback? onMarkDone;
  final ValueChanged<String?>? onSkip;
  final VoidCallback? onRescheduleTomorrow;
  final VoidCallback? onUndo;
  final void Function(String subtaskId, bool completed)? onToggleSubtask;
  final Future<String?> Function(String title)? onAddSubtask;
  final ValueChanged<String>? onDeleteSubtask;
  final ValueChanged<List<String>>? onReorderSubtasks;
  final VoidCallback? onAddSuppliesToList;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  static Future<void> show(
    BuildContext context, {
    required String choreId,
    required String title,
    required String statusLabel,
    required String assignee,
    String? nextAssignee,
    String? frequencyLabel,
    String? zone,
    required DateTime dueDate,
    int? trackedCount,
    DateTime? lastTrackedAt,
    String? lastDoneByLabel,
    double? averageFrequencyHours,
    List<ChoreSubtask> subtasks = const [],
    Future<ChoreDetailStats?>? statsLater,
    Future<List<ChoreSubtask>?>? subtasksLater,
    List<String> supplies = const [],
    VoidCallback? onMarkDone,
    ValueChanged<String?>? onSkip,
    VoidCallback? onRescheduleTomorrow,
    VoidCallback? onUndo,
    void Function(String subtaskId, bool completed)? onToggleSubtask,
    Future<String?> Function(String title)? onAddSubtask,
    ValueChanged<String>? onDeleteSubtask,
    ValueChanged<List<String>>? onReorderSubtasks,
    VoidCallback? onAddSuppliesToList,
    VoidCallback? onEdit,
    VoidCallback? onDelete,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet(
      context: context,
      title: l10n.choreDetailTitle,
      body: ChoreDetailSheet(
        choreId: choreId,
        title: title,
        statusLabel: statusLabel,
        assignee: assignee,
        nextAssignee: nextAssignee,
        frequencyLabel: frequencyLabel,
        zone: zone,
        dueDate: dueDate,
        trackedCount: trackedCount,
        lastTrackedAt: lastTrackedAt,
        lastDoneByLabel: lastDoneByLabel,
        averageFrequencyHours: averageFrequencyHours,
        subtasks: subtasks,
        statsLater: statsLater,
        subtasksLater: subtasksLater,
        supplies: supplies,
        onMarkDone: onMarkDone,
        onSkip: onSkip,
        onRescheduleTomorrow: onRescheduleTomorrow,
        onUndo: onUndo,
        onToggleSubtask: onToggleSubtask,
        onAddSubtask: onAddSubtask,
        onDeleteSubtask: onDeleteSubtask,
        onReorderSubtasks: onReorderSubtasks,
        onAddSuppliesToList: onAddSuppliesToList,
        onEdit: onEdit,
        onDelete: onDelete,
      ),
    );
  }

  @override
  State<ChoreDetailSheet> createState() => _ChoreDetailSheetState();
}

class _ChoreDetailSheetState extends State<ChoreDetailSheet> {
  late List<ChoreSubtask> _subtasks;
  final TextEditingController _subtaskController = TextEditingController();
  bool _showAddSubtask = false;
  bool _isDeleting = false;
  bool _isSavingSubtask = false;
  bool _subtasksEdited = false;
  ChoreDetailStats? _lateStats;

  int? get _trackedCount => _lateStats?.trackedCount ?? widget.trackedCount;
  DateTime? get _lastTrackedAt =>
      _lateStats?.lastTrackedAt ?? widget.lastTrackedAt;
  String? get _lastDoneByLabel =>
      _lateStats?.lastDoneByLabel ?? widget.lastDoneByLabel;
  double? get _averageFrequencyHours =>
      _lateStats?.averageFrequencyHours ?? widget.averageFrequencyHours;

  @override
  void initState() {
    super.initState();
    _subtasks = List.from(widget.subtasks);
    widget.statsLater?.then((stats) {
      if (mounted && stats != null) setState(() => _lateStats = stats);
    }, onError: (Object _) {});
    widget.subtasksLater?.then((subtasks) {
      if (!mounted || subtasks == null || _subtasksEdited) return;
      setState(() => _subtasks = List.from(subtasks));
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _subtaskController.dispose();
    super.dispose();
  }

  void _handleSkip() async {
    final l10n = AppLocalizations.of(context)!;
    var typed = '';
    // The sheet lives in its tab's navigator, the dialog in the root one.
    void close([String? reason]) =>
        Navigator.of(context, rootNavigator: true).pop(reason);
    final reason = await showAppDialog<String>(
      context: context,
      title: l10n.choreDetailSkipTitle,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppInput(
            label: l10n.choreDetailSkipReason,
            hint: l10n.choreDetailSkipReasonHint,
            onChanged: (value) => typed = value,
            onSubmitted: close,
          ),
          const SizedBox(height: MitlistSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              AppButton(
                variant: AppButtonVariant.outline,
                color: AppButtonColor.neutral,
                text: l10n.commonCancel,
                onPressed: close,
              ),
              const SizedBox(width: MitlistSpacing.sm),
              AppButton(
                variant: AppButtonVariant.outline,
                color: AppButtonColor.neutral,
                text: l10n.commonSkip,
                onPressed: () => close(typed.trim()),
              ),
            ],
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (reason != null && widget.onSkip != null) {
      widget.onSkip!(reason.isEmpty ? null : reason);
    }
  }

  void _handleToggleSubtask(String subtaskId) {
    _subtasksEdited = true;
    bool newCompleted = false;
    setState(() {
      final idx = _subtasks.indexWhere((s) => s.id == subtaskId);
      if (idx != -1) {
        newCompleted = !_subtasks[idx].completed;
        _subtasks[idx] = _subtasks[idx].copyWith(
          completed: newCompleted,
        );
      }
    });
    widget.onToggleSubtask?.call(subtaskId, newCompleted);
  }

  void _handleAddSubtask() async {
    _subtasksEdited = true;
    if (!_showAddSubtask) {
      setState(() => _showAddSubtask = true);
      return;
    }
    final title = _subtaskController.text.trim();
    if (title.isEmpty || _isSavingSubtask) return;
    setState(() => _isSavingSubtask = true);
    final newSubtaskId = await widget.onAddSubtask?.call(title);
    if (!mounted) return;
    if (newSubtaskId != null) {
      setState(() {
        _subtasks.add(
          ChoreSubtask(
            id: newSubtaskId,
            choreId: widget.choreId,
            title: title,
            completed: false,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        _subtaskController.clear();
        _showAddSubtask = false;
      });
    }
    setState(() => _isSavingSubtask = false);
  }

  void _handleDeleteSubtask(String subtaskId) {
    _subtasksEdited = true;
    setState(() {
      _subtasks.removeWhere((s) => s.id == subtaskId);
    });
    widget.onDeleteSubtask?.call(subtaskId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            widget.title,
            style: textTheme.headlineSmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: MitlistSpacing.space1),
        // The state reads as a line under the name, not a filled pill: the
        // sheet's one loud thing is Mark done.
        Text(
          widget.statusLabel,
          style: textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        // The one thing people open the sheet for, first and never below the
        // fold (plans/051); Skip and Move to tomorrow share the row under it.
        if (widget.onMarkDone != null) ...[
          const SizedBox(height: MitlistSpacing.md),
          SizedBox(
            width: double.infinity,
            child: AppButton(
              variant: AppButtonVariant.solid,
              color: AppButtonColor.success,
              size: AppButtonSize.lg,
              icon: const AppIcon(name: 'check'),
              text: l10n.choreDetailMarkDone,
              onPressed: widget.onMarkDone,
            ),
          ),
        ],
        if (widget.onSkip != null || widget.onRescheduleTomorrow != null) ...[
          const SizedBox(height: MitlistSpacing.sm),
          Builder(
            builder: (context) {
              final skip = widget.onSkip == null
                  ? null
                  : AppButton(
                      variant: AppButtonVariant.outline,
                      color: AppButtonColor.neutral,
                      size: AppButtonSize.md,
                      text: l10n.commonSkip,
                      onPressed: _handleSkip,
                    );
              final tomorrow = widget.onRescheduleTomorrow == null
                  ? null
                  : AppButton(
                      variant: AppButtonVariant.outline,
                      color: AppButtonColor.neutral,
                      size: AppButtonSize.md,
                      text: l10n.choreDetailMoveToTomorrow,
                      onPressed: widget.onRescheduleTomorrow,
                    );
              if (skip != null && tomorrow != null) {
                // Equal heights when one label wraps; stacked at large text.
                return AppButtonPair(secondary: skip, primary: tomorrow);
              }
              return SizedBox(width: double.infinity, child: skip ?? tomorrow);
            },
          ),
        ],
        const SizedBox(height: MitlistSpacing.md),
        AppCard(
          variant: AppCardVariant.outlined,
          padding: AppCardPadding.md,
          child: Column(
            children: [
              if (widget.assignee.isNotEmpty) ...[
                _DetailRow(
                    label: l10n.choreDetailAssignee, value: widget.assignee),
                const AppDivider(),
              ],
              if (widget.nextAssignee != null &&
                  widget.nextAssignee!.isNotEmpty) ...[
                _DetailRow(
                  label: l10n.choreDetailNextUp,
                  value: widget.nextAssignee!,
                ),
                const AppDivider(),
              ],
              if (widget.frequencyLabel != null &&
                  widget.frequencyLabel!.isNotEmpty) ...[
                _DetailRow(
                  label: l10n.choreDetailRhythm,
                  value: widget.frequencyLabel!,
                ),
                const AppDivider(),
              ],
              if (widget.zone != null && widget.zone!.isNotEmpty) ...[
                _DetailRow(label: l10n.choreDetailZone, value: widget.zone!),
                const AppDivider(),
              ],
              _DetailRow(
                label: l10n.choreDetailDue,
                value: _dateLabel(widget.dueDate),
              ),
              if (_trackedCount != null) ...[
                const AppDivider(),
                _DetailRow(
                    label: l10n.choreDetailTracked,
                    value: _trackedCount.toString()),
              ],
              if (_lastTrackedAt != null) ...[
                const AppDivider(),
                _DetailRow(
                  label: l10n.choreDetailLastDone,
                  value: _dateLabel(_lastTrackedAt!),
                ),
              ],
              if (_lastDoneByLabel != null && _lastDoneByLabel!.isNotEmpty) ...[
                const AppDivider(),
                _DetailRow(
                    label: l10n.choreDetailLastBy, value: _lastDoneByLabel!),
              ],
              if (_averageFrequencyHours != null) ...[
                const AppDivider(),
                _DetailRow(
                  label: l10n.choreDetailAverage,
                  value: _formatAverageFrequency(l10n, _averageFrequencyHours!),
                ),
              ],
            ],
          ),
        ),
        if (_subtasks.isNotEmpty || widget.onAddSubtask != null) ...[
          const SizedBox(height: MitlistSpacing.lg),
          Semantics(
            header: true,
            child: Text(l10n.choreDetailSubtasks, style: textTheme.titleMedium),
          ),
          const SizedBox(height: MitlistSpacing.sm),
          ..._subtasks.map((subtask) => _SubtaskRow(
                subtask: subtask,
                onToggle: () => _handleToggleSubtask(subtask.id),
                onDelete: widget.onDeleteSubtask != null
                    ? () => _handleDeleteSubtask(subtask.id)
                    : null,
              )),
          if (_showAddSubtask) ...[
            const SizedBox(height: MitlistSpacing.sm),
            AppInput(
              hint: l10n.choreDetailNewSubtask,
              controller: _subtaskController,
              onSubmitted: (_) => _handleAddSubtask(),
            ),
          ],
          if (widget.onAddSubtask != null) ...[
            const SizedBox(height: MitlistSpacing.sm),
            AppButton(
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.primary,
              text: _showAddSubtask
                  ? (_isSavingSubtask ? l10n.commonSaving : l10n.commonSave)
                  : l10n.commonAdd,
              isLoading: _isSavingSubtask,
              icon: const AppIcon(name: 'plus'),
              onPressed: _isSavingSubtask ? null : _handleAddSubtask,
            ),
          ],
        ],
        if (widget.supplies.isNotEmpty ||
            widget.onAddSuppliesToList != null) ...[
          const SizedBox(height: MitlistSpacing.lg),
          Semantics(
            header: true,
            child: Text(l10n.choreDetailSupplies, style: textTheme.titleMedium),
          ),
          const SizedBox(height: MitlistSpacing.sm),
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              ...widget.supplies.map((s) => AppChip(
                    label: s,
                    selected: true,
                  )),
            ],
          ),
          if (widget.onAddSuppliesToList != null) ...[
            const SizedBox(height: MitlistSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                variant: AppButtonVariant.outline,
                color: AppButtonColor.primary,
                size: AppButtonSize.md,
                text: l10n.choreDetailAddSuppliesToList,
                onPressed: widget.onAddSuppliesToList,
              ),
            ),
          ],
        ],
        if (widget.onUndo != null ||
            widget.onEdit != null ||
            widget.onDelete != null) ...[
          const SizedBox(height: MitlistSpacing.lg),
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              if (widget.onUndo != null)
                AppButton(
                  variant: AppButtonVariant.ghost,
                  color: AppButtonColor.neutral,
                  size: AppButtonSize.md,
                  text: l10n.choreDetailUndoLast,
                  onPressed: widget.onUndo,
                ),
              if (widget.onEdit != null)
                AppButton(
                  variant: AppButtonVariant.ghost,
                  color: AppButtonColor.neutral,
                  size: AppButtonSize.md,
                  text: l10n.choreEditTitle,
                  icon: const AppIcon(name: 'pencil'),
                  onPressed: widget.onEdit,
                ),
            ],
          ),
          if (widget.onDelete != null) ...[
            const SizedBox(height: MitlistSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                variant: AppButtonVariant.ghost,
                color: AppButtonColor.error,
                size: AppButtonSize.lg,
                text: _isDeleting
                    ? l10n.commonDeleting
                    : l10n.choreDetailDeleteTitleDialog,
                isLoading: _isDeleting,
                onPressed: _isDeleting
                    ? null
                    : () async {
                        final confirmed = await showAppDialog<bool>(
                          context: context,
                          title: l10n.choreDetailDeleteTitleDialog,
                          body: Text(l10n.choreDetailDeleteBody),
                          actions: [
                            AppButton(
                              text: l10n.commonCancel,
                              variant: AppButtonVariant.outline,
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true)
                                      .pop(false),
                            ),
                            AppButton(
                              text: l10n.commonDelete,
                              color: AppButtonColor.error,
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true)
                                      .pop(true),
                            ),
                          ],
                        );
                        if (confirmed == true && mounted) {
                          setState(() => _isDeleting = true);
                          widget.onDelete?.call();
                        }
                      },
              ),
            ),
          ],
        ],
      ],
    );
  }

  /// "Every 3.5 days", in the reader's words and number format.
  String _formatAverageFrequency(AppLocalizations l10n, double hours) {
    double rounded(double v) =>
        v >= 10 ? v.roundToDouble() : (v * 10).round() / 10;
    if (hours < 24) {
      return l10n.choreEveryHours(hours.round().clamp(1, 23));
    }
    final days = hours / 24;
    if (days < 14) return l10n.choreEveryDays(rounded(days));
    return l10n.choreEveryWeeks(rounded(days / 7));
  }
}

/// "Dec 13", with the year only when it is not this year.
String _dateLabel(DateTime date) => date.year == DateTime.now().year
    ? DateFormat.MMMd().format(date)
    : DateFormat.yMMMd().format(date);

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      // A long value (a zone's name, large text) takes the next line.
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: MitlistSpacing.md,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: MitlistTypography.figure(
                  color: Theme.of(context).colorScheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubtaskRow extends StatelessWidget {
  const _SubtaskRow({
    required this.subtask,
    required this.onToggle,
    this.onDelete,
  });

  final ChoreSubtask subtask;
  final VoidCallback onToggle;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
      child: Row(
        children: [
          AnimatedCheckToggle(
            value: subtask.completed,
            onChanged: (_) => onToggle(),
            semanticLabelOn: l10n.choreDetailSubtaskMarkNotDone,
            semanticLabelOff: l10n.choreDetailSubtaskMarkDone,
          ),
          Expanded(
            child: Text(
              subtask.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    decoration:
                        subtask.completed ? TextDecoration.lineThrough : null,
                    color: subtask.completed
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(context).colorScheme.onSurface,
                  ),
            ),
          ),
          if (onDelete != null)
            IconButton(
              icon: const AppIcon(name: 'xMark', size: 20),
              tooltip: l10n.choreDetailDeleteSubtask,
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}
