import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/client_app_info.dart';
import '../../core/client_backend_constants.dart';
import '../../data/models/client_backend.dart';
import '../../data/services/android_app_updater.dart';
import '../../data/services/app_store_version_service.dart';
import '../navigation/shuyo_internal_link_router.dart';
import '../theme/shuyo_theme.dart';
import 'shuyo_markdown_content.dart';
import 'shuyo_rich_dialog.dart';

enum UpdateDialogOutcome {
  startedInAppUpdate,
  openedExternalDownload,
  minimized,
  snoozed,
  skipped,
  dismissed,
}

Future<UpdateDialogOutcome> showReleaseUpdatePrompt(
  BuildContext context, {
  required ClientReleaseInfo release,
  required ClientUpdatePolicyInfo policy,
  required bool isForced,
  required bool manual,
  AndroidAppUpdater? androidUpdater,
  String? resolvedAppStoreUrl,
  Uri? baseUri,
  ShuyoInternalRouteHandler? onInternalRoute,
  Future<void> Function(String url)? onOpenExternalUrl,
}) async {
  final outcome = await showDialog<UpdateDialogOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _ReleaseUpdateDialog(
      release: release,
      policy: policy,
      isForced: isForced,
      manual: manual,
      androidUpdater: androidUpdater,
      resolvedAppStoreUrl: resolvedAppStoreUrl,
      baseUri: baseUri ?? Uri.parse(ClientBackendConstants.baseUrl),
      onInternalRoute: onInternalRoute,
      onOpenExternalUrl: onOpenExternalUrl,
    ),
  );
  return outcome ?? UpdateDialogOutcome.dismissed;
}

class _ReleaseUpdateDialog extends StatefulWidget {
  const _ReleaseUpdateDialog({
    required this.release,
    required this.policy,
    required this.isForced,
    required this.manual,
    required this.androidUpdater,
    required this.resolvedAppStoreUrl,
    required this.baseUri,
    required this.onInternalRoute,
    required this.onOpenExternalUrl,
  });

  final ClientReleaseInfo release;
  final ClientUpdatePolicyInfo policy;
  final bool isForced;
  final bool manual;
  final AndroidAppUpdater? androidUpdater;
  final String? resolvedAppStoreUrl;
  final Uri baseUri;
  final ShuyoInternalRouteHandler? onInternalRoute;
  final Future<void> Function(String url)? onOpenExternalUrl;

  @override
  State<_ReleaseUpdateDialog> createState() => _ReleaseUpdateDialogState();
}

class _ReleaseUpdateDialogState extends State<_ReleaseUpdateDialog> {
  bool _checkingInAppSupport = false;
  bool _canUseInAppUpdate = false;

  bool get _isIos => widget.policy.platform == 'ios';

  String get _targetVersion =>
      widget.release.versionForPlatform(widget.policy.platform);

  String get _iosUrl {
    if (widget.release.ios.noDownloadLink) return '';
    if (widget.resolvedAppStoreUrl != null &&
        widget.resolvedAppStoreUrl!.trim().isNotEmpty) {
      return widget.resolvedAppStoreUrl!.trim();
    }
    return widget.release.ios.appStoreUrl.trim();
  }

  String get _androidBrowserUrl =>
      widget.release.android.primaryBrowserDownloadUrl;

  @override
  void initState() {
    super.initState();
    widget.androidUpdater?.addListener(_onUpdaterChanged);
    if (!_isIos && widget.androidUpdater != null) {
      unawaited(_detectInAppSupport());
    }
  }

  @override
  void dispose() {
    widget.androidUpdater?.removeListener(_onUpdaterChanged);
    super.dispose();
  }

  void _onUpdaterChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _detectInAppSupport() async {
    final updater = widget.androidUpdater;
    if (updater == null) return;
    setState(() => _checkingInAppSupport = true);
    try {
      final artifact = await updater.resolveInstallableArtifact(
        widget.release,
        allowedDownloadHosts: widget.policy.allowedDownloadHosts,
      );
      if (mounted) {
        setState(() => _canUseInAppUpdate = artifact != null);
      }
    } finally {
      if (mounted) setState(() => _checkingInAppSupport = false);
    }
  }

  Future<void> _openBrowserUrl(String url) async {
    if (url.trim().isEmpty) return;
    final opener = widget.onOpenExternalUrl;
    if (opener != null) {
      await opener(url);
    } else {
      await ShuyoLinkLauncher.open(context, url);
    }
  }

  Future<void> _handlePrimaryAction() async {
    if (_isIos) {
      final url = _iosUrl;
      if (url.isNotEmpty) {
        await _openBrowserUrl(url);
        if (!mounted) return;
        if (!widget.isForced) {
          Navigator.of(context).pop(UpdateDialogOutcome.openedExternalDownload);
        }
      } else if (!widget.isForced) {
        Navigator.of(context).pop(UpdateDialogOutcome.snoozed);
      }
      return;
    }

    final updater = widget.androidUpdater;
    if (_canUseInAppUpdate && updater != null) {
      await updater.startUpdate(
        release: widget.release,
        policy: widget.policy,
        isForced: widget.isForced,
      );
      return;
    }

    final browserUrl = _androidBrowserUrl;
    if (browserUrl.isNotEmpty) {
      await _openBrowserUrl(browserUrl);
      if (!mounted) return;
      if (!widget.isForced) {
        Navigator.of(context).pop(UpdateDialogOutcome.openedExternalDownload);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final updater = widget.androidUpdater;
    final dlState = (!_isIos && updater != null &&
            updater.state.release?.id == widget.release.id)
        ? updater.state
        : const AndroidUpdateState();
    final inProgressFlow = dlState.stage != AndroidUpdateStage.idle;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || widget.isForced) return;
        if (dlState.stage == AndroidUpdateStage.downloading) {
          updater?.minimizeToBackground();
          Navigator.of(context).pop(UpdateDialogOutcome.minimized);
          return;
        }
        Navigator.of(context).pop(UpdateDialogOutcome.snoozed);
      },
      child: ShuyoRichDialogFrame(
        title: widget.release.title.trim().isNotEmpty
            ? widget.release.title.trim()
            : 'ShuYo $_targetVersion',
        subtitle: '${ClientAppInfo.version} → $_targetVersion',
        body: inProgressFlow
            ? _buildDownloadBody(context, dlState)
            : _buildChangelogBody(context),
        leadingAction:
            inProgressFlow ? null : _buildIdleLeadingAction(context),
        actions: inProgressFlow
            ? _buildDownloadActions(context, dlState)
            : _buildIdleActions(context),
      ),
    );
  }

  Widget _buildChangelogBody(BuildContext context) {
    final colors = context.shuyoColors;
    final changelog = widget.release.changelog.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.isForced) ...[
          Text(
            '当前版本已不再受支持，请更新至最新版本后继续使用。',
            style: TextStyle(
              color: colors.danger,
              fontSize: 13,
              height: 1.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (changelog.isNotEmpty)
          ShuyoMarkdownContent(
            data: changelog,
            baseUri: widget.baseUri,
            compact: true,
            onInternalRoute: widget.isForced ? null : widget.onInternalRoute,
          )
        else
          Text(
            '包含功能优化与问题修复，建议更新至最新版本。',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              height: 1.58,
            ),
          ),
        if (_isIos && _iosUrl.isEmpty) ...[
          const SizedBox(height: 10),
          Text(
            widget.isForced
                ? '请前往 App Store 搜索「ShuYo」完成更新后重新打开应用。'
                : '请前往 App Store 搜索「ShuYo」完成更新。',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDownloadBody(
    BuildContext context,
    AndroidUpdateState dlState,
  ) {
    final colors = context.shuyoColors;
    final progress = dlState.progress;
    final statusLabel = switch (dlState.stage) {
      AndroidUpdateStage.downloading => '正在下载安装包…',
      AndroidUpdateStage.verifying => '正在校验安装包完整性与签名…',
      AndroidUpdateStage.awaitingPermission => '等待系统授权安装更新包…',
      AndroidUpdateStage.permissionDenied =>
        dlState.errorMessage ?? '需要允许 ShuYo 安装更新包，开启后返回即可继续安装',
      AndroidUpdateStage.launchingInstaller => '正在打开系统安装程序…',
      AndroidUpdateStage.readyToInstall => '安装包已就绪，点击下方按钮继续安装',
      AndroidUpdateStage.failed =>
        dlState.errorMessage ?? '下载失败，请重试或改用浏览器下载',
      AndroidUpdateStage.idle => '',
    };

    final percentLabel = dlState.stage == AndroidUpdateStage.downloading &&
            dlState.totalBytes != null &&
            dlState.totalBytes! > 0
        ? '${((progress ?? 0) * 100).round()}%'
        : null;

    final sizeLine = dlState.stage == AndroidUpdateStage.downloading
        ? dlState.totalBytes != null && dlState.totalBytes! > 0
            ? '${formatByteSize(dlState.receivedBytes)} / ${formatByteSize(dlState.totalBytes!)}'
            : '已下载 ${formatByteSize(dlState.receivedBytes)}'
        : null;

    final isError = dlState.stage == AndroidUpdateStage.failed;
    final isPermission = dlState.stage == AndroidUpdateStage.permissionDenied;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                statusLabel,
                style: TextStyle(
                  color: isError
                      ? colors.danger
                      : isPermission
                          ? colors.warning
                          : colors.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                ),
              ),
            ),
            if (percentLabel != null) ...[
              const SizedBox(width: 12),
              Text(
                percentLabel,
                style: TextStyle(
                  color: colors.accent,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
        if (dlState.stage == AndroidUpdateStage.downloading ||
            dlState.stage == AndroidUpdateStage.verifying ||
            dlState.stage == AndroidUpdateStage.launchingInstaller ||
            dlState.stage == AndroidUpdateStage.awaitingPermission) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 4,
              value: dlState.stage == AndroidUpdateStage.downloading
                  ? progress
                  : null,
              backgroundColor: colors.accentSoft,
              color: colors.accent,
            ),
          ),
        ],
        if (sizeLine != null) ...[
          const SizedBox(height: 8),
          Text(
            sizeLine,
            style: TextStyle(
              color: colors.textMuted,
              fontSize: 12.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  Widget? _buildIdleLeadingAction(BuildContext context) {
    if (widget.isForced || widget.manual) return null;
    final colors = context.shuyoColors;
    return TextButton(
      style: shuyoDialogSecondaryStyle(colors, muted: true),
      onPressed: () => Navigator.of(context).pop(UpdateDialogOutcome.skipped),
      child: const Text('跳过此版本'),
    );
  }

  List<Widget> _buildIdleActions(BuildContext context) {
    final colors = context.shuyoColors;
    final primaryLabel = _isIos
        ? (_iosUrl.isNotEmpty ? '前往 App Store' : '知道了')
        : (_canUseInAppUpdate ? '立即更新' : '前往下载');
    final canTriggerPrimary = !_checkingInAppSupport &&
        (_isIos || _canUseInAppUpdate || _androidBrowserUrl.isNotEmpty);

    if (widget.isForced) {
      if (_isIos && _iosUrl.isEmpty) {
        return const [];
      }
      return [
        TextButton(
          style: shuyoDialogPrimaryStyle(colors),
          onPressed: canTriggerPrimary ? _handlePrimaryAction : null,
          child: Text(primaryLabel),
        ),
      ];
    }

    return [
      TextButton(
        style: shuyoDialogSecondaryStyle(colors),
        onPressed: () => Navigator.of(context).pop(UpdateDialogOutcome.snoozed),
        child: const Text('稍后提醒'),
      ),
      TextButton(
        style: shuyoDialogPrimaryStyle(colors),
        onPressed: canTriggerPrimary ? _handlePrimaryAction : null,
        child: Text(primaryLabel),
      ),
    ];
  }

  List<Widget> _buildDownloadActions(
    BuildContext context,
    AndroidUpdateState dlState,
  ) {
    final updater = widget.androidUpdater;
    if (updater == null) return const [];
    final colors = context.shuyoColors;

    switch (dlState.stage) {
      case AndroidUpdateStage.downloading:
        return [
          TextButton(
            style: shuyoDialogSecondaryStyle(colors),
            onPressed: () async {
              final navigator = Navigator.of(context);
              await updater.cancel();
              if (mounted && !widget.isForced) {
                navigator.pop(UpdateDialogOutcome.dismissed);
              }
            },
            child: const Text('取消'),
          ),
          if (!widget.isForced)
            TextButton(
              style: shuyoDialogPrimaryStyle(colors),
              onPressed: () {
                updater.minimizeToBackground();
                Navigator.of(context).pop(UpdateDialogOutcome.minimized);
              },
              child: const Text('后台下载'),
            ),
        ];
      case AndroidUpdateStage.verifying:
      case AndroidUpdateStage.awaitingPermission:
      case AndroidUpdateStage.launchingInstaller:
        return const [];
      case AndroidUpdateStage.permissionDenied:
        return [
          if (_androidBrowserUrl.isNotEmpty)
            TextButton(
              style: shuyoDialogSecondaryStyle(colors),
              onPressed: () => _openBrowserUrl(_androidBrowserUrl),
              child: const Text('浏览器下载'),
            ),
          TextButton(
            style: shuyoDialogPrimaryStyle(colors),
            onPressed: updater.requestPermissionAndInstall,
            child: const Text('去授权并安装'),
          ),
        ];
      case AndroidUpdateStage.readyToInstall:
        return [
          if (!widget.isForced)
            TextButton(
              style: shuyoDialogSecondaryStyle(colors),
              onPressed: () =>
                  Navigator.of(context).pop(UpdateDialogOutcome.dismissed),
              child: const Text('稍后安装'),
            ),
          TextButton(
            style: shuyoDialogPrimaryStyle(colors),
            onPressed: updater.triggerInstallFromReady,
            child: const Text('立即安装'),
          ),
        ];
      case AndroidUpdateStage.failed:
        return [
          if (_androidBrowserUrl.isNotEmpty)
            TextButton(
              style: shuyoDialogSecondaryStyle(colors),
              onPressed: () async {
                final navigator = Navigator.of(context);
                await _openBrowserUrl(_androidBrowserUrl);
                if (mounted && !widget.isForced) {
                  updater.reset();
                  navigator.pop(UpdateDialogOutcome.openedExternalDownload);
                }
              },
              child: const Text('浏览器下载'),
            ),
          TextButton(
            style: shuyoDialogPrimaryStyle(colors),
            onPressed: () => updater.startUpdate(
              release: widget.release,
              policy: widget.policy,
              isForced: widget.isForced,
            ),
            child: const Text('重试'),
          ),
        ];
      case AndroidUpdateStage.idle:
        return const [];
    }
  }
}

class AndroidUpdateMiniBar extends StatelessWidget {
  const AndroidUpdateMiniBar({
    super.key,
    required this.state,
    required this.onTap,
    required this.onCancel,
  });

  final AndroidUpdateState state;
  final VoidCallback onTap;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final release = state.release;
    if (release == null) return const SizedBox.shrink();
    final ready = state.stage == AndroidUpdateStage.readyToInstall;
    final failed = state.stage == AndroidUpdateStage.failed;
    final pct = state.progress != null
        ? '${(state.progress! * 100).round()}%'
        : '';
    final label = ready
        ? 'ShuYo ${release.version} 已就绪，点击安装'
        : failed
            ? '更新下载失败，点击重试'
            : '正在下载 ShuYo ${release.version} $pct';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                child: Row(
                  children: [
                    Icon(
                      ready
                          ? Icons.download_done_rounded
                          : failed
                              ? Icons.error_outline_rounded
                              : Icons.downloading_rounded,
                      size: 18,
                      color: failed ? colors.danger : colors.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '取消',
                      onPressed: onCancel,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: colors.textMuted,
                      ),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      padding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              if (state.stage == AndroidUpdateStage.downloading ||
                  state.stage == AndroidUpdateStage.verifying)
                LinearProgressIndicator(
                  minHeight: 3,
                  value: state.stage == AndroidUpdateStage.downloading
                      ? state.progress
                      : null,
                  backgroundColor: colors.surfaceMuted,
                  color: colors.accent,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Legacy single-version prompt kept compatible on the clean Material 3 dialog frame.
Future<bool> showClientUpdatePrompt(
  BuildContext context, {
  required ClientUpdateInfo update,
}) async {
  final openDownload = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final colors = dialogContext.shuyoColors;
      return ShuyoRichDialogFrame(
        title: update.updateTitle,
        subtitle: '${ClientAppInfo.version} → ${update.latestVersion}',
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (update.updateMessage.trim().isNotEmpty)
              Text(
                update.updateMessage,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 14,
                  height: 1.58,
                ),
              ),
            if (update.noticeText.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                update.noticeText,
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (!update.forceUpdate)
            TextButton(
              style: shuyoDialogSecondaryStyle(colors),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('稍后提醒'),
            ),
          if (update.hasDownloadUrl)
            TextButton(
              style: shuyoDialogPrimaryStyle(colors),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('立即更新'),
            )
          else
            TextButton(
              style: shuyoDialogPrimaryStyle(colors),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('知道了'),
            ),
        ],
      );
    },
  );
  return openDownload ?? false;
}

Future<bool> showAppStoreUpdatePrompt(
  BuildContext context, {
  required AppStoreVersionInfo update,
  String? changelog,
  Uri? baseUri,
}) async {
  final openAppStore = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final colors = dialogContext.shuyoColors;
      return ShuyoRichDialogFrame(
        title: '发现新版本',
        subtitle: 'App Store · ${ClientAppInfo.version} → ${update.version}',
        body: changelog != null && changelog.trim().isNotEmpty
            ? ShuyoMarkdownContent(
                data: changelog,
                baseUri: baseUri ?? Uri.parse(ClientBackendConstants.baseUrl),
                compact: true,
              )
            : Text(
                'ShuYo ${update.version} 已在 App Store 上架，可前往商店查看并更新。',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 14,
                  height: 1.58,
                ),
              ),
        actions: [
          TextButton(
            style: shuyoDialogSecondaryStyle(colors),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('稍后'),
          ),
          TextButton(
            style: shuyoDialogPrimaryStyle(colors),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('前往 App Store'),
          ),
        ],
      );
    },
  );
  return openAppStore ?? false;
}
