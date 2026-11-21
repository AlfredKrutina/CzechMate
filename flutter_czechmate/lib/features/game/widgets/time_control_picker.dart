import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/glass_surface.dart';
import 'launcher_copy.dart';

/// Category of a launcher time control. Stable across locales.
enum TimeControlCategory {
  /// The bullet value.
  ///
  /// One case of `TimeControlCategory`.
  bullet,
  /// The blitz value.
  ///
  /// One case of `TimeControlCategory`.
  blitz,
  /// The rapid value.
  ///
  /// One case of `TimeControlCategory`.
  rapid,
  /// The classic value.
  ///
  /// One case of `TimeControlCategory`.
  classic,
  /// The unlimited value.
  ///
  /// One case of `TimeControlCategory`.
  unlimited,
  /// The custom value.
  ///
  /// One case of `TimeControlCategory`.
  custom,
}

/// One cell in the time-control grid, or a custom minutes + increment pair.
@immutable
class TimeControlChoice {
  /// Creates a `TimeControlChoice`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [category],
  /// [label], [baseMinutes], [incrementSeconds].
  const TimeControlChoice({
    required this.category,
    required this.label,
    this.baseMinutes,
    this.incrementSeconds = 0,
  });

  /// The category.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `TimeControlCategory`.
  final TimeControlCategory category;

  /// Stable token such as `15+10`. Unlimited uses [unlimitedLabel].
  final String label;
  /// The base minutes.
  ///
  /// Final field. The value is fixed after initialization. Type `int?`.
  final int? baseMinutes;
  /// The increment seconds.
  ///
  /// Final field. The value is fixed after initialization. Type `int`.
  final int incrementSeconds;

  /// The unlimited label.
  ///
  /// Compile-time constant.
  static const unlimitedLabel = 'unlimited';

  /// The bullet1 plus0.
  ///
  /// Compile-time constant.
  static const bullet1Plus0 = TimeControlChoice(
    category: TimeControlCategory.bullet,
    label: '1+0',
    baseMinutes: 1,
  );
  /// The bullet2 plus1.
  ///
  /// Compile-time constant.
  static const bullet2Plus1 = TimeControlChoice(
    category: TimeControlCategory.bullet,
    label: '2+1',
    baseMinutes: 2,
    incrementSeconds: 1,
  );
  /// The blitz3 plus0.
  ///
  /// Compile-time constant.
  static const blitz3Plus0 = TimeControlChoice(
    category: TimeControlCategory.blitz,
    label: '3+0',
    baseMinutes: 3,
  );
  /// The blitz3 plus2.
  ///
  /// Compile-time constant.
  static const blitz3Plus2 = TimeControlChoice(
    category: TimeControlCategory.blitz,
    label: '3+2',
    baseMinutes: 3,
    incrementSeconds: 2,
  );
  /// The blitz5 plus0.
  ///
  /// Compile-time constant.
  static const blitz5Plus0 = TimeControlChoice(
    category: TimeControlCategory.blitz,
    label: '5+0',
    baseMinutes: 5,
  );
  /// The rapid10 plus0.
  ///
  /// Compile-time constant.
  static const rapid10Plus0 = TimeControlChoice(
    category: TimeControlCategory.rapid,
    label: '10+0',
    baseMinutes: 10,
  );
  /// The rapid15 plus10.
  ///
  /// Compile-time constant.
  static const rapid15Plus10 = TimeControlChoice(
    category: TimeControlCategory.rapid,
    label: '15+10',
    baseMinutes: 15,
    incrementSeconds: 10,
  );
  /// The classic30 plus0.
  ///
  /// Compile-time constant.
  static const classic30Plus0 = TimeControlChoice(
    category: TimeControlCategory.classic,
    label: '30+0',
    baseMinutes: 30,
  );
  /// The unlimited.
  ///
  /// Compile-time constant.
  static const unlimited = TimeControlChoice(
    category: TimeControlCategory.unlimited,
    label: unlimitedLabel,
  );

  /// The presets.
  ///
  /// Compile-time constant. Type `List<TimeControlChoice>`.
  static const List<TimeControlChoice> presets = <TimeControlChoice>[
    bullet1Plus0,
    bullet2Plus1,
    blitz3Plus0,
    blitz3Plus2,
    blitz5Plus0,
    rapid10Plus0,
    rapid15Plus10,
    classic30Plus0,
    unlimited,
  ];

  /// Creates `TimeControlChoice` with `TimeControlChoice.custom`.
  ///
  /// Factory constructor. It may return a cached instance or a subtype. Takes
  /// [minutes], [incrementSeconds].
  factory TimeControlChoice.custom({
    required int minutes,
    required int incrementSeconds,
  }) {
    final minutesClamped = minutes.clamp(1, 180);
    final incrementClamped = incrementSeconds.clamp(0, 60);
    return TimeControlChoice(
      category: TimeControlCategory.custom,
      label: '$minutesClamped+$incrementClamped',
      baseMinutes: minutesClamped,
      incrementSeconds: incrementClamped,
    );
  }

  /// The is unlimited.
  ///
  /// Returns `bool`.
  bool get isUnlimited => category == TimeControlCategory.unlimited;

  /// Displays.
  ///
  /// Takes [copy]. Returns `String`. Returns immediately when `isUnlimited`.
  String display(LauncherCopy copy) {
    if (isUnlimited) return copy.noClock;
    return label;
  }

  /// Ins category.
  ///
  /// Takes [category]. Returns `List<TimeControlChoice>`.
  static List<TimeControlChoice> inCategory(TimeControlCategory category) {
    return presets
        .where((choice) => choice.category == category)
        .toList(growable: false);
  }

  @override
  bool operator ==(Object other) {
    return other is TimeControlChoice &&
        other.category == category &&
        other.label == label &&
        other.baseMinutes == baseMinutes &&
        other.incrementSeconds == incrementSeconds;
  }

  /// The hash code.
  ///
  /// Returns `int`.
  @override
  int get hashCode =>
      Object.hash(category, label, baseMinutes, incrementSeconds);
}

/// Visual grid of bullet, blitz, rapid, classical, unlimited and custom time.
class TimeControlPicker extends StatelessWidget {
  /// Creates a `TimeControlPicker`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [value],
  /// [onChanged].
  const TimeControlPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// The value.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `TimeControlChoice`.
  final TimeControlChoice value;
  /// The on changed.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `ValueChanged<TimeControlChoice>`.
  final ValueChanged<TimeControlChoice> onChanged;

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    final copy = LauncherCopy.of(context);
    final customMinutes = value.baseMinutes ?? 10;
    final customIncrement = value.category == TimeControlCategory.custom
        ? value.incrementSeconds
        : 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _band(
          context,
          title: copy.bullet,
          choices: TimeControlChoice.inCategory(TimeControlCategory.bullet),
        ),
        _band(
          context,
          title: copy.blitz,
          choices: TimeControlChoice.inCategory(TimeControlCategory.blitz),
        ),
        _band(
          context,
          title: copy.rapid,
          choices: TimeControlChoice.inCategory(TimeControlCategory.rapid),
        ),
        _band(
          context,
          title: copy.classic,
          choices: TimeControlChoice.inCategory(TimeControlCategory.classic),
        ),
        _band(
          context,
          title: copy.noClock,
          choices: TimeControlChoice.inCategory(TimeControlCategory.unlimited),
        ),
        _customBand(
          context,
          copy: copy,
          minutes: customMinutes.clamp(1, 180),
          increment: customIncrement.clamp(0, 60),
        ),
      ],
    );
  }

  Widget _band(
    BuildContext context, {
    required String title,
    required List<TimeControlChoice> choices,
  }) {
    final copy = LauncherCopy.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassSurface(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final choice in choices) _chip(context, copy, choice),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    LauncherCopy copy,
    TimeControlChoice choice,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = value == choice;
    final label = choice.display(copy);
    return ChoiceChip(
      key: ValueKey<String>('tc-$label'),
      label: Text(label),
      selected: selected,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selectedColor: cs.primaryContainer,
      labelStyle: AppType.tabular(
        (theme.textTheme.titleSmall ?? const TextStyle()).copyWith(
          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
          color: selected ? cs.onPrimaryContainer : cs.onSurface,
        ),
      ),
      onSelected: (_) {
        HapticFeedback.selectionClick();
        onChanged(choice);
      },
    );
  }

  Widget _customBand(
    BuildContext context, {
    required LauncherCopy copy,
    required int minutes,
    required int increment,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = value.category == TimeControlCategory.custom;
    final shown = TimeControlChoice.custom(
      minutes: minutes,
      incrementSeconds: increment,
    );

    void select(int nextMinutes, int nextIncrement) {
      HapticFeedback.selectionClick();
      onChanged(
        TimeControlChoice.custom(
          minutes: nextMinutes,
          incrementSeconds: nextIncrement,
        ),
      );
    }

    return GlassSurface(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      borderRadius: const BorderRadius.all(Radius.circular(22)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(copy.customTime, style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          ChoiceChip(
            key: const ValueKey<String>('tc-custom'),
            label: Text(selected ? shown.label : copy.custom),
            selected: selected,
            visualDensity: VisualDensity.compact,
            selectedColor: cs.primaryContainer,
            labelStyle: AppType.tabular(
              (theme.textTheme.titleSmall ?? const TextStyle()).copyWith(
                fontWeight: FontWeight.w700,
                color: selected ? cs.onPrimaryContainer : cs.onSurface,
              ),
            ),
            onSelected: (_) => select(minutes, increment),
          ),
          if (selected) ...[
            const SizedBox(height: 8),
            Text(
              shown.label,
              style: AppType.tabular(
                (theme.textTheme.headlineSmall ?? const TextStyle()).copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            _stepper(
              context,
              label: copy.minutes,
              value: minutes,
              min: 1,
              max: 180,
              sliderKey: const Key('custom-minutes'),
              onChanged: (next) => select(next, increment),
            ),
            _stepper(
              context,
              label: copy.increment,
              value: increment,
              min: 0,
              max: 60,
              sliderKey: const Key('custom-increment'),
              onChanged: (next) => select(minutes, next),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepper(
    BuildContext context, {
    required String label,
    required int value,
    required int min,
    required int max,
    required Key sliderKey,
    required ValueChanged<int> onChanged,
  }) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: theme.textTheme.labelMedium),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: value <= min ? null : () => onChanged(value - 1),
              icon: const Icon(Icons.remove_rounded),
            ),
            Text(
              '$value',
              style: AppType.tabular(
                (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: value >= max ? null : () => onChanged(value + 1),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        Slider(
          key: sliderKey,
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: max - min,
          value: value.clamp(min, max).toDouble(),
          onChanged: (next) => onChanged(next.round()),
        ),
      ],
    );
  }
}
