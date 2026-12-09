import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// One command in the [MailToolbar].
class ToolbarItem {
  const ToolbarItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selectedIcon,
    this.selected,
    this.tooltip,
    this.alwaysLabel = false,
    this.labelOnPhones = true,
  });
  final IconData icon;
  final IconData? selectedIcon;
  final String label;
  final VoidCallback? onPressed;

  /// Non-null makes the item a toggle.
  final bool? selected;

  /// Defaults to [label].
  final String? tooltip;

  /// Keep the label even where the bar is narrow.
  final bool alwaysLabel;

  /// Show the label on roomy phones too; false keeps it for tablets.
  final bool labelOnPhones;
}

/// Flat bottom toolbar of actions, like a desk's mail toolbar: a rule on top,
/// commands on the left, search and the primary action (blue) on the right.
/// Labels drop to icons (with tooltips) where the bar gets narrow.
class MailToolbar extends StatelessWidget {
  const MailToolbar({
    super.key,
    this.leading = const [],
    this.trailing = const [],
    this.primary,
  });

  final List<ToolbarItem> leading, trailing;
  final ToolbarItem? primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(Space.sm, 0, Space.md, bottom),
          child: SizedBox(
            height: 60,
            child: LayoutBuilder(
              builder: (context, c) {
                final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
                final roomy = c.maxWidth >= 340 && scale <= 1.15;
                final tablet = c.maxWidth >= 520;
                return Row(
                  children: [
                    // Scales down instead of overflowing at extreme text sizes.
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final item in leading)
                              _ToolbarButton(
                                item: item,
                                showLabel:
                                    item.alwaysLabel ||
                                    (roomy && (tablet || item.labelOnPhones)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    for (final item in trailing)
                      _ToolbarButton(item: item, showLabel: false),
                    if (primary != null) ...[
                      const SizedBox(width: Space.xs),
                      _PrimaryButton(
                        item: primary!,
                        showLabel: c.maxWidth >= 300,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({required this.item, required this.showLabel});
  final ToolbarItem item;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = item.selected ?? false;
    final color = on ? scheme.primary : scheme.onSurface;
    final icon = Icon(
      on ? (item.selectedIcon ?? item.icon) : item.icon,
      color: color,
      size: 22,
    );
    return Tooltip(
      message: item.tooltip ?? item.label,
      child: Semantics(
        button: true,
        toggled: item.selected,
        label: item.tooltip ?? item.label,
        excludeSemantics: true,
        child: InkWell(
          onTap: item.onPressed,
          borderRadius: BorderRadius.circular(Radii.base),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: showLabel ? Space.md : Space.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon,
                  if (showLabel) ...[
                    const SizedBox(width: Space.sm),
                    Text(
                      item.label,
                      maxLines: 1,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: color,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.item, required this.showLabel});
  final ToolbarItem item;
  final bool showLabel;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: item.tooltip ?? item.label,
    child: Semantics(
      button: true,
      label: item.tooltip ?? item.label,
      excludeSemantics: true,
      child: showLabel
          ? FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 44),
                padding: const EdgeInsets.symmetric(horizontal: Space.lg),
              ),
              onPressed: item.onPressed,
              icon: Icon(item.icon, size: 20),
              label: Text(item.label, maxLines: 1),
            )
          : IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: item.onPressed,
              icon: Icon(item.icon, size: 22),
            ),
    ),
  );
}

/// Two or three sections side by side in a ruled box; the selected one is
/// filled with ink. Used in the header to switch Mail and Calendar.
class SectionSwitch extends StatelessWidget {
  const SectionSwitch({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;

  /// May be outside [labels] (no section selected).
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.base),
      side: BorderSide(color: scheme.outlineVariant),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: Material(
          shape: shape,
          color: scheme.surface,
          clipBehavior: Clip.antiAlias,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < labels.length; i++) ...[
                Semantics(
                  button: true,
                  selected: i == selected,
                  child: InkWell(
                    onTap: () => onSelected(i),
                    child: AnimatedContainer(
                      duration: Motion.fast,
                      height: 40,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                      color: i == selected
                          ? scheme.onSurface
                          : Colors.transparent,
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: i == selected
                              ? scheme.surface
                              : scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
