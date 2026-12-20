import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/spacing.dart';
import '../utils/format_currency.dart';
import '../theme/theme.dart';
import '../widgets/app_button.dart';
import '../widgets/mitlist_app_bar.dart';
import 'catalogue.dart';
import 'ink.dart';
import 'moment.dart';
import 'moment_director.dart';
import 'pieces/closing_line.dart';
import 'pieces/ink_arrival.dart';
import 'pieces/ink_check.dart';
import 'pieces/ink_flow.dart';
import 'pieces/ink_strike_text.dart';
import 'pieces/rolling_figure.dart';
import 'pieces/settle_move.dart';

// A developer's page, in debug builds only (/you/moments): its words are
// not translated.
const _kTitle = 'Moments';
const _kReduced = 'Reduced motion';
const _kDark = 'Dark';
const _kReplay = 'Play again';
const _kTempi = {'Slow': 0.35, 'Normal': 1.0, 'Sprint': 2.5};

/// Plays every piece and moment of plan 072 at normal, slow and sprint
/// tempo, with and without reduced motion, light and dark, to tune them by
/// eye and hand (haptics play through the director as in the app).
class MomentsPage extends ConsumerStatefulWidget {
  const MomentsPage({super.key});

  @override
  ConsumerState<MomentsPage> createState() => _MomentsPageState();
}

class _MomentsPageState extends ConsumerState<MomentsPage> {
  double _speed = 1;
  bool _reduced = false;
  bool _dark = false;
  bool _on = false;
  int _run = 0;
  int _figure = 1240;

  void _replay() => setState(() {
        _on = !_on;
        _run++;
        _figure += 365;
      });

  @override
  Widget build(BuildContext context) {
    final base = _dark ? MitlistTheme.dark : MitlistTheme.light;
    return Theme(
      data: base,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: _reduced),
        child: Builder(builder: _page),
      ),
    );
  }

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final me = InkHand.of('moments-me');
    final sam = InkHand.of('moments-sam');
    final roster = const ['moments-me', 'moments-sam'];
    final myInk = InkColor.of('moments-me', theme.brightness,
        roster: roster, surface: scheme.surface);
    final samInk = InkColor.of('moments-sam', theme.brightness,
        roster: roster, surface: scheme.surface);
    final director = ref.read(momentDirectorProvider);
    final body = theme.textTheme.bodyLarge ?? const TextStyle();
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: MitlistAppBar(
        title: const Text(_kTitle),
        showStandardActions: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        children: [
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final MapEntry(key: name, value: speed) in _kTempi.entries)
                ChoiceChip(
                  label: Text(name),
                  selected: _speed == speed,
                  onSelected: (_) => setState(() => _speed = speed),
                ),
              FilterChip(
                label: const Text(_kReduced),
                selected: _reduced,
                onSelected: (v) => setState(() => _reduced = v),
              ),
              FilterChip(
                label: const Text(_kDark),
                selected: _dark,
                onSelected: (v) => setState(() => _dark = v),
              ),
              AppButton(
                text: _kReplay,
                variant: AppButtonVariant.outline,
                size: AppButtonSize.sm,
                onPressed: _replay,
              ),
            ],
          ),
          const SizedBox(height: MitlistSpacing.lg),
          _Row(
            label: 'InkCheck + InkStrikeText',
            child: Row(children: [
              InkCheck(
                key: ValueKey('check-$_run'),
                value: _on,
                hand: me,
                ink: myInk,
                speed: _speed,
                onChanged: (v) => setState(() => _on = v),
              ),
              Expanded(
                child: InkStrikeText(
                  text: 'Oat milk',
                  struck: _on,
                  style: body,
                  hand: me,
                  ink: myInk,
                  color: scheme.onSurface,
                  struckColor: scheme.onSurfaceVariant,
                  speed: _speed,
                ),
              ),
            ]),
          ),
          _Row(
            label: 'InkArrival (a housemate)',
            child: InkArrival(
              key: ValueKey('arrival-$_run'),
              name: 'Sam',
              ink: samInk,
              show: _on,
              child: Row(children: [
                InkCheck(
                  value: _on,
                  hand: sam,
                  ink: samInk,
                  own: false,
                  speed: _speed,
                ),
                Text('Bread', style: body),
              ]),
            ),
          ),
          _Row(
            label: 'SettleMove',
            child: SettleMove(
              key: ValueKey('settle-$_run'),
              speed: _speed,
              child: Text('Tomatoes', style: body),
            ),
          ),
          _Row(
            label: 'RollingFigure',
            child: RollingFigure(
              text: formatCurrency(_figure, 'EUR'),
              style: theme.textTheme.headlineSmall ?? body,
              speed: _speed,
            ),
          ),
          _Row(
            label: 'ClosingLine',
            child: ClosingLine(
              key: ValueKey('closing-$_run'),
              hand: me,
              ink: myInk,
              text: 'All 14 done, between you and Sam.',
              speed: _speed,
            ),
          ),
          _Row(
            label: 'InkFlow',
            child: InkFlow(inkA: myInk, inkB: samInk, met: _on),
          ),
          const SizedBox(height: MitlistSpacing.lg),
          for (final moment in momentSamples)
            ListTile(
              title: Text(moment.kind),
              subtitle: Text(
                '${moment.tier.name} · ${momentCardFor(moment.kind)?.what ?? ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => director.play(moment, reduceMotion: _reduced),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: MitlistSpacing.sm),
          child,
        ],
      ),
    );
  }
}
