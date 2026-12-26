import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
import '../../theme/spacing.dart';
import '../animated_check_toggle.dart';
import '../app_button.dart';
import '../app_icon.dart';
import '../app_input.dart';
import '../quiet_action_row.dart';

/// The small steps of a chore: ticked, added and taken out in place. A
/// change is written on the device and sent like any other.
class ChoreSubtasks extends StatefulWidget {
  const ChoreSubtasks({
    super.key,
    required this.choreId,
    required this.subtasks,
    this.later,
    required this.onToggle,
    required this.onAdd,
    required this.onDelete,
  });

  final String choreId;
  final List<ChoreSubtask> subtasks;

  /// The server's, arriving after the saved ones. Ignored once the person
  /// has changed one here.
  final Future<List<ChoreSubtask>?>? later;
  final void Function(String subtaskId, bool completed) onToggle;

  /// Answers the new one's id, or null when it could not be added.
  final Future<String?> Function(String title) onAdd;
  final ValueChanged<String> onDelete;

  @override
  State<ChoreSubtasks> createState() => _ChoreSubtasksState();
}

class _ChoreSubtasksState extends State<ChoreSubtasks> {
  late List<ChoreSubtask> _subtasks = List.of(widget.subtasks);
  final _title = TextEditingController();
  bool _adding = false;
  bool _saving = false;
  bool _edited = false;

  @override
  void initState() {
    super.initState();
    widget.later?.then((subtasks) {
      if (!mounted || subtasks == null || _edited) return;
      setState(() => _subtasks = List.of(subtasks));
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _toggle(ChoreSubtask subtask) {
    _edited = true;
    final done = !subtask.completed;
    setState(() {
      _subtasks = [
        for (final s in _subtasks)
          s.id == subtask.id
              ? ChoreSubtask(
                  id: s.id,
                  choreId: s.choreId,
                  title: s.title,
                  completed: done,
                )
              : s,
      ];
    });
    widget.onToggle(subtask.id, done);
  }

  void _delete(ChoreSubtask subtask) {
    _edited = true;
    setState(() => _subtasks.removeWhere((s) => s.id == subtask.id));
    widget.onDelete(subtask.id);
  }

  Future<void> _add() async {
    _edited = true;
    if (!_adding) {
      setState(() => _adding = true);
      return;
    }
    final title = _title.text.trim();
    if (title.isEmpty || _saving) return;
    setState(() => _saving = true);
    final id = await widget.onAdd(title);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (id == null) return;
      _subtasks.add(ChoreSubtask(
        id: id,
        choreId: widget.choreId,
        title: title,
      ));
      _title.clear();
      _adding = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Most chores have none: then there is only the way to add one.
        if (_subtasks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.lg),
            child: Semantics(
              header: true,
              child: Text(
                l10n.choreDetailSubtasks,
                style: theme.textTheme.titleSmall,
              ),
            ),
          ),
        for (final subtask in _subtasks)
          Row(
            children: [
              AnimatedCheckToggle(
                value: subtask.completed,
                onChanged: (_) => _toggle(subtask),
                semanticLabelOn: l10n.choreDetailSubtaskMarkNotDone,
                semanticLabelOff: l10n.choreDetailSubtaskMarkDone,
              ),
              Expanded(
                child: Text(
                  subtask.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    decoration:
                        subtask.completed ? TextDecoration.lineThrough : null,
                    color: subtask.completed
                        ? theme.colorScheme.onSurfaceVariant
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
              IconButton(
                icon: const AppIcon(name: 'xMark', size: 20),
                tooltip: l10n.choreDetailDeleteSubtask,
                onPressed: () => _delete(subtask),
              ),
            ],
          ),
        if (_adding)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
            child: AppInput(
              hint: l10n.choreDetailNewSubtask,
              controller: _title,
              onSubmitted: (_) => _add(),
            ),
          ),
        if (_adding)
          AppButton(
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            text: _saving ? l10n.commonSaving : l10n.commonSave,
            isLoading: _saving,
            onPressed: _saving ? null : _add,
          )
        else
          QuietActionRow(
            icon: 'plus',
            text: l10n.choreDetailNewSubtask,
            onTap: _add,
          ),
      ],
    );
  }
}
