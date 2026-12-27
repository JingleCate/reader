import 'package:flutter/services.dart';
import 'package:forui/forui.dart' as f;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

final glassMode = ValueNotifier<String>('自动');

int glassStrength(String mode) => switch (mode) {
  '关闭' => 0,
  '轻量' => 35,
  _ => (int.tryParse(mode) ?? 75).clamp(0, 100).toInt(),
};

class GlassStrengthControl extends StatelessWidget {
  final bool compact;
  const GlassStrengthControl(this.save, {super.key, this.compact = false});
  final ValueChanged<String> save;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: glassMode,
    builder: (ctx, mode, _) {
      final v = glassStrength(mode);
      void change(double value) => glassMode.value = value.round().toString();
      void commit(double value) {
        change(value);
        save(glassMode.value);
      }

      final plain =
          MediaQuery.highContrastOf(ctx) || MediaQuery.disableAnimationsOf(ctx);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  compact ? '液态玻璃' : '玻璃强度',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (compact)
                IconButton(
                  tooltip: '恢复默认',
                  onPressed: () => commit(75),
                  icon: const Icon(f.FLucideIcons.rotateCcw, size: 18),
                ),
              Text(v == 0 ? '关闭' : '$v%'),
            ],
          ),
          SizedBox(
            height: 48,
            child: plain
                ? Slider(
                    value: v.toDouble(),
                    max: 100,
                    onChanged: change,
                    onChangeEnd: commit,
                  )
                : lg.GlassSlider(
                    value: v.toDouble(),
                    max: 100,
                    activeColor: Theme.of(ctx).colorScheme.onSurface,
                    semanticFormatterCallback: (value) => '${value.round()}%',
                    onChanged: change,
                    onChangeEnd: commit,
                  ),
          ),
          if (!compact)
            TextButton(onPressed: () => commit(75), child: const Text('恢复默认')),
        ],
      );
    },
  );
}

ThemeData paperTheme(bool night) => ThemeData(
  brightness: night ? Brightness.dark : Brightness.light,
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xff202023),
    brightness: night ? Brightness.dark : Brightness.light,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  ),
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
    this.shadow = true,
  });
  final Widget child;
  final double radius;
  final bool platformView, shadow;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: glassMode,
    child: Material(type: MaterialType.transparency, child: child),
    builder: (context, mode, content) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      final base = dark ? const Color(0xff262628) : const Color(0xfffafafa);
      final k = glassStrength(mode) / 100;
      final solid = k == 0 || MediaQuery.highContrastOf(context);
      final lite = k <= .35 || MediaQuery.disableAnimationsOf(context);
      final corners = BorderRadius.circular(radius);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: corners,
          boxShadow: !shadow
              ? null
              : [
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
                  glassColor: base.withValues(alpha: .32 - .20 * k),
                  blur: 10 + 6 * k,
                  thickness: 8 + 20 * k,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        base.withValues(alpha: .94 - .36 * k),
                        base.withValues(alpha: .9 - .56 * k),
                        base.withValues(alpha: .94 - .44 * k),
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
                            colors.primary.withValues(alpha: .12),
                            colors.surface,
                          )
                        : colors.surface,
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(color: Colors.white38),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x16000000),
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
                        onTap: () {
                          if (i != index) {
                            HapticFeedback.selectionClick();
                            select(i);
                          }
                        },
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
        ? Align(
            heightFactor: 1,
            child: SizedBox(width: 248, child: Frost(radius: 38, child: track)),
          )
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

/// Shared surface for choices, reading tools and long scrollable panels.
const settingsBarrier = Color(0x29000000);
const qiyeBarrier = Color(0x10000000);
Future<T?> qiyeSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
  Color barrierColor = qiyeBarrier,
  ThemeData? sheetTheme,
  bool platformView = false,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  showDragHandle: false,
  barrierColor: barrierColor,
  builder: (ctx) => Theme(
    data: sheetTheme ?? Theme.of(ctx),
    child: Builder(
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(ctx).height * .84,
            ),
            child: Frost(
              radius: 26,
              platformView: platformView,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(
                          ctx,
                        ).colorScheme.onSurface.withValues(alpha: .24),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (title != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭',
                              onPressed: () => Navigator.pop(ctx),
                              icon: const Icon(f.FLucideIcons.x, size: 20),
                            ),
                          ],
                        ),
                      ),
                    Flexible(
                      child: MediaQuery.removeViewInsets(
                        context: ctx,
                        removeBottom: true,
                        child: Builder(builder: builder),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

class QiyeDialog extends StatelessWidget {
  final Widget title, content;
  final List<Widget> actions;
  const QiyeDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });
  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    elevation: 0,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Frost(
        radius: 26,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DefaultTextStyle.merge(
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  child: title,
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: content is SingleChildScrollView || content is SizedBox
                      ? content
                      : SingleChildScrollView(child: content),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: actions,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
