import 'package:material_ui/material_ui.dart';

import '../shuyo_text_styles.dart';
import '../theme/shuyo_theme.dart';
import 'adaptive_layout.dart';

/// Apple HIG 2-column Master-Detail Split View container.
///
/// Renders [master] and [detail] side by side whenever available width meets
/// [breakpoint]; otherwise renders [master] alone so compact / narrow split
/// windows seamlessly fall back to stacked navigation.
class ShuYoMasterDetailLayout extends StatelessWidget {
  const ShuYoMasterDetailLayout({
    super.key,
    required this.master,
    required this.detail,
    this.breakpoint = 820,
    this.masterMinWidth = 300,
    this.masterMaxWidth = 380,
    this.masterFraction = 0.34,
    this.dividerColor,
  });

  final Widget master;
  final Widget detail;
  final double breakpoint;
  final double masterMinWidth;
  final double masterMaxWidth;
  final double masterFraction;
  final Color? dividerColor;

  static bool canSplit(BuildContext context, {double breakpoint = 820}) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= breakpoint &&
        size.height >= ShuYoLayout.regularMinHeight;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final windowHeight = MediaQuery.sizeOf(context).height;
        final split = constraints.maxWidth >= breakpoint &&
            windowHeight >= ShuYoLayout.regularMinHeight;
        if (!split) {
          return master;
        }
        final masterWidth = ShuYoLayout.masterPaneWidth(
          constraints.maxWidth,
          minWidth: masterMinWidth,
          maxWidth: masterMaxWidth,
          fraction: masterFraction,
        );
        final colors = context.shuyoColors;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: masterWidth, child: master),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: dividerColor ?? colors.border,
            ),
            Expanded(child: detail),
          ],
        );
      },
    );
  }
}

/// Clean Apple HIG placeholder shown in the secondary pane of a Split View
/// when nothing is selected yet.
class ShuYoSplitEmptyState extends StatelessWidget {
  const ShuYoSplitEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 42, color: colors.textMuted),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style:
                    ShuYoTextStyles.sectionTitle(color: colors.textSecondary),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style:
                      ShuYoTextStyles.bodyCompact(color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
