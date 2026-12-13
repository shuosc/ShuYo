import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/client_app_info.dart';
import '../../core/client_backend_constants.dart';
import '../../data/repositories/client_backend_repository.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/navigation/shuyo_internal_link_router.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/shuyo_theme.dart';
import '../../shared/user_error_message.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/shuyo_markdown_content.dart';

class ChangelogPage extends StatefulWidget {
  const ChangelogPage({
    super.key,
    required this.repository,
    this.onInternalRoute,
    this.baseUri,
  });

  final ClientBackendRepository repository;
  final ShuyoInternalRouteHandler? onInternalRoute;
  final Uri? baseUri;

  @override
  State<ChangelogPage> createState() => _ChangelogPageState();
}

class _ChangelogPageState extends State<ChangelogPage> {
  late Future<ClientReleasesLoad> _future = widget.repository.loadReleases();

  Future<void> _refresh() async {
    final next = widget.repository.loadReleases();
    setState(() => _future = next);
    try {
      await next;
    } on Object {
      // Handled by FutureBuilder.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.shuyoColors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final baseUri = widget.baseUri ?? Uri.parse(ClientBackendConstants.baseUrl);

    return Scaffold(
      appBar: AppBar(title: const Text('更新日志')),
      body: ShuYoReadablePane(
        maxWidth: ShuYoLayout.contentMaxWidth,
        child: FutureBuilder<ClientReleasesLoad>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return EmptyState(
                icon: Icons.error_outline,
                title: '加载失败',
                message: UserErrorMessage.format(
                  snapshot.error!,
                  fallback: '更新日志加载失败，请稍后重试',
                ),
                action: TextButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                ),
              );
            }
            final loaded = snapshot.data!;
            if (loaded.items.isEmpty) {
              return RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 96),
                    EmptyState(
                      icon: Icons.history_rounded,
                      title: '暂无更新日志',
                      message: '下拉刷新',
                    ),
                  ],
                ),
              );
            }
            return Column(
              children: [
                if (loaded.fromCache)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Text(
                      loaded.message ?? '',
                      style: TextStyle(color: colors.textSecondary),
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        16,
                        16,
                        16,
                        28 + bottomInset,
                      ),
                      itemCount: loaded.items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        final release = loaded.items[index];
                        final isCurrent =
                            release.build == ClientAppInfo.buildNumber ||
                                release.version == ClientAppInfo.version;
                        return Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isCurrent ? colors.accent : colors.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      release.title.trim().isNotEmpty
                                          ? release.title
                                          : 'ShuYo ${release.version}',
                                      style: ShuYoTextStyles.title(
                                        color: colors.textPrimary,
                                        size: 16.5,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (isCurrent)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.accentSoft,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '当前版本',
                                        style: TextStyle(
                                          color: colors.onAccentSoft,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  '版本 ${release.version}（${release.build}）',
                                  if (release.publishedAt != null)
                                    _formatDate(release.publishedAt!),
                                ].join(' · '),
                                style: TextStyle(
                                  color: colors.textMuted,
                                  fontSize: 12.5,
                                ),
                              ),
                              if (release.changelog.trim().isNotEmpty) ...[
                                const SizedBox(height: 12),
                                ShuyoMarkdownContent(
                                  data: release.changelog,
                                  baseUri: baseUri,
                                  compact: true,
                                  onInternalRoute: widget.onInternalRoute,
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }
}
