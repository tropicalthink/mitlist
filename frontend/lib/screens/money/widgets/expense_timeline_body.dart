import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliverList;
import 'package:intl/intl.dart' show DateFormat;
import '../../../widgets/app_tap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/outbox_provider.dart';
import '../../../services/background_uploads.dart';
import '../../../theme/spacing.dart';
import '../../../theme/theme.dart' show MitlistTones;
import '../../../theme/typography.dart';
import '../../../utils/calendar_days.dart';
import '../../../widgets/app_divider.dart';
import '../../../widgets/alert.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/list_entrance.dart';
import '../../../widgets/member_badge.dart';
import '../../../utils/member_names.dart';
import '../../../widgets/spinner.dart';
import '../expense_format.dart';
import '../expenses_controller.dart';
import '../../../widgets/app_refresh.dart';

/// The Timeline tab: a flat list of expense rows under sticky month headers,
/// with pull-to-refresh and infinite scroll (via [controller]).
///
/// One lazy list holds every month's header and rows, so a frame costs the
/// rows on screen however many the household has. The sticky header is drawn
/// over the list: it shows the month whose header has scrolled past the top,
/// and the next month's header pushes it away.
class ExpenseTimelineBody extends StatefulWidget {
  final List<ExpenseGroupDisplay> groups;
  final ScrollController controller;
  final bool isLoadingMore;
  final bool hasPageError;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddExpense;
  final ValueChanged<ExpenseDisplay> onOpenExpense;

  /// Opens what a month's money went to; the headers are the way there.
  final ValueChanged<DateTime>? onOpenMonth;

  /// Older expenses are still to be read: the last month says no total.
  final bool hasMore;

  /// Initials per payer id and the household's member ids, for the payer
  /// badges' colours.
  final Map<String, String> initials;
  final Iterable<String> roster;

  /// The members are being read for the first time: the badges keep their
  /// room, without a colour or letters that would change a moment later.
  final bool badgesPending;

  /// Payers who no longer live there: their colour stays, faded (plan 072).
  final Set<String> former;

  const ExpenseTimelineBody({
    super.key,
    required this.groups,
    required this.controller,
    required this.isLoadingMore,
    required this.hasPageError,
    required this.onRefresh,
    required this.onAddExpense,
    required this.onOpenExpense,
    this.onOpenMonth,
    this.hasMore = false,
    this.initials = const {},
    this.roster = const [],
    this.badgesPending = false,
    this.former = const {},
    this.header = const [],
    this.intro,
  });

  /// Quiet rows above the months ("Repeating"), each opening its own page.
  final List<Widget> header;

  /// The tab's first-visit line (D-79): before the first expense it takes the
  /// empty state's place, since both would say the same thing.
  final Widget? intro;

  @override
  State<ExpenseTimelineBody> createState() => _ExpenseTimelineBodyState();
}

/// What the sticky header shows: the month [group] (none at rest), moved up
/// by [push] while the next month's header pushes it out.
typedef _Sticky = ({int? group, double push});

class _ExpenseTimelineBodyState extends State<ExpenseTimelineBody> {
  final _listKey = GlobalKey();

  /// Where each month's header stands in the list; its rows come after it.
  List<int> _starts = const [];

  final _sticky = ValueNotifier<_Sticky>((group: null, push: 0));

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_placeSticky);
  }

  @override
  void didUpdateWidget(ExpenseTimelineBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_placeSticky);
      widget.controller.addListener(_placeSticky);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeSticky());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_placeSticky);
    _sticky.dispose();
    super.dispose();
  }

  double _headerHeight(BuildContext context) => math.max(
        MitlistSpacing.space12,
        // Grows with the text so a large font never clips the month.
        MediaQuery.textScalerOf(context).scale(20) + MitlistSpacing.md,
      );

  /// Finds the month at the top edge from the rows built right now, however
  /// long that month is.
  void _placeSticky() {
    if (!mounted) return;
    final list = _listKey.currentContext?.findRenderObject();
    if (list is! RenderSliverList || !list.attached || _starts.isEmpty) return;
    final top =
        widget.controller.offset - list.constraints.precedingScrollExtent;
    if (top <= 0) {
      _sticky.value = (group: null, push: 0);
      return;
    }
    int? group;
    var push = 0.0;
    for (var row = list.firstChild; row != null; row = list.childAfter(row)) {
      final at = list.childScrollOffset(row) ?? 0;
      final index = list.indexOf(row);
      if (group == null) {
        if (at + row.size.height > top) group = _lastAtOrBefore(_starts, index);
      } else if (group + 1 < _starts.length && index == _starts[group + 1]) {
        push = math.min(0.0, at - top - row.size.height);
        break;
      }
    }
    if (group == null) {
      // Jumped past what is built: once the rows there are.
      WidgetsBinding.instance.addPostFrameCallback((_) => _placeSticky());
      return;
    }
    _sticky.value = (group: group, push: push);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groups = widget.groups;
    if (groups.isEmpty && widget.intro != null) {
      return AppRefresh(
        onRefresh: widget.onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [widget.intro!],
        ),
      );
    }
    if (groups.isEmpty) {
      return ExpenseNoExpensesBody(
        onRefresh: widget.onRefresh,
        onAddExpense: widget.onAddExpense,
      );
    }

    final starts = _starts = <int>[];
    var count = 0;
    for (final group in groups) {
      starts.add(count);
      count += 1 + group.expenses.length;
    }
    final headerHeight = _headerHeight(context);

    // Large text needs the whole width for the words: the amounts go under
    // them, in every row.
    final stacked = MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    final day = DateFormat.MMMd(l10n.localeName);
    final today = DateTime.now();
    _MonthHeader header(int g) => _MonthHeader(
          month: groups[g],
          height: headerHeight,
          showsTotal: g < groups.length - 1 || !widget.hasMore,
          onOpen: widget.onOpenMonth,
        );
    {
      return AppRefresh(
        onRefresh: widget.onRefresh,
        child: Stack(
          children: [
            CustomScrollView(
              controller: widget.controller,
              slivers: [
                if (widget.header.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [...widget.header, const AppDivider()],
                    ),
                  ),
                SliverList(
                  key: _listKey,
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final g = _lastAtOrBefore(starts, index);
                    final row = index - starts[g] - 1;
                    if (row < 0) return header(g);
                    final expense = groups[g].expenses[row];
                    return ListEntrance(
                      index: row,
                      child: _ExpenseRow(
                        expense: expense,
                        day: switch (daysBetween(expense.date, today)) {
                          0 => l10n.expenseToday,
                          1 => l10n.expenseYesterday,
                          _ => day.format(expense.date),
                        },
                        initials: widget.initials[expense.payerId] ??
                            memberInitials(expense.payer),
                        roster: widget.roster,
                        badgePending: widget.badgesPending,
                        faded: widget.former.contains(expense.payerId),
                        onTap: () => widget.onOpenExpense(expense),
                        stacked: stacked,
                      ),
                    );
                  }, childCount: count),
                ),
                if (widget.isLoadingMore || widget.hasPageError)
                  SliverPadding(
                    padding: const EdgeInsets.all(MitlistSpacing.md),
                    sliver: SliverToBoxAdapter(
                      child: widget.hasPageError
                          ? AppAlert(
                              type: AppAlertType.error,
                              message: l10n.expenseLoadMoreError,
                            )
                          : Center(
                              child: AppSpinner(size: AppSpinnerSize.sm),
                            ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(height: MitlistSpacing.fabClearance),
                ),
              ],
            ),
            ValueListenableBuilder<_Sticky>(
              valueListenable: _sticky,
              builder: (context, sticky, _) {
                final group = sticky.group;
                if (group == null || group >= groups.length) {
                  return const SizedBox.shrink();
                }
                return Positioned(
                  top: sticky.push,
                  left: 0,
                  right: 0,
                  // The same words are in the list's own header for screen
                  // readers.
                  child: ExcludeSemantics(
                    child: header(group),
                  ),
                );
              },
            ),
          ],
        ),
      );
    }
  }

  /// The largest i with starts[i] <= index (starts ascending).
  static int _lastAtOrBefore(List<int> starts, int index) {
    var low = 0;
    var high = starts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (starts[mid] <= index) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }
}

/// A month and what it came to; a press opens what the money went to.
class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.month,
    required this.height,
    required this.showsTotal,
    required this.onOpen,
  });

  final ExpenseGroupDisplay month;
  final double height;
  final bool showsTotal;
  final ValueChanged<DateTime>? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final open = onOpen;
    final row = Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      child: Row(
        children: [
          Expanded(
            // The header has one height: at large text the month is written
            // smaller beside its sum, not cut.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(month.label, style: theme.textTheme.titleMedium),
            ),
          ),
          if (showsTotal) ...[
            const SizedBox(width: MitlistSpacing.sm),
            Text(
              month.total,
              maxLines: 1,
              style: MitlistTypography.figure(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (open != null) ...[
            const SizedBox(width: MitlistSpacing.xs),
            AppIcon(
              name: 'chevronRight',
              size: MitlistSpacing.space5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    return Material(
      color: theme.colorScheme.surface,
      child: Semantics(
        header: true,
        child: open == null
            ? row
            : AppTap(ink: true, onTap: () => open(month.date), child: row),
      ),
    );
  }
}

/// One expense as a flat row: the payer's badge, what it was with its amount,
/// and under them when it was and who paid with the reader's share.
class _ExpenseRow extends ConsumerWidget {
  final ExpenseDisplay expense;

  /// "Yesterday", "23 Dec".
  final String day;
  final String initials;
  final Iterable<String> roster;
  final bool badgePending;
  final bool faded;
  final VoidCallback onTap;

  /// The amounts go under the words instead of beside them; the same for
  /// every row, so the column reads evenly.
  final bool stacked;

  const _ExpenseRow({
    required this.expense,
    required this.day,
    required this.initials,
    required this.roster,
    this.badgePending = false,
    this.faded = false,
    required this.onTap,
    required this.stacked,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final uploads = ref.watch(backgroundUploadsProvider);
    final receipt = uploads.of(expense.id).firstOrNull;
    // A change the server refused stays here until it is retried or
    // discarded; the row says so, as a list item does.
    final failedToSave = ref.watch(
        failedEntityIdsProvider.select((ids) => ids.contains(expense.id)));
    final share = _ShareLine.of(context, expense);
    final amountWords =
        formatExpenseCurrency(expense.amount, currency: expense.currency);
    final convertedWords = !expense.isConverted
        ? null
        : l10n.expenseConvertedAmount(formatExpenseCurrency(expense.baseAmount,
            currency: expense.baseCurrency));
    final label = [
      expense.description,
      amountWords,
      if (share != null) share.text,
      if (failedToSave)
        l10n.listItemFailedSave
      else
        expense.payerIsMe
            ? l10n.expenseRowYouPaid
            : l10n.expensePaidBy(expense.payer),
      day,
    ].join(', ');
    // Said once, in [label]; the receipt's retry is a control of its own.
    Widget quiet(Widget child) => ExcludeSemantics(child: child);

    final title = quiet(Text(
      expense.description,
      maxLines: stacked ? 4 : 2,
      overflow: TextOverflow.ellipsis,
      style: textTheme.titleSmall,
    ));
    // The day first: what is cut is the end of a long name.
    final under = quiet(Text(
      failedToSave ? l10n.listItemFailedSave : '$day · ${expense.payer}',
      maxLines: stacked ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: textTheme.bodySmall?.copyWith(
          color: failedToSave ? scheme.error : scheme.onSurfaceVariant),
    ));
    final amount = quiet(FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerEnd,
      child: Text(
        amountWords,
        maxLines: 1,
        style: MitlistTypography.figure(color: scheme.onSurface),
      ),
    ));
    final converted = convertedWords == null
        ? null
        : quiet(Text(
            convertedWords,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ));

    return AppTapAround(
      ink: true,
      onTap: onTap,
      child: Stack(
        children: [
          Positioned.fill(
            child: TapWords(
              label: label,
              child: const SizedBox.expand(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MitlistSpacing.md,
              vertical: MitlistSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (badgePending)
                  SizedBox.square(
                    dimension: MitlistSpacing.space10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        shape: BoxShape.circle,
                      ),
                    ),
                  )
                else
                  quiet(MemberBadge(
                    userId: expense.payerId,
                    initials: initials,
                    roster: roster,
                    size: MitlistSpacing.space10,
                    faded: faded,
                  )),
                const SizedBox(width: MitlistSpacing.space3),
                Expanded(
                  child: LayoutBuilder(builder: (context, room) {
                    // Words left, amounts right, which take what they need up
                    // to [most] of the row.
                    Widget line(Widget words, Widget? right, double most) =>
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: words),
                            if (right != null) ...[
                              const SizedBox(width: MitlistSpacing.sm),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                    maxWidth: room.maxWidth * most),
                                child: right,
                              ),
                            ],
                          ],
                        );
                    return Column(
                      crossAxisAlignment: stacked
                          ? CrossAxisAlignment.start
                          : CrossAxisAlignment.stretch,
                      children: [
                        if (stacked) ...[
                          title,
                          under,
                          amount,
                          if (converted != null) converted,
                          if (share != null) share,
                        ] else ...[
                          line(title, amount, 0.6),
                          if (converted != null)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: converted,
                            ),
                          line(under, share, 0.72),
                        ],
                        if (receipt != null)
                          _ReceiptUploadLine(
                            failed: receipt.failed,
                            onRetry: () => uploads.retry(receipt),
                          ),
                      ],
                    );
                  }),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "You owe €12" / "You lent €30" under a row's amount: the reader's side of
/// the expense, from the same split math as the balance. Nothing when they
/// are not involved, come out even, or the splits are not known yet.
class _ShareLine extends StatelessWidget {
  const _ShareLine._(this.text, this.owes);

  final String text;
  final bool owes;

  static _ShareLine? of(BuildContext context, ExpenseDisplay expense) {
    final net = expense.myNetMinor;
    if (net == null || net == 0) return null;
    final l10n = AppLocalizations.of(context)!;
    final amount = formatExpenseCurrency(net.abs() / 100.0,
        currency: expense.baseCurrency);
    return _ShareLine._(
      net < 0 ? l10n.expenseRowYouOwe(amount) : l10n.expenseRowYouLent(amount),
      net < 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      key: const ValueKey('expense-row-share'),
      textAlign: TextAlign.end,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: owes
            ? MitlistTones.of(context).primaryText
            : theme.colorScheme.tertiary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// A receipt still on its way to the server: uploading, or failed with a
/// retry.
class _ReceiptUploadLine extends StatelessWidget {
  const _ReceiptUploadLine({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: failed ? scheme.error : scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.space1),
      child: Row(
        children: [
          if (failed)
            Icon(Icons.error_outline, size: 16, color: scheme.error)
          else
            const AppSpinner(size: AppSpinnerSize.sm),
          const SizedBox(width: MitlistSpacing.xs),
          Flexible(
            child: Text(
              failed
                  ? l10n.expenseReceiptUploadFailed
                  : l10n.expenseReceiptUploading,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          if (failed) ...[
            const SizedBox(width: MitlistSpacing.xs),
            AppButton(
              text: l10n.commonRetry,
              variant: AppButtonVariant.ghost,
              size: AppButtonSize.sm,
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

/// "No expenses yet" with the single add-expense action. Shared by both Money
/// tabs: a household that has recorded nothing has nothing to settle either,
/// and should not be congratulated for being settled up.
class ExpenseNoExpensesBody extends StatelessWidget {
  const ExpenseNoExpensesBody({
    super.key,
    required this.onRefresh,
    required this.onAddExpense,
  });

  final Future<void> Function() onRefresh;
  final VoidCallback onAddExpense;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppRefresh(
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              // Both: a scroll view leaves width loose, and without a minimum
              // the empty state shrank to its text and sat against the left.
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight,
                minWidth: constraints.maxWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                child: AppEmptyState(
                  title: l10n.expenseNoExpensesTitle,
                  description: l10n.expenseNoExpensesDesc,
                  action: AppButton(
                    text: l10n.expenseAddFirstExpense,
                    onPressed: onAddExpense,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
