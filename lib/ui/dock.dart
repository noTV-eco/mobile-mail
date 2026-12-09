import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// One section in the [MailDock] (and the tablet rail).
class DockDestination {
  const DockDestination(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// The screen's primary action, carried by the dock (compose, new event).
class DockAction {
  const DockAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
}

/// Floating bottom dock for phones: three sections on the left and the
/// primary action as an ink pill on the right. The pill shows its label
/// while the list is at rest and shrinks to an icon while scrolling.
class MailDock extends StatelessWidget {
  const MailDock({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.action,
    this.actionExtended = true,
  });

  final List<DockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final DockAction? action;
  final bool actionExtended;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          Space.md,
          0,
          Space.md,
          math.max(bottom, Space.md),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: dark ? .35 : .07),
                blurRadius: 18,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: MailColors.of(context).dock,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(26),
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: dark ? 1 : .6),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              height: 68,
              child: LayoutBuilder(
                builder: (context, c) {
                  final extended = actionExtended && c.maxWidth >= 340;
                  return Row(
                    children: [
                      const SizedBox(width: Space.xs),
                      for (var i = 0; i < destinations.length; i++)
                        Expanded(
                          child: _DockItem(
                            destination: destinations[i],
                            selected: i == selectedIndex,
                            onTap: () => onSelected(i),
                          ),
                        ),
                      AnimatedSize(
                        duration: Motion.medium,
                        curve: Motion.emphasized,
                        child: action == null
                            ? const SizedBox(width: Space.xs)
                            : Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  Space.xs,
                                  0,
                                  Space.sm,
                                  0,
                                ),
                                child: DockActionButton(
                                  action: action!,
                                  extended: extended,
                                ),
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });
  final DockDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        highlightShape: BoxShape.rectangle,
        borderRadius: BorderRadius.circular(Radii.lg),
        containedInkWell: true,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: Motion.fast,
              transitionBuilder: (c, a) => ScaleTransition(
                scale: Tween(begin: .8, end: 1.0).animate(a),
                child: FadeTransition(opacity: a, child: c),
              ),
              child: Icon(
                selected ? destination.selectedIcon : destination.icon,
                key: ValueKey(selected),
                color: color,
                size: 24,
              ),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                destination.label,
                maxLines: 1,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: Motion.medium,
              curve: Motion.emphasized,
              width: selected ? 18 : 0,
              height: 3,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ink pill for the primary action; used by the dock and the tablet rail.
class DockActionButton extends StatelessWidget {
  const DockActionButton({
    super.key,
    required this.action,
    this.extended = true,
  });
  final DockAction action;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: action.label,
      child: Semantics(
        button: true,
        excludeSemantics: true,
        child: Material(
          color: scheme.primary,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: action.onPressed,
            child: SizedBox(
              height: 52,
              child: AnimatedSwitcher(
                duration: Motion.fast,
                child: Padding(
                  key: ValueKey(action.label),
                  padding: EdgeInsets.symmetric(
                    horizontal: extended ? Space.lg + 2 : 14,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(action.icon, color: scheme.onPrimary, size: 22),
                      AnimatedSize(
                        duration: Motion.medium,
                        curve: Motion.emphasized,
                        child: extended
                            ? Padding(
                                padding: const EdgeInsets.only(left: Space.sm),
                                child: Text(
                                  action.label,
                                  maxLines: 1,
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        color: scheme.onPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
