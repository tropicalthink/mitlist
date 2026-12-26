import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Intl;
import '../../../widgets/app_tap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/outbox_provider.dart';
import '../../../services/background_uploads.dart';
import '../../../theme/spacing.dart';
import '../../../theme/theme.dart' show MitlistTones;
import '../../../theme/typography.dart';
import '../../../utils/expense_categories.dart';
import '../../../widgets/app_divider.dart';
import '../../../widgets/alert.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/empty_state.dart';
import '../../../widgets/list_entrance.dart';
import '../../../widgets/member_badge.dart';
import '../../../utils/hub_helpers.dart' show avatarInitials;
import '../../../widgets/spinner.dart';
import '../expense_format.dart';
import '../expenses_controller.dart';

/// The Timeline tab: a flat list of expense rows under sticky day headers, with
/// pull-to-refresh and infinite scroll (via [controller]).
///
/// One lazy list holds every day's header and rows, so a frame costs the rows
/// on screen however many days the household has (two years of history used
/// to be a sliver per day, all laid out on every scroll frame). The sticky
/// header is drawn over the list: it shows the day whose header has scrolled
/// past the top, and the next day's header pushes it away.
class ExpenseTimelineBody extends StatefulWidget {
  final List<ExpenseGroupDisplay> groups;
  final ScrollController controller;
  final bool isLoadingMore;
  final bool hasPageError;
  final Future<void> Function() onRefresh;
  final VoidCallback onAddExpense;
  final ValueChanged<ExpenseDisplay> onOpenExpense;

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
    this.initials = const {},
    this.roster = const [],
    this.badgesPending = false,
    this.former = const {},
    this.header = const [],
    this.intro,
  });

  /// Quiet rows above the days ("Spent this month", "Repeating"), each
  /// opening its own page.
  final List<Widget> header;

  /// The tab's first-visit line (D-79): before the first expense it takes the
  /// empty state's place, since both would say the same thing.
  final Widget? intro;

  /// How many times the rows' words were laid out only to measure them.
  @visibleForTesting
  static int get rowsMeasured => _RowFit.measured;

  /// How wide the "You owe €12" line of [expense] is, and how wide the same
  /// line is with zeros for its figures: the timeline measures the second in
  /// place of the first.
  @visibleForTesting
  static ({double asWritten, double asMeasured})? shareLineWidths(
      BuildContext context, ExpenseDisplay expense) {
    final share = _ShareLine.of(context, expense);
    if (share == null) return null;
    return (
      asWritten: share.width(context),
      asMeasured: share.shape.width(context),
    );
  }

  @override
  State<ExpenseTimelineBody> createState() => _ExpenseTimelineBodyState();
}

/// What the sticky header shows: the day [group] (none at rest), moved up
/// by [push] while the next day's header pushes it out.
typedef _Sticky = ({int? group, double push});

class _ExpenseTimelineBodyState extends State<ExpenseTimelineBody> {
  final _viewportKey = GlobalKey();

  /// The day headers built right now (on screen or in the cache area).
  final Map<int, BuildContext> _headers = {};
  final _sticky = ValueNotifier<_Sticky>((group: null, push: 0));

  /// What the rows' words measured, so a build asks each kind of row once.
  final _fit = _RowFit();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_placeSticky);
    PaintingBinding.instance.systemFonts.addListener(_fit.forget);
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
    PaintingBinding.instance.systemFonts.removeListener(_fit.forget);
    _sticky.dispose();
    super.dispose();
  }

  double _headerHeight(BuildContext context) => math.max(
        MitlistSpacing.space10,
        // Grows with the text so a large font never clips the date.
        MediaQuery.textScalerOf(context).scale(20) + MitlistSpacing.md,
      );

  /// Finds the day whose header is above the top edge, from the headers
  /// built right now: a few per screen, whatever the history's length.
  void _placeSticky() {
    if (!mounted) return;
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.attached) return;
    final height = _headerHeight(context);
    int? above;
    double aboveTop = double.negativeInfinity;
    int? below;
    double belowTop = double.infinity;
    for (final MapEntry(key: group, value: header) in _headers.entries) {
      final box = header.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top < 0 && top > aboveTop) {
        above = group;
        aboveTop = top;
      } else if (top >= 0 && top < belowTop) {
        below = group;
        belowTop = top;
      }
    }
    // Deep in a long day, its own header may be past the built area: the day
    // is then the one before the first header below.
    above ??= below != null && below > 0 && widget.controller.offset > 0
        ? below - 1
        : null;
    final push = below != null && below == (above ?? -1) + 1
        ? math.min(0.0, belowTop - height)
        : 0.0;
    final next = (group: above, push: push);
    if (next != _sticky.value) _sticky.value = next;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groups = widget.groups;
    if (groups.isEmpty && widget.intro != null) {
      return RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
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

    // Header of day g at starts[g], its rows right after it.
    final starts = <int>[];
    var count = 0;
    for (final group in groups) {
      starts.add(count);
      count += 1 + group.expenses.length;
    }
    final headerHeight = _headerHeight(context);

    return LayoutBuilder(builder: (context, constraints) {
      // When any row needs the amounts under its words (German, large text),
      // every row takes that shape, so the column reads evenly.
      final rowWidth = constraints.maxWidth - 2 * MitlistSpacing.md;
      final stacked = _fit.anyNeedsStacking(
          context, groups.expand((g) => g.expenses), rowWidth);
      return RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: widget.onRefresh,
        child: Stack(
          children: [
            CustomScrollView(
              key: _viewportKey,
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
                  delegate: SliverChildBuilderDelegate((context, index) {
                    var g = _lastAtOrBefore(starts, index);
                    final group = groups[g];
                    final row = index - starts[g] - 1;
                    if (row < 0) {
                      return _DayHeaderMarker(
                        key: ValueKey('expense-day-$g'),
                        group: g,
                        headers: _headers,
                        onPlaced: _placeSticky,
                        child: _DayHeader(
                            label: group.label, height: headerHeight),
                      );
                    }
                    final expense = group.expenses[row];
                    return ListEntrance(
                      index: row,
                      child: _ExpenseRow(
                        expense: expense,
                        initials: widget.initials[expense.payerId] ??
                            avatarInitials(expense.payer),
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
                              child: AppSpinner(
                                size: AppSpinnerSize.sm,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child:
                      SizedBox(height: MitlistSpacing.fabClearanceOf(context)),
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
                    child: _DayHeader(
                        label: groups[group].label, height: headerHeight),
                  ),
                );
              },
            ),
          ],
        ),
      );
    });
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

/// A day's header in the list. It tells the timeline while it is built, so
/// the sticky header can be placed from the few built ones.
class _DayHeaderMarker extends StatefulWidget {
  const _DayHeaderMarker({
    super.key,
    required this.group,
    required this.headers,
    required this.onPlaced,
    required this.child,
  });

  final int group;
  final Map<int, BuildContext> headers;
  final VoidCallback onPlaced;
  final Widget child;

  @override
  State<_DayHeaderMarker> createState() => _DayHeaderMarkerState();
}

class _DayHeaderMarkerState extends State<_DayHeaderMarker> {
  @override
  void initState() {
    super.initState();
    widget.headers[widget.group] = context;
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onPlaced());
  }

  @override
  void didUpdateWidget(_DayHeaderMarker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.group != widget.group) {
      if (identical(oldWidget.headers[oldWidget.group], context)) {
        oldWidget.headers.remove(oldWidget.group);
      }
      widget.headers[widget.group] = context;
    }
  }

  @override
  void dispose() {
    if (identical(widget.headers[widget.group], context)) {
      widget.headers.remove(widget.group);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.label, required this.height});

  final String label;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      alignment: Alignment.centerLeft,
      child: Semantics(
        header: true,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

/// One expense as a flat row: payer initials, description, who paid and
/// the category, and the amount.
class _ExpenseRow extends ConsumerWidget {
  final ExpenseDisplay expense;
  final String initials;
  final Iterable<String> roster;
  final bool badgePending;
  final bool faded;
  final VoidCallback onTap;

  /// The amounts go under the words instead of beside them; decided for
  /// the whole list ([_RowFit.anyNeedsStacking]), so every row has the same
  /// shape.
  final bool stacked;

  const _ExpenseRow({
    required this.expense,
    required this.initials,
    required this.roster,
    this.badgePending = false,
    this.faded = false,
    required this.onTap,
    required this.stacked,
  });

  /// The amount side takes at most this share of a row.
  static const _amountShare = 0.4;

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
    const amountFigures = [FontFeature.tabularFigures()];
    final share = _ShareLine.of(context, expense);
    final categoryIcon = expenseCategoryIcon(expense.category);
    final paidBy = expense.payerIsMe
        ? l10n.expenseRowYouPaid
        : l10n.expensePaidBy(expense.payer);
    final label = [
      expense.description,
      formatExpenseCurrency(expense.amount, currency: expense.currency),
      if (share != null) share.text,
      if (failedToSave) l10n.listItemFailedSave else paidBy,
      if (isNamedExpenseCategory(expense.category))
        expenseCategoryLabel(l10n, expense.category),
    ].join(', ');
    // Said once, in [label]; the receipt's retry is a control of its own.
    Widget quiet(Widget child) => ExcludeSemantics(child: child);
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
            child: LayoutBuilder(builder: (context, constraints) {
              final rowWidth = constraints.maxWidth;
              final category = isNamedExpenseCategory(expense.category)
                  ? expenseCategoryLabel(l10n, expense.category)
                  : null;
              final secondaryStyle =
                  textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
              Widget amountSide(CrossAxisAlignment align) => quiet(Column(
                    crossAxisAlignment: align,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: Text(
                          formatExpenseCurrency(expense.amount,
                              currency: expense.currency),
                          maxLines: 1,
                          style: textTheme.titleSmall
                              ?.copyWith(fontFeatures: amountFigures),
                        ),
                      ),
                      if (expense.isConverted)
                        Text(
                          l10n.expenseConvertedAmount(formatExpenseCurrency(
                              expense.baseAmount,
                              currency: expense.baseCurrency)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: amountFigures,
                          ),
                        ),
                      if (share != null) share,
                    ],
                  ));
              final amountMax = rowWidth * _amountShare;
              return Row(
                crossAxisAlignment: stacked
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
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
                  const SizedBox(width: MitlistSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        quiet(Text(
                          expense.description,
                          maxLines: stacked ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall,
                        )),
                        if (failedToSave)
                          quiet(Text(
                            l10n.listItemFailedSave,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall
                                ?.copyWith(color: scheme.error),
                          ))
                        else
                          quiet(Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (categoryIcon != null) ...[
                                Icon(
                                  categoryIcon,
                                  key: const ValueKey(
                                      'expense-row-category-icon'),
                                  size: MitlistSpacing.space4,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: MitlistSpacing.xs),
                              ],
                              Flexible(
                                child: _PaidByLine(
                                  payer: paidBy,
                                  category: category,
                                  style: secondaryStyle,
                                ),
                              ),
                            ],
                          )),
                        if (receipt != null)
                          _ReceiptUploadLine(
                            failed: receipt.failed,
                            onRetry: () => uploads.retry(receipt),
                          ),
                        if (stacked) ...[
                          const SizedBox(height: MitlistSpacing.xs),
                          amountSide(CrossAxisAlignment.start),
                        ],
                      ],
                    ),
                  ),
                  if (!stacked) ...[
                    const SizedBox(width: MitlistSpacing.sm),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: amountMax),
                      child: amountSide(CrossAxisAlignment.end),
                    ),
                  ],
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

/// Whether a row's words fit beside its amounts, remembered. The timeline
/// asks every expense it holds on every build, and measuring the words of 800
/// of them anew took a tenth of a second each time; what a row measures
/// depends only on its category, the reader's share and the text setting.
class _RowFit {
  /// What every width here was measured in.
  Object? _setting;
  final _widths = <String, double>{};
  final _answers = <(String, int?, String, double), bool>{};
  final _fitsAnyShare = <(String, int, String, double), bool>{};

  /// How many times words were laid out to measure them (tests hold it).
  static int measured = 0;

  /// The fonts changed: nothing measured so far holds.
  void forget() {
    _widths.clear();
    _answers.clear();
    _fitsAnyShare.clear();
  }

  /// Whether any of [expenses] does not fit as words beside amounts in a row
  /// [rowWidth] wide (inside its padding): its category would not fit beside
  /// the amount side, or what the reader owes would not fit in it. The text
  /// setting is looked up once for all of them, not once for each.
  bool anyNeedsStacking(BuildContext context, Iterable<ExpenseDisplay> expenses,
      double rowWidth) {
    _settle(context);
    return expenses.any((e) => _answer(context, e, rowWidth));
  }

  /// Forgets what was measured in another text setting.
  void _settle(BuildContext context) {
    final setting = (
      MediaQuery.textScalerOf(context),
      Theme.of(context).textTheme.bodySmall,
      DefaultTextStyle.of(context).style,
      Directionality.of(context),
      Localizations.localeOf(context),
      Intl.getCurrentLocale(),
    );
    if (setting != _setting) {
      _setting = setting;
      forget();
    }
    if (_answers.length > 4000) _answers.clear();
  }

  bool _answer(BuildContext context, ExpenseDisplay expense, double rowWidth) {
    // Nobody's share is more than the whole expense, and a sum with as many
    // figures is as wide: where that fits, the share need not be worked out,
    // which for two years of expenses took most of Money's first frame.
    final figures = (expense.baseAmount.abs() * 100).round().toString().length;
    final fits = _fitsAnyShare[(
      expense.category,
      figures,
      expense.baseCurrency,
      rowWidth,
    )] ??= [-1, 1].every((side) => !_measure(context, expense, rowWidth,
        net: side * (math.pow(10, figures).toInt() - 1)));
    if (fits) return false;
    final net = expense.myNetMinor;
    return _answers[(
      expense.category,
      net,
      expense.baseCurrency,
      rowWidth,
    )] ??= _measure(context, expense, rowWidth, net: net);
  }

  bool _measure(BuildContext context, ExpenseDisplay expense, double rowWidth,
      {required int? net}) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final amountMax = rowWidth * _ExpenseRow._amountShare;
    final textWidth = rowWidth -
        MitlistSpacing.space10 -
        MitlistSpacing.md -
        MitlistSpacing.sm -
        amountMax -
        (expenseCategoryIcon(expense.category) == null
            ? 0
            : MitlistSpacing.space4 + MitlistSpacing.xs);
    if (isNamedExpenseCategory(expense.category)) {
      final label = expenseCategoryLabel(l10n, expense.category);
      final width = _widths['c$label'] ??=
          _count(() => _widthOf(context, label, textTheme.bodySmall));
      if (width > textWidth) return true;
    }
    final share =
        _ShareLine.saying(context, net, currency: expense.baseCurrency)?.shape;
    if (share == null) return false;
    final width =
        _widths['s${share.text}'] ??= _count(() => share.width(context));
    return width > amountMax;
  }

  static double _count(double Function() measure) {
    measured++;
    return measure();
  }
}

/// How wide [text] is in [style] at the reader's text size, on one line.
double _widthOf(BuildContext context, String text, TextStyle? style) =>
    _widthOfSpan(context, TextSpan(text: text, style: style));

double _widthOfSpan(BuildContext context, TextSpan span) {
  final painter = TextPainter(
    text: TextSpan(style: DefaultTextStyle.of(context).style, children: [span]),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// "Paid by Jonas · Groceries" under a row's description. When both do not
/// fit on one line (German at 360 dp, large text) the category gets a line of
/// its own, so it is never cut; the payer shortens first.
class _PaidByLine extends StatelessWidget {
  const _PaidByLine({required this.payer, this.category, this.style});

  final String payer;
  final String? category;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final category = this.category;
    Text line(String text) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
    if (category == null) return line(payer);
    final joined = '$payer · $category';
    return LayoutBuilder(builder: (context, constraints) {
      if (_widthOf(context, joined, style) <= constraints.maxWidth) {
        return line(joined);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [line(payer), line(category)],
      );
    });
  }
}

/// "You owe €12" / "You lent €30" under a row's amount: the reader's side of
/// the expense, from the same split math as the balance. Nothing when they
/// are not involved, come out even, or the splits are not known yet.
class _ShareLine extends StatelessWidget {
  const _ShareLine._(this.text, this.amount, this.owes);

  final String text;
  final String amount;
  final bool owes;

  static _ShareLine? of(BuildContext context, ExpenseDisplay expense) =>
      saying(context, expense.myNetMinor, currency: expense.baseCurrency);

  static _ShareLine? saying(BuildContext context, int? net,
      {required String currency}) {
    if (net == null || net == 0) return null;
    final l10n = AppLocalizations.of(context)!;
    final amount = formatExpenseCurrency(net.abs() / 100.0, currency: currency);
    final owes = net < 0;
    return _ShareLine._(
      owes ? l10n.expenseRowYouOwe(amount) : l10n.expenseRowYouLent(amount),
      amount,
      owes,
    );
  }

  TextSpan _span(BuildContext context) {
    final theme = Theme.of(context);
    final color = owes
        ? MitlistTones.of(context).primaryText
        : theme.colorScheme.tertiary;
    final style = theme.textTheme.bodySmall?.copyWith(color: color);
    final at = text.indexOf(amount);
    return TextSpan(
      style: style,
      children: at < 0
          ? [TextSpan(text: text)]
          : [
              TextSpan(text: text.substring(0, at)),
              MitlistTypography.moneySpan(
                amount,
                MitlistTypography.money(
                  color: color,
                  weight: FontWeight.w500,
                ).copyWith(fontSize: style?.fontSize),
              ),
              TextSpan(text: text.substring(at + amount.length)),
            ],
    );
  }

  /// How wide the line is on one line at the reader's text size.
  double width(BuildContext context) => _widthOfSpan(context, _span(context));

  static final _figure = RegExp('[0-9]');

  /// This line with every figure of its amount a zero. It is exactly as wide:
  /// the amount is set in the money face, whose figures all take one width,
  /// so lines that differ only in their figures are measured once.
  _ShareLine get shape {
    final at = text.indexOf(amount);
    if (at < 0) return this;
    final zeros = amount.replaceAll(_figure, '0');
    return _ShareLine._(
        text.replaceRange(at, at + amount.length, zeros), zeros, owes);
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      key: const ValueKey('expense-row-share'),
      _span(context),
      textAlign: TextAlign.end,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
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
            AppSpinner(size: AppSpinnerSize.sm, color: scheme.primary),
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
    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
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
