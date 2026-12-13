import 'package:material_ui/material_ui.dart';

import '../../data/models/client_backend.dart';
import '../theme/shuyo_theme.dart';

/// Standard full-bleed Google Material Banner:
/// - Edge-to-edge neutral tonal surface
/// - Single 20dp semantic outline icon, concise text, inline M3 TextButtons
class UrgentNoticeBanner extends StatelessWidget {
  const UrgentNoticeBanner({
    super.key,
    required this.announcement,
    required this.onTap,
    this.onDismiss,
  });

  final ClientAnnouncement announcement;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final summary = announcement.displaySummary;
    final hasSummary = summary.isNotEmpty && summary != announcement.title;
    final showDismiss = announcement.bannerDismissible && onDismiss != null;

    return Material(
      color: colors.surfaceAlt,
      child: InkWell(
        key: ValueKey('urgent-notice-banner-${announcement.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                size: 20,
                color: colors.danger,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      announcement.title,
                      maxLines: hasSummary ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                    if (hasSummary)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  foregroundColor: colors.accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('查看'),
              ),
              if (showDismiss)
                TextButton(
                  key: ValueKey('urgent-notice-dismiss-${announcement.id}'),
                  onPressed: onDismiss,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  child: const Text('关闭'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
