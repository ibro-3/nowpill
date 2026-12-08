import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/motion/motion_scheme_provider.dart';

import '../../../core/theme/app_surfaces.dart';
import '../../../domain/date_utils.dart';

/// A swipeable strip of the seven days of a week, shown at the top of Today.
///
/// Each day is a small calendar pill: the month abbreviation on top and the
/// day number inside a squircle. The real today is outlined and the selected
/// day is filled, so both stay legible when they differ. A dot marks days that
/// have a task or habit scheduled.
class WeekDayCarousel extends StatefulWidget {
  const WeekDayCarousel({
    required this.selectedDay,
    required this.firstWeekday,
    required this.onSelect,
    required this.hasActivity,
    super.key,
  });

  final DateTime selectedDay;
  final int firstWeekday;
  final ValueChanged<DateTime> onSelect;
  final bool Function(DateTime day) hasActivity;

  @override
  State<WeekDayCarousel> createState() => _WeekDayCarouselState();
}

class _WeekDayCarouselState extends State<WeekDayCarousel> {
  static const int _anchorPage = 1000;

  /// Widest a single day pill gets. Beyond this the strip stays a fixed size
  /// and centres, instead of stretching across tablets and desktop windows.
  static const double _maxCellWidth = 52;

  /// Largest day-number squircle.
  static const double _maxSquircle = 38;

  late final DateTime _baseWeekStart = startOfWeek(
    dateOnly(DateTime.now()),
    firstWeekday: widget.firstWeekday,
  );
  late final PageController _controller = PageController(
    initialPage: _pageFor(widget.selectedDay),
  );

  int _pageFor(DateTime day) {
    final week = startOfWeek(dateOnly(day), firstWeekday: widget.firstWeekday);
    return _anchorPage + (daysBetween(_baseWeekStart, week) ~/ 7);
  }

  DateTime _weekStartFor(int page) => DateTime(
    _baseWeekStart.year,
    _baseWeekStart.month,
    _baseWeekStart.day + (page - _anchorPage) * 7,
  );

  @override
  void didUpdateWidget(covariant WeekDayCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dayChanged =
        formatDate(oldWidget.selectedDay) != formatDate(widget.selectedDay);
    if (!dayChanged && oldWidget.firstWeekday == widget.firstWeekday) return;
    final target = _pageFor(widget.selectedDay);
    if (_controller.hasClients && _controller.page?.round() != target) {
      // PageController's scroll API takes a duration + curve (no spring
      // option), so the curve is a framework constraint. Under reduced
      // motion, jump instead of animating.
      if (MotionScope.of(context).reduced) {
        _controller.jumpToPage(target);
      } else {
        _controller.animateToPage(
          target,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = M3ETheme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final todayKey = formatDate(DateTime.now());
    final selectedKey = formatDate(widget.selectedDay);
    // Compact at normal sizes, but let the month label grow at large text
    // scales without clipping.
    final scaler = MediaQuery.textScalerOf(context);
    final factor = scaler.scale(16) / 16;
    final height = 68 + (factor - 1) * 40;
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Shrink only when seven pills would not fit a narrow phone.
          final cellWidth = math.min(_maxCellWidth, constraints.maxWidth / 7);
          final squircleSize = math.min(_maxSquircle, cellWidth - 6);
          return PageView.builder(
            controller: _controller,
            itemCount: 2001,
            itemBuilder: (context, page) {
              final weekStart = _weekStartFor(page);
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 7; i++)
                    SizedBox(
                      width: cellWidth,
                      child: WeekDayChip(
                        day: DateTime(
                          weekStart.year,
                          weekStart.month,
                          weekStart.day + i,
                        ),
                        locale: locale,
                        selectedKey: selectedKey,
                        todayKey: todayKey,
                        hasActivity: widget.hasActivity,
                        onTap: widget.onSelect,
                        theme: theme,
                        cellWidth: cellWidth,
                        squircleSize: squircleSize,
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// One day in the carousel. Public so tests can count the visible chips.
class WeekDayChip extends StatelessWidget {
  const WeekDayChip({
    required this.day,
    required this.locale,
    required this.selectedKey,
    required this.todayKey,
    required this.hasActivity,
    required this.onTap,
    required this.theme,
    required this.cellWidth,
    required this.squircleSize,
    super.key,
  });

  final DateTime day;
  final String locale;
  final String selectedKey;
  final String todayKey;
  final bool Function(DateTime day) hasActivity;
  final ValueChanged<DateTime> onTap;
  final M3EThemeData theme;
  final double cellWidth;
  final double squircleSize;

  @override
  Widget build(BuildContext context) {
    final key = formatDate(day);
    final selected = key == selectedKey;
    final today = key == todayKey;
    final scheme = theme.colorScheme;
    final numberColor = selected ? scheme.onPrimary : scheme.onSurface;
    final monthColor = selected
        ? scheme.primary
        : scheme.onSurfaceVariant.withValues(alpha: 0.72);
    final squircleRadius = BorderRadius.circular(squircleSize * 0.30);
    return Semantics(
      selected: selected,
      button: true,
      label: DateFormat.yMMMMd(locale).format(day),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppShape.pill),
        onTap: () => onTap(day),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Month abbreviation, smaller and lighter, like a calendar header.
            SizedBox(
              width: math.max(0, cellWidth - 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  DateFormat.MMM(locale).format(day),
                  maxLines: 1,
                  style: theme.typography.baseline.labelSmall.copyWith(
                    color: monthColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            // Squircle holding the day number.
            Container(
              width: squircleSize,
              height: squircleSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? scheme.primary
                    : scheme.surfaceContainerHighest,
                borderRadius: squircleRadius,
                border: today && !selected
                    ? Border.all(color: scheme.primary, width: 1.5)
                    : null,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Text(
                    '${day.day}',
                    style: theme.typography.baseline.bodyMedium.copyWith(
                      color: numberColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            // Activity dot keeps a fixed slot so the row stays aligned. It sits
            // below the squircle, so it is always drawn in the primary role.
            Container(
              width: 3,
              height: 3,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: hasActivity(day) ? scheme.primary : Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
