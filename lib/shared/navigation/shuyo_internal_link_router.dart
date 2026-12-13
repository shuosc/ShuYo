import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/shuyo_theme.dart';

typedef ShuyoInternalRouteHandler = Future<bool> Function(String route);

class ShuyoLinkLauncher {
  const ShuyoLinkLauncher._();

  static const allowedInternalRoutes = <String>{
    'schedule',
    'progress',
    'rate',
    'campus-card',
    'classroom',
    'library',
    'campus-map',
    'otp',
    'notifications/announcements',
    'notifications/tips',
    'settings/webvpn',
    'settings/feedback',
    'settings/about',
    'settings/changelog',
  };

  static String? parseInternalRoute(String href) {
    final trimmed = href.trim();
    if (!trimmed.startsWith('shuyo://')) return null;
    final normalized =
        trimmed.substring('shuyo://'.length).replaceAll(RegExp(r'^/+|/+$'), '');
    if (!allowedInternalRoutes.contains(normalized)) return null;
    return normalized;
  }

  static bool isTrustedExternalUri(Uri uri) {
    if (uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    if (host == 'shuyo.work' || host.endsWith('.shuyo.work')) return true;
    if (host == 'shu.edu.cn' || host.endsWith('.shu.edu.cn')) return true;
    if (host == 'apps.apple.com') return true;
    if (host == 'github.com' &&
        uri.path.toLowerCase().startsWith('/shuosc')) {
      return true;
    }
    return false;
  }

  static Future<bool> open(
    BuildContext context,
    String? rawHref, {
    ShuyoInternalRouteHandler? onInternalRoute,
    Future<bool> Function(Uri uri)? externalLauncher,
  }) async {
    final href = (rawHref ?? '').trim();
    if (href.isEmpty) return false;

    final internalRoute = parseInternalRoute(href);
    if (internalRoute != null) {
      if (onInternalRoute != null) {
        return onInternalRoute(internalRoute);
      }
      return false;
    }
    if (href.startsWith('shuyo://')) {
      _showMessage(context, '链接不可用');
      return false;
    }

    final uri = Uri.tryParse(href);
    if (uri == null) {
      _showMessage(context, '链接不可用');
      return false;
    }

    if (uri.scheme == 'mailto') {
      final launched = await _launchExternal(uri, externalLauncher);
      if (!launched && context.mounted) {
        _showMessage(context, '无法打开链接');
      }
      return launched;
    }

    if (uri.scheme != 'https' || uri.host.isEmpty) {
      _showMessage(context, '链接不可用');
      return false;
    }

    if (!isTrustedExternalUri(uri)) {
      final confirmed = await _confirmExternalHost(context, uri);
      if (!confirmed || !context.mounted) return false;
    }

    final launched = await _launchExternal(uri, externalLauncher);
    if (!launched && context.mounted) {
      _showMessage(context, '无法打开链接');
    }
    return launched;
  }

  static Future<bool> _launchExternal(
    Uri uri,
    Future<bool> Function(Uri uri)? customLauncher,
  ) async {
    if (customLauncher != null) return customLauncher(uri);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }

  static Future<bool> _confirmExternalHost(
    BuildContext context,
    Uri uri,
  ) async {
    final colors = context.shuyoColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('打开外部链接'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('即将使用系统浏览器访问以下网站，请确认来源可信：'),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceAlt,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.border),
              ),
              child: Text(
                uri.host,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('继续打开'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  static void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }
}
