import 'package:material_ui/material_ui.dart';

import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/shuyo_theme.dart';

class HomeStyleCard extends StatelessWidget {
  const HomeStyleCard({
    super.key,
    required this.expanded,
    required this.selected,
    required this.onTap,
  });

  final bool expanded;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final label = expanded ? '标题样式' : '默认样式';
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      enabled: onTap != null,
      child: Material(
        color: colors.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? colors.accent : colors.borderStrong,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              ExcludeSemantics(
                child: SizedBox(
                  height: 88,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: FittedBox(child: _preview(colors)),
                  ),
                ),
              ),
              Ink(
                color: selected ? colors.accentSoft : colors.surface,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: selected ? colors.accent : colors.textTertiary,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(label,
                          style: ShuYoTextStyles.theme.titleSmall?.copyWith(
                            color: selected
                                ? colors.onAccentSoft
                                : colors.textPrimary,
                          )),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _preview(ShuYoColors colors) {
    Widget line(double width, double height, Color color) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(4)),
        );

    final account = Row(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            line(expanded ? 74 : 40, expanded ? 7 : 4, colors.textPrimary),
            const SizedBox(height: 5),
            line(expanded ? 42 : 58, 3, colors.textTertiary),
          ],
        ),
        const Spacer(),
        Icon(Icons.account_circle_outlined,
            size: expanded ? 19 : 14, color: colors.textPrimary),
      ],
    );
    Widget module(IconData icon, double width) => Row(
          children: [
            Icon(icon, size: 12, color: colors.textSecondary),
            const SizedBox(width: 6),
            line(width, 4, colors.textSecondary),
            const Spacer(),
            Icon(Icons.chevron_right, size: 11, color: colors.textTertiary),
          ],
        );

    return SizedBox(
      width: 136,
      child: Column(
        children: [
          if (expanded)
            Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8), child: account),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              children: [
                if (!expanded) ...[account, const SizedBox(height: 10)],
                module(Icons.calendar_today_outlined, 52),
                const SizedBox(height: 10),
                module(Icons.credit_card_outlined, 32),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
