import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:motor/motor.dart';

import '../../../core/motion/app_motion.dart';
import '../../../core/motion/motion_scheme_provider.dart';
import '../../../core/motion/shape_morph.dart';
import '../../../core/motion/spring_entrance.dart';
import '../../../core/platform/haptics.dart';
import '../../../core/theme/app_surfaces.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../today/widgets/confetti_overlay.dart';

/// Hero #2: a full-screen ceremony for a streak milestone.
///
/// The badge morphs in on the hero spatial spring, a ring blooms behind it and
/// the shared confetti overlay trails on the celebration spring. This is the
/// second (and last) hero moment in the product: the all-done celebration
/// stays hero #1, and nothing here adds a third celebration surface.
///
/// Under reduced motion the moment collapses to a static badge: no ring, no
/// confetti, no springs.
class MilestoneCeremony extends ConsumerStatefulWidget {
  const MilestoneCeremony({
    required this.days,
    required this.habitName,
    required this.onDismiss,
    super.key,
  });

  /// The milestone reached, in days (7, 30, 100 or 365).
  final int days;

  /// Name of the habit whose streak crossed the milestone.
  final String habitName;

  /// Called when the ceremony is dismissed (button or scrim tap).
  final VoidCallback onDismiss;

  @override
  ConsumerState<MilestoneCeremony> createState() => _MilestoneCeremonyState();
}

class _MilestoneCeremonyState extends ConsumerState<MilestoneCeremony>
    with TickerProviderStateMixin {
  /// My design decision (M3 publishes no celebration staging values): the
  /// confetti joins after a short, bounded beat so the badge reads first.
  static const _confettiBeat = Duration(milliseconds: 240);

  /// Badge entrance: hero geometry rides the slow spatial spring.
  late final SingleMotionController _badge;
  late final SingleMotionController _ring;

  /// Ring opacity is an effect, so it rides an effects spring and never
  /// overshoots with the bloom's geometry.
  late final SingleMotionController _ringFade;

  bool _morphed = false;
  bool _started = false;
  int _confettiToken = 0;

  @override
  void initState() {
    super.initState();
    _badge = SingleMotionController(
      motion: MotionTokens.expressive.spatialSlow,
      vsync: this,
      initialValue: 0,
    );
    _ring = SingleMotionController(
      motion: MotionTokens.expressive.spatialSlow,
      vsync: this,
      initialValue: 0,
    );
    _ringFade = SingleMotionController(
      motion: MotionTokens.expressive.effectsSlow,
      vsync: this,
      initialValue: 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Hero #2 gets the heaviest cue, independent of motion: under reduced
    // motion the badge is static but the moment still lands in the hand.
    ref.read(hapticsProvider).heavy();
    if (MotionScope.of(context).reduced) {
      // Static badge at its final shape: no ring, no confetti, no springs.
      _morphed = true;
      return;
    }
    // Wait one frame so the badge morph sees an inactive → active transition
    // instead of being built already settled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _morphed = true);
      _badge.animateTo(1);
      _ring.animateTo(1);
      _ringFade.animateTo(0);
      Future<void>.delayed(_confettiBeat, () {
        if (mounted) setState(() => _confettiToken = 1);
      });
    });
  }

  @override
  void dispose() {
    _badge.dispose();
    _ring.dispose();
    _ringFade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final l10n = AppLocalizations.of(context);
    final tokens = MotionScope.of(context);
    final reduced = tokens.reduced;

    // Retarget in flight when the scheme changes; no restart.
    _badge.motion = tokens.spatialSlow;
    _ring.motion = tokens.spatialSlow;
    _ringFade.motion = tokens.effectsSlow;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onDismiss,
      },
      child: Focus(
        autofocus: true,
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: ModalBarrier(
                  dismissible: true,
                  onDismiss: widget.onDismiss,
                  color: theme.colorScheme.scrim.withValues(alpha: 0.36),
                ),
              ),
              Positioned.fill(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: M3ECard(
                        variant: M3ECardVariant.filled,
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                        expanded: true,
                        borderRadius: BorderRadius.circular(AppShape.hero),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _badgeStage(theme, reduced: reduced),
                            const SizedBox(height: 20),
                            SpringEntrance(
                              index: 0,
                              child: Text(
                                l10n.milestoneCeremonyTitle(widget.days),
                                textAlign: TextAlign.center,
                                style: theme.typography.emphasized.headlineSmall
                                    .copyWith(
                                      color: theme.colorScheme.onSurface,
                                    ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SpringEntrance(
                              index: 1,
                              child: Text(
                                l10n.milestoneCeremonyBody(widget.habitName),
                                textAlign: TextAlign.center,
                                style: theme.typography.baseline.bodyMedium
                                    .copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            M3EButton(
                              key: const ValueKey('milestone-ceremony-dismiss'),
                              onPressed: widget.onDismiss,
                              label: Text(l10n.done),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (!reduced)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ConfettiOverlay(
                      key: const ValueKey('milestone-ceremony-confetti'),
                      playToken: _confettiToken,
                      colors: [
                        theme.colorScheme.primary,
                        theme.colorScheme.tertiary,
                        const Color(0xFFFFB454),
                        const Color(0xFF5B8DEF),
                        const Color(0xFFEF5DA8),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Badge with the blooming ring behind it.
  ///
  /// The ring is pure decoration: it expands on the spatial spring while its
  /// opacity is carried by the effects spring, so the bloom never turns into a
  /// geometry overshoot on the fade.
  Widget _badgeStage(M3EThemeData theme, {required bool reduced}) {
    final badge = MorphingShape(
      from: M3EShapeKind.cookie6Sided,
      to: M3EShapeKind.flower,
      active: _morphed,
      size: 96,
      color: theme.colorScheme.primaryContainer,
      activeColor: theme.colorScheme.primary,
      borderColor: theme.colorScheme.primary.withValues(alpha: 0.24),
      activeBorderColor: theme.colorScheme.primary,
      borderWidth: 2,
      activeChild: reduced
          ? null
          : Icon(
              M3EIcons.local_fire_department,
              size: 44,
              color: theme.colorScheme.onPrimary,
            ),
      child: Icon(
        M3EIcons.local_fire_department,
        size: 44,
        // Reduced motion skips the crossfade, so the resting child already
        // carries the final foreground.
        color: reduced
            ? theme.colorScheme.onPrimary
            : theme.colorScheme.onPrimaryContainer,
      ),
    );

    if (reduced) {
      return SizedBox(
        width: 160,
        height: 160,
        child: Center(
          child: Transform.scale(
            key: const ValueKey('milestone-ceremony-badge'),
            scale: 1,
            child: badge,
          ),
        ),
      );
    }

    return SizedBox(
      width: 160,
      height: 160,
      child: AnimatedBuilder(
        animation: Listenable.merge([_badge, _ring, _ringFade]),
        builder: (context, _) {
          final badgeT = _badge.value.clamp(0.0, 1.2);
          final ringT = _ring.value.clamp(0.0, 1.5);
          final ringFade = _ringFade.value.clamp(0.0, 1.0);
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                key: const ValueKey('milestone-ceremony-ring'),
                scale: 0.5 + 0.9 * ringT,
                child: Opacity(
                  opacity: ringFade * 0.45,
                  child: Container(
                    width: 150,
                    height: 150,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.colorScheme.primary,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
              Transform.scale(
                key: const ValueKey('milestone-ceremony-badge'),
                scale: 0.6 + 0.4 * badgeT,
                child: badge,
              ),
            ],
          );
        },
      ),
    );
  }
}
