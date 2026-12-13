import 'package:material_ui/material_ui.dart';

import '../shuyo_text_styles.dart';
import '../theme/shuyo_theme.dart';

class AppHeader extends StatelessWidget {
  const AppHeader({
    super.key,
    required this.title,
    required this.onNotification,
    this.hasUnreadNotification = false,
    this.showSettings = false,
    this.onSettings,
  });

  final String title;
  final VoidCallback onNotification;
  final bool hasUnreadNotification;
  final bool showSettings;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: IconButton(
              tooltip: '通知',
              onPressed: onNotification,
              icon: _NotificationBellIcon(
                hasUnread: hasUnreadNotification,
                badgeColor: colors.danger,
              ),
            ),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ShuYoTextStyles.headerTitle(color: colors.textPrimary),
              ),
            ),
          ),
          if (showSettings)
            IconButton(
              tooltip: '设置',
              onPressed: onSettings,
              icon: const Icon(Icons.settings_outlined),
            )
          else
            const SizedBox(width: 48),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _NotificationBellIcon extends StatelessWidget {
  const _NotificationBellIcon({
    required this.hasUnread,
    required this.badgeColor,
  });

  final bool hasUnread;
  final Color badgeColor;

  @override
  Widget build(BuildContext context) {
    if (!hasUnread) return const Icon(Icons.notifications_none);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        const Icon(Icons.notifications_none),
        Positioned(
          top: -1,
          right: -1,
          child: Container(
            key: const ValueKey('notification-unread-dot'),
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: badgeColor,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ],
    );
  }
}
