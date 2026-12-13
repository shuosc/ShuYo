import 'dart:async';

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/adaptive_layout.dart';
import '../navigation/shuyo_internal_link_router.dart';
import '../navigation/shuyo_route.dart';
import '../theme/shuyo_theme.dart';
import 'fullscreen_image_page.dart';
import 'legacy_material_bridge.dart';

@visibleForTesting
const shuyoTipImagePlaceholderKey = ValueKey('shuyo-tip-image-placeholder');

class ShuyoMarkdownContent extends StatelessWidget {
  const ShuyoMarkdownContent({
    super.key,
    required this.data,
    required this.baseUri,
    this.selectable = true,
    this.compact = false,
    this.onInternalRoute,
    this.onLinkActivated,
  });

  final String data;
  final Uri baseUri;
  final bool selectable;
  final bool compact;
  final ShuyoInternalRouteHandler? onInternalRoute;
  final VoidCallback? onLinkActivated;

  static final _allowedImagePath = RegExp(
    r'^/api/v1/(?:tips|content)/images/[0-9a-f-]{36}\.(png|jpg|webp)$',
  );

  Uri? _safeImage(Uri source) {
    final uri = baseUri.resolveUri(source);
    if (uri.scheme != 'https' ||
        uri.host != baseUri.host ||
        !_allowedImagePath.hasMatch(uri.path)) {
      return null;
    }
    return uri;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final bodySize = compact ? 14.0 : 15.0;
    final bodyColor = compact ? colors.textSecondary : colors.textPrimary;
    final styleSheet = MarkdownStyleSheet(
      p: TextStyle(
        color: bodyColor,
        fontSize: bodySize,
        height: compact ? 1.58 : 1.62,
      ),
      pPadding: EdgeInsets.only(bottom: compact ? 8 : 10),
      h1: TextStyle(
        color: colors.textPrimary,
        fontSize: compact ? 15.5 : 17.5,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      h2: TextStyle(
        color: colors.textPrimary,
        fontSize: compact ? 14.8 : 16.0,
        fontWeight: FontWeight.w600,
        height: 1.35,
      ),
      h3: TextStyle(
        color: colors.textPrimary,
        fontSize: compact ? 14.2 : 15.0,
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
      strong: TextStyle(
        color: colors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      a: TextStyle(
        color: colors.accent,
        decoration: TextDecoration.underline,
        decorationColor: colors.accent.withValues(alpha: 0.5),
      ),
      listBullet: TextStyle(
        color: colors.textSecondary,
        fontSize: bodySize,
        height: 1.55,
      ),
      blockquote: TextStyle(
        color: colors.textSecondary,
        fontSize: bodySize - 0.5,
        height: 1.55,
      ),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      blockquoteDecoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(color: colors.accent, width: 3),
        ),
      ),
      code: TextStyle(
        color: colors.textPrimary,
        backgroundColor: colors.surfaceAlt,
        fontSize: bodySize - 1.5,
        fontFamily: 'monospace',
      ),
      codeblockPadding: const EdgeInsets.all(12),
      codeblockDecoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.border)),
      ),
    );

    return LegacyMaterialBridge(
      child: MarkdownBody(
        data: data,
        selectable: selectable,
        styleSheet: styleSheet,
        contextMenuBuilder: (_, editableTextState) =>
            AdaptiveTextSelectionToolbar.editableText(
          editableTextState: editableTextState,
        ),
        imageBuilder: (uri, title, alt) {
          final safe = _safeImage(uri);
          if (safe == null) return const Text('图片地址不可用');
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: GestureDetector(
              onTap: () => Navigator.of(context).push<void>(
                shuyoRoute(
                  builder: (_) => FullscreenImagePage(url: safe.toString()),
                ),
              ),
              child: AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    safe.toString(),
                    fit: BoxFit.cover,
                    cacheWidth: _imageDecodeWidth(context),
                    frameBuilder:
                        (context, child, frame, wasSynchronouslyLoaded) {
                      if (wasSynchronouslyLoaded || frame != null) {
                        return child;
                      }
                      return Container(
                        key: shuyoTipImagePlaceholderKey,
                        height: 180,
                        alignment: Alignment.center,
                        color: colors.surfaceAlt,
                        child: Icon(
                          Icons.image_outlined,
                          size: 22,
                          color: colors.textMuted,
                        ),
                      );
                    },
                    errorBuilder: (context, error, stack) {
                      return Container(
                        height: 120,
                        alignment: Alignment.center,
                        color: colors.surfaceAlt,
                        child: Text(
                          '图片加载失败',
                          style: TextStyle(color: colors.textTertiary),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
        },
        onTapLink: (text, href, title) {
          unawaited(_handleLinkTap(context, href));
        },
      ),
    );
  }

  Future<void> _handleLinkTap(BuildContext context, String? href) async {
    final opened = await ShuyoLinkLauncher.open(
      context,
      href,
      onInternalRoute: onInternalRoute,
    );
    if (opened) {
      onLinkActivated?.call();
    }
  }

  int _imageDecodeWidth(BuildContext context) {
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final contentWidth = usesExpandedLayout(context)
        ? viewportWidth.clamp(0.0, ShuYoLayout.contentMaxWidth)
        : viewportWidth;
    final logicalWidth = (contentWidth - 40).clamp(120.0, 900.0);
    final pixels =
        (logicalWidth * MediaQuery.devicePixelRatioOf(context)).round();
    return pixels < 1 ? 1 : pixels;
  }
}
