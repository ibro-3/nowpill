import 'package:flutter/widgets.dart';

import 'app_breakpoints.dart';

/// A lazy card feed that is a list on compact windows and a wrap grid on
/// medium-and-wider ones (M3's feed canonical layout).
///
/// M3 publishes no card-feed column width, so [maxCrossAxisExtent] is our
/// design decision (320dp keeps task/habit titles readable). Items must have
/// a predictable height on wide windows; compact lists measure them freely.
class AppResponsiveList extends StatelessWidget {
  const AppResponsiveList({
    required this.itemCount,
    required this.itemBuilder,
    this.mainAxisExtent = 120,
    this.maxCrossAxisExtent = 320,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double mainAxisExtent;
  final double maxCrossAxisExtent;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (AppBreakpoints.ofWidth(constraints.maxWidth) ==
            AppWindowSize.compact) {
          return ListView.separated(
            padding: padding,
            itemCount: itemCount,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: itemBuilder,
          );
        }
        // M3 publishes no card-grid extent. Keep the design-decision default
        // but grow it with system text so wrapped titles never clip at 2×.
        final scale = MediaQuery.textScalerOf(context)
            .scale(1.0)
            .clamp(1.0, 2.0);
        return GridView.builder(
          padding: padding,
          itemCount: itemCount,
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: maxCrossAxisExtent,
            mainAxisExtent: mainAxisExtent * scale,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}
