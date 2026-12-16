import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:motor/motor.dart';

import '../../core/motion/motion_scheme_provider.dart';
import '../../core/motion/shape_morph.dart';
import '../../core/router/app_router.dart';
import '../../core/settings/app_settings_provider.dart';
import '../../core/theme/app_surfaces.dart';
import '../../core/widgets/soul_illustration.dart';
import '../../data/repositories/providers.dart';
import '../../domain/deep_link_parser.dart';
import '../../l10n/generated/app_localizations.dart';
import '../habits/habit_icons.dart';
import '../habits/templates.dart';

/// A lightweight first-run flow: what the app is, a few starter habits, and
/// a hand-off to Today. Everything is optional and can be changed later.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _StarterHabit {
  const _StarterHabit(this.key, this.iconKey, this.color);

  final String key;
  final String iconKey;
  final int color;

  String label(AppLocalizations l10n) => switch (key) {
    'water' => l10n.starterWater,
    'move' => l10n.starterMove,
    _ => l10n.starterRead,
  };
}

const _starters = [
  _StarterHabit('water', 'water', 0xFF00B4D8),
  _StarterHabit('move', 'run', 0xFF2DD4A8),
  _StarterHabit('read', 'read', 0xFF5B8DEF),
];

/// Copy for each "what do you want more of?" choice.
String _intentLabel(AppLocalizations l10n, StarterIntent intent) =>
    switch (intent) {
      StarterIntent.calm => l10n.onboardingIntentCalm,
      StarterIntent.energy => l10n.onboardingIntentEnergy,
      StarterIntent.focus => l10n.onboardingIntentFocus,
    };

/// Icon key for each intent, resolved through the curated habit icon set.
String _intentIconKey(StarterIntent intent) => switch (intent) {
  StarterIntent.calm => 'meditate',
  StarterIntent.energy => 'run',
  StarterIntent.focus => 'mind',
};

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _stepCount = 4;

  int _step = 0;
  final Set<String> _selected = {'water', 'read'};
  StarterIntent? _intent;
  bool _busy = false;

  void _next() {
    if (_step < _stepCount - 1) {
      setState(() => _step++);
    } else {
      _finish(seed: true);
    }
  }

  void _skip() {
    // On the intent question Skip only skips the question: the starter habits
    // picked on the previous step are kept. Earlier steps skip onboarding
    // itself, exactly as before.
    if (_step == 2) {
      setState(() {
        _intent = null;
        _step++;
      });
    } else {
      _finish(seed: false);
    }
  }

  void _toggleStarter(String key) => setState(() {
    if (!_selected.remove(key)) _selected.add(key);
  });

  Future<void> _finish({required bool seed}) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    if (seed) {
      final habits = ref.read(habitRepositoryProvider);
      // The chosen pack goes first: it is the more explicit choice, and a
      // starter with the same name (Drink water) must not be created twice.
      if (_intent != null) {
        await applyTemplate(
          habits,
          packForIntent(templatePacks(l10n), _intent!),
        );
      }
      if (_selected.isNotEmpty) {
        final existing = {
          for (final habit in await habits.getAll()) habit.name.toLowerCase(),
        };
        final labels = {for (final s in _starters) s.key: s.label(l10n)};
        var order = 0;
        for (final starter in _starters) {
          if (!_selected.contains(starter.key)) continue;
          final label = labels[starter.key]!;
          if (existing.contains(label.toLowerCase())) continue;
          await habits.create(
            name: label,
            iconKey: starter.iconKey,
            color: starter.color,
            sortOrder: order++,
          );
        }
      }
    }
    ref.read(appSettingsProvider.notifier).setOnboardingComplete(true);
    if (mounted) {
      // Honour the deep link that was interrupted by first-run onboarding.
      // Validate it as an internal location before handing it to the router.
      final from = GoRouterState.of(context).uri.queryParameters['from'];
      final target = AppDeepLinks.toRoute(from) ?? AppRoutes.today;
      context.go(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final tokens = MotionScope.of(context);

    final (title, body, icon) = switch (_step) {
      0 => (
        l10n.onboardingWelcomeTitle,
        l10n.onboardingWelcomeBody,
        M3EIcons.auto_awesome,
      ),
      1 => (
        l10n.onboardingHabitsTitle,
        l10n.onboardingHabitsBody,
        M3EIcons.checklist,
      ),
      2 => (
        l10n.onboardingIntentTitle,
        l10n.onboardingIntentBody,
        M3EIcons.auto_awesome,
      ),
      _ => (
        l10n.onboardingReadyTitle,
        l10n.onboardingReadyBody,
        M3EIcons.check_circle,
      ),
    };
    final packs = _step == 2 ? templatePacks(l10n) : const <TemplatePack>[];

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          // Large text must be able to grow the page; a fixed Column with
          // Spacers would overflow instead of scrolling.
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _stepCount; i++)
                          SingleMotionBuilder(
                            value: i == _step ? 24.0 : 8.0,
                            motion: tokens.spatialDefault,
                            builder: (context, width, child) =>
                                SingleMotionBuilder(
                                  // M3: the color change is an effect, never spatial.
                                  value: i == _step ? 1.0 : 0.0,
                                  motion: tokens.effectsDefault,
                                  builder: (context, active, child) =>
                                      Container(
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        width: width,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: Color.lerp(
                                            theme
                                                .colorScheme
                                                .surfaceContainerHighest,
                                            theme.colorScheme.primary,
                                            active.clamp(0.0, 1.0),
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            AppShape.small,
                                          ),
                                        ),
                                      ),
                                ),
                          ),
                      ],
                    ),
                    if (_step == 2)
                      const SoulIllustration(
                        shape: M3EShapeKind.flower,
                        size: 120,
                      )
                    else
                      SingleMotionBuilder(
                        value: _step.toDouble(),
                        motion: tokens.spatialDefault,
                        builder: (context, step, child) {
                          // cookie → soft burst → flower as the story advances. The
                          // second morph starts where the first ends, so the swap at
                          // the midpoint is invisible.
                          final firstHalf = step <= 1;
                          final morph = firstHalf
                              ? shapeMorph(
                                  M3EShapeKind.cookie9Sided,
                                  M3EShapeKind.softBurst,
                                )
                              : shapeMorph(
                                  M3EShapeKind.softBurst,
                                  M3EShapeKind.flower,
                                );
                          final local = firstHalf ? step : step - 1;
                          return CustomPaint(
                            painter: MorphShapePainter(
                              morph: morph,
                              progress: local.clamp(0.0, 1.0),
                              fill: theme.colorScheme.primaryContainer,
                            ),
                            child: SizedBox(
                              width: 120,
                              height: 120,
                              child: Center(
                                child: Icon(
                                  icon,
                                  size: 52,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 32),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: theme.typography.emphasized.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      body,
                      textAlign: TextAlign.center,
                      style: theme.typography.baseline.bodyLarge.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (_step == 1) ...[
                      const SizedBox(height: 24),
                      for (final starter in _starters)
                        Semantics(
                          container: true,
                          checked: _selected.contains(starter.key),
                          label: starter.label(l10n),
                          child: M3ECard(
                            key: ValueKey('starter-${starter.key}'),
                            variant: M3ECardVariant.filled,
                            onPressed: () => _toggleStarter(starter.key),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  habitIconForKey(starter.iconKey),
                                  color: AppSurfaces.graphic(
                                    theme.colorScheme,
                                    Color(starter.color),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    starter.label(l10n),
                                    style:
                                        theme.typography.baseline.titleMedium,
                                  ),
                                ),
                                IgnorePointer(
                                  child: M3ECheckbox(
                                    value: _selected.contains(starter.key),
                                    onChanged: (_) {},
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                    if (_step == 2) ...[
                      const SizedBox(height: 24),
                      for (final intent in StarterIntent.values)
                        Semantics(
                          container: true,
                          inMutuallyExclusiveGroup: true,
                          checked: _intent == intent,
                          label: _intentLabel(l10n, intent),
                          child: M3ECard(
                            key: ValueKey('intent-${intent.name}'),
                            variant: M3ECardVariant.filled,
                            onPressed: () => setState(
                              () => _intent = _intent == intent ? null : intent,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  habitIconForKey(_intentIconKey(intent)),
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _intentLabel(l10n, intent),
                                        style: theme
                                            .typography
                                            .baseline
                                            .titleMedium,
                                      ),
                                      Text(
                                        packForIntent(packs, intent).title,
                                        style: theme
                                            .typography
                                            .baseline
                                            .bodySmall
                                            .copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                IgnorePointer(
                                  child: M3ERadio<StarterIntent>(
                                    value: intent,
                                    groupValue: _intent,
                                    onChanged: (_) {},
                                    focusable: false,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 24),
                    // Wrap instead of Row + Spacer: at 2× text on a compact
                    // window the three labels cannot share one line.
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (_step > 0)
                          M3EButton(
                            style: M3EButtonStyle.text,
                            onPressed: () => setState(() => _step--),
                            label: Text(l10n.onboardingBack),
                          ),
                        if (_step < _stepCount - 1)
                          M3EButton(
                            key: const ValueKey('onboarding-skip'),
                            style: M3EButtonStyle.text,
                            onPressed: _busy ? null : _skip,
                            label: Text(l10n.onboardingSkip),
                          ),
                        M3EButton(
                          key: const ValueKey('onboarding-next'),
                          onPressed: _busy ? null : _next,
                          label: Text(
                            _step == _stepCount - 1
                                ? l10n.onboardingStart
                                : l10n.onboardingNext,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
