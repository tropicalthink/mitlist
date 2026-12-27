import 'package:flutter/material.dart';

import '../theme/animations.dart';

/// One row of [MovingRows]: [id] says it is the same one after a change.
typedef MovingRow = ({String id, Widget Function() build});

/// The rows of a page that changes while it is looked at: one that comes
/// makes its room, one that goes closes it, and what stands below follows
/// instead of jumping. Only rows in sight are built.
class MovingRows extends StatefulWidget {
  const MovingRows({super.key, required this.view, required this.rows});

  /// What the rows are a view of: with another one they are simply there.
  final Object view;
  final List<MovingRow> rows;

  @override
  State<MovingRows> createState() => _MovingRowsState();
}

class _MovingRowsState extends State<MovingRows> {
  /// More than these at once is another page, not a change.
  static const _most = 12;

  /// Every row in its place, the ones that are leaving still among them.
  late List<MovingRow> _rows = widget.rows;
  final _coming = <String>{};
  final _going = <String>{};

  @override
  void didUpdateWidget(MovingRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    _coming.clear();
    final ids = {for (final row in widget.rows) row.id};
    final before = [for (final row in _rows) row.id];
    final known = {...before}..removeAll(_going);
    final fresh = ids.difference(known);
    final gone = known.difference(ids);
    if (oldWidget.view != widget.view ||
        !MitlistAnimations.enabled(context) ||
        fresh.length + gone.length > _most) {
      _going.clear();
      _rows = widget.rows;
      return;
    }
    _coming.addAll(fresh);
    _going
      ..addAll(gone)
      ..removeAll(ids);
    final rows = [...widget.rows];
    for (final (i, row) in _rows.indexed) {
      if (!_going.contains(row.id)) continue;
      // After the row it stood under.
      var at = 0;
      for (var above = i - 1; above >= 0; above--) {
        final there = rows.indexWhere((r) => r.id == before[above]);
        if (there < 0) continue;
        at = there + 1;
        break;
      }
      rows.insert(at, row);
    }
    _rows = rows;
  }

  void _gone(String id) {
    if (!mounted || !_going.remove(id)) return;
    setState(() => _rows = [
          for (final row in _rows)
            if (row.id != id) row,
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final index = {for (final (i, row) in _rows.indexed) row.id: i};
    return SliverList.builder(
      itemCount: _rows.length,
      addAutomaticKeepAlives: false,
      findChildIndexCallback: (key) =>
          key is ValueKey<String> ? index[key.value] : null,
      itemBuilder: (context, i) {
        final row = _rows[i];
        return _Room(
          key: ValueKey(row.id),
          comes: _coming.contains(row.id),
          goes: _going.contains(row.id),
          onGone: () => _gone(row.id),
          child: row.build(),
        );
      },
    );
  }
}

/// The room of one row, opening and closing.
class _Room extends StatefulWidget {
  const _Room({
    super.key,
    required this.comes,
    required this.goes,
    required this.onGone,
    required this.child,
  });

  final bool comes;
  final bool goes;
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: MitlistAnimations.medium,
    reverseDuration: MitlistAnimations.fast,
    // One that leaves out of sight has left once it comes into it.
    value: widget.comes || widget.goes ? 0 : 1,
  );
  late final _room = CurvedAnimation(
    parent: _open,
    curve: MitlistAnimations.easeEnter,
    reverseCurve: MitlistAnimations.easeExit,
  );

  @override
  void initState() {
    super.initState();
    _open.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && widget.goes) widget.onGone();
    });
    if (widget.goes) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.goes) widget.onGone();
      });
    } else if (widget.comes) {
      _open.forward();
    }
  }

  @override
  void didUpdateWidget(_Room oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.goes == widget.goes) return;
    widget.goes ? _open.reverse() : _open.forward();
  }

  @override
  void dispose() {
    _room.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: widget.goes,
        child: ExcludeSemantics(
          excluding: widget.goes,
          child: AnimatedBuilder(
            animation: _room,
            builder: (context, child) => ClipRect(
              // Nothing is cut off a row at rest, its focus ring neither.
              clipBehavior: _open.isCompleted ? Clip.none : Clip.hardEdge,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                heightFactor: _room.value,
                child: Opacity(opacity: _room.value, child: child),
              ),
            ),
            child: SizedBox(width: double.infinity, child: widget.child),
          ),
        ),
      );
}
