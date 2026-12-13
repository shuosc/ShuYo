import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/client_backend_constants.dart';
import '../../data/models/client_backend.dart';
import '../navigation/shuyo_internal_link_router.dart';
import '../shuyo_text_styles.dart';
import '../theme/shuyo_theme.dart';
import 'shuyo_markdown_content.dart';

enum AnnouncementDialogAction { readLater, acknowledged, viewDetail }

/// Pure Google Material Design 3 basic text dialog:
/// - 28dp rounded surface, zero outer border, zero dividers, zero decorative dots/badges
/// - 24dp breathing room, left-aligned title, scrollable content, right-aligned TextButtons
class ShuyoRichDialogFrame extends StatelessWidget {
  const ShuyoRichDialogFrame({
    super.key,
    required this.title,
    this.subtitle,
    required this.body,
    required this.actions,
    this.leadingAction,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final Widget? leadingAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final isLight = colors.brightness == Brightness.light;
    final surface = isLight ? Colors.white : colors.surface;
    final screen = MediaQuery.sizeOf(context);
    final maxHeight = (screen.height * 0.76).clamp(280.0, 620.0);
    final trimmedSubtitle = subtitle?.trim() ?? '';

    return Dialog(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      elevation: isLight ? 6 : 3,
      shadowColor: Colors.black.withValues(alpha: isLight ? 0.12 : 0.4),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: 280,
          maxWidth: 420,
          maxHeight: maxHeight,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: ShuYoTextStyles.title(
                      color: colors.textPrimary,
                      size: 17,
                      height: 1.32,
                      weight: FontWeight.w600,
                    ),
                  ),
                  if (trimmedSubtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      trimmedSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textMuted,
                        fontSize: 12.5,
                        height: 1.3,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
                child: body,
              ),
            ),
            if (actions.isNotEmpty || leadingAction != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: _M3DialogActionBar(
                  leadingAction: leadingAction,
                  actions: actions,
                ),
              )
            else
              const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _M3DialogActionBar extends StatelessWidget {
  const _M3DialogActionBar({
    required this.leadingAction,
    required this.actions,
  });

  final Widget? leadingAction;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (leadingAction == null) {
      return OverflowBar(
        alignment: MainAxisAlignment.end,
        spacing: 4,
        overflowSpacing: 4,
        overflowAlignment: OverflowBarAlignment.end,
        children: actions,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final trailing = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              actions[i],
            ],
          ],
        );

        if (constraints.maxWidth < 290) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: trailing,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: leadingAction!,
              ),
            ],
          );
        }

        return Row(
          children: [
            leadingAction!,
            const Spacer(),
            trailing,
          ],
        );
      },
    );
  }
}

/// Standard M3 primary text action for basic dialogs.
ButtonStyle shuyoDialogPrimaryStyle(ShuYoColors colors) {
  return TextButton.styleFrom(
    foregroundColor: colors.accent,
    disabledForegroundColor: colors.textMuted,
    shape: const StadiumBorder(),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    minimumSize: const Size(0, 40),
    textStyle: const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
    ),
  );
}

/// Standard M3 secondary text action for basic dialogs.
ButtonStyle shuyoDialogSecondaryStyle(
  ShuYoColors colors, {
  bool muted = false,
}) {
  return TextButton.styleFrom(
    foregroundColor: muted ? colors.textMuted : colors.textSecondary,
    shape: const StadiumBorder(),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    minimumSize: const Size(0, 40),
    textStyle: TextStyle(
      fontSize: muted ? 13 : 14,
      fontWeight: FontWeight.w500,
    ),
  );
}

Future<AnnouncementDialogAction> showAnnouncementNoticeDialog(
  BuildContext context, {
  required ClientAnnouncement announcement,
  Uri? baseUri,
  ShuyoInternalRouteHandler? onInternalRoute,
  bool showDetailAction = true,
}) async {
  final result = await showDialog<AnnouncementDialogAction>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _AnnouncementNoticeDialog(
      announcement: announcement,
      baseUri: baseUri ?? Uri.parse(ClientBackendConstants.baseUrl),
      onInternalRoute: onInternalRoute,
    ),
  );
  return result ?? AnnouncementDialogAction.readLater;
}

class _AnnouncementNoticeDialog extends StatefulWidget {
  const _AnnouncementNoticeDialog({
    required this.announcement,
    required this.baseUri,
    required this.onInternalRoute,
  });

  final ClientAnnouncement announcement;
  final Uri baseUri;
  final ShuyoInternalRouteHandler? onInternalRoute;

  @override
  State<_AnnouncementNoticeDialog> createState() =>
      _AnnouncementNoticeDialogState();
}

class _AnnouncementNoticeDialogState extends State<_AnnouncementNoticeDialog> {
  Timer? _timer;
  late int _remainingSeconds;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.announcement.confirmDelaySeconds;
    if (_remainingSeconds > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          _remainingSeconds -= 1;
          if (_remainingSeconds <= 0) {
            _remainingSeconds = 0;
            _timer?.cancel();
            _timer = null;
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final announcement = widget.announcement;
    final canAcknowledge = _remainingSeconds <= 0;
    final ackLabel = canAcknowledge ? '知道了' : '知道了（$_remainingSeconds）';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(AnnouncementDialogAction.readLater);
        }
      },
      child: ShuyoRichDialogFrame(
        title: announcement.title,
        body: ShuyoMarkdownContent(
          data: announcement.content,
          baseUri: widget.baseUri,
          compact: true,
          onInternalRoute: widget.onInternalRoute == null
              ? null
              : (route) async {
                  Navigator.of(context)
                      .pop(AnnouncementDialogAction.acknowledged);
                  return widget.onInternalRoute!(route);
                },
        ),
        actions: [
          TextButton(
            style: shuyoDialogSecondaryStyle(colors),
            onPressed: () => Navigator.of(context)
                .pop(AnnouncementDialogAction.readLater),
            child: const Text('稍后再看'),
          ),
          TextButton(
            style: shuyoDialogPrimaryStyle(colors),
            onPressed: canAcknowledge
                ? () => Navigator.of(context)
                    .pop(AnnouncementDialogAction.acknowledged)
                : null,
            child: Text(ackLabel),
          ),
        ],
      ),
    );
  }
}
