import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

final glassMode = ValueNotifier<String>('自动');

ThemeData paperTheme(bool night) => ThemeData(
  brightness: night ? Brightness.dark : Brightness.light,
  colorSchemeSeed: const Color(0xff13654f),
  splashFactory: NoSplash.splashFactory,
  sliderTheme: const SliderThemeData(
    trackHeight: 4,
    showValueIndicator: ShowValueIndicator.never,
  ),
);

class Frost extends StatelessWidget {
  const Frost({
    super.key,
    required this.child,
    this.radius = 26,
    this.platformView = false,
  });
  final Widget child;
  final double radius;
  final bool platformView;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: glassMode,
    child: Material(type: MaterialType.transparency, child: child),
    builder: (context, mode, content) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      final base = dark ? const Color(0xff222e2c) : const Color(0xfff5faf7);
      final solid = mode == '关闭' || MediaQuery.highContrastOf(context);
      final lite = mode == '轻量' || MediaQuery.disableAnimationsOf(context);
      final corners = BorderRadius.circular(radius);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: corners,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .22 : .10),
              blurRadius: 18,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: solid
            ? Material(
                color: base,
                borderRadius: corners,
                clipBehavior: Clip.antiAlias,
                child: content,
              )
            : lg.AdaptiveGlass(
                platformViewBackdrop: platformView,
                shape: lg.LiquidRoundedRectangle(borderRadius: radius),
                quality: lite
                    ? lg.GlassQuality.minimal
                    : lg.GlassQuality.standard,
                settings: lg.LiquidGlassSettings(
                  glassColor: base.withValues(alpha: .30),
                  blur: 14,
                  thickness: 12,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        base.withValues(alpha: .87),
                        base.withValues(alpha: .65),
                        base.withValues(alpha: .8),
                      ],
                    ),
                    borderRadius: corners,
                    border: Border.all(
                      color: dark ? Colors.white24 : Colors.white70,
                    ),
                  ),
                  child: content!,
                ),
              ),
      );
    },
  );
}

class GlassTabs extends StatelessWidget {
  const GlassTabs(
    this.labels,
    this.index,
    this.select, {
    super.key,
    this.icons,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> select;
  final List<IconData>? icons;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final time = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final nav = icons != null;
    final height =
        (nav ? 40.0 : 28.0) +
        MediaQuery.textScalerOf(context).scale(nav ? 16 : 20);
    final track = Padding(
      padding: const EdgeInsets.all(4),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedAlign(
              alignment: Alignment(index * 2 / (labels.length - 1) - 1, 0),
              duration: time,
              curve: Curves.easeOutCubic,
              child: FractionallySizedBox(
                widthFactor: 1 / labels.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: nav
                        ? Color.alphaBlend(
                            colors.primary.withValues(alpha: .18),
                            colors.surface,
                          )
                        : colors.surface,
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(color: Colors.white38),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x16002820),
                        blurRadius: 7,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (int i = 0; i < labels.length; i++)
                  Expanded(
                    child: Semantics(
                      selected: i == index,
                      button: true,
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => select(i),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (nav)
                                AnimatedScale(
                                  scale: i == index ? 1.06 : 1,
                                  duration: time,
                                  child: Icon(
                                    icons![i],
                                    size: 21,
                                    color: i == index
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                              Text(
                                labels[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: nav ? 11 : 14,
                                  fontWeight: i == index
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: i == index
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    return nav
        ? Frost(radius: 38, child: track)
        : Material(
            color: colors.primary.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(32),
            child: track,
          );
  }
}

class ReaderBar extends StatelessWidget {
  const ReaderBar({
    super.key,
    required this.title,
    required this.actions,
    this.platformView = false,
    this.onBack,
  });
  final String title;
  final List<Widget> actions;
  final bool platformView;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Frost(
        platformView: platformView,
        child: BackButton(onPressed: onBack),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
      ),
      if (actions.isNotEmpty)
        Frost(
          platformView: platformView,
          child: Row(mainAxisSize: MainAxisSize.min, children: actions),
        ),
    ],
  );
}
