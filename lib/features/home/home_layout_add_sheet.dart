import 'package:material_ui/material_ui.dart';

import '../../data/models/home_layout.dart';
import '../../shared/layout/adaptive_layout.dart';
import '../../shared/layout/adaptive_presentation.dart';
import '../../shared/shuyo_text_styles.dart';
import '../../shared/theme/shuyo_theme.dart';

sealed class HomeLayoutAddAction {
  const HomeLayoutAddAction();
}

final class HomeLayoutRestoreModuleAction extends HomeLayoutAddAction {
  const HomeLayoutRestoreModuleAction(this.module);

  final HomeModule module;
}

final class HomeLayoutAddCardAction extends HomeLayoutAddAction {
  const HomeLayoutAddCardAction();
}

final class HomeLayoutAddDividerAction extends HomeLayoutAddAction {
  const HomeLayoutAddDividerAction();
}

IconData homeModuleIcon(HomeModule module) => switch (module) {
      HomeModule.todayCourse => Icons.event,
      HomeModule.campusCard => Icons.account_balance_wallet_outlined,
      HomeModule.announcements => Icons.developer_board,
      HomeModule.academicCalendar => Icons.calendar_month_outlined,
      HomeModule.emptyClassroom => Icons.location_on,
      HomeModule.libraryBooking => Icons.local_library_outlined,
      HomeModule.campusMap => Icons.map_outlined,
      HomeModule.otp => Icons.password,
    };

Future<HomeLayoutAddAction?> showHomeLayoutAddSheet(
  BuildContext context, {
  required List<HomeModule> hiddenModules,
  required bool isTwoColumn,
}) {
  return showShuYoAdaptiveSheet<HomeLayoutAddAction>(
    context: context,
    maxWidth: ShuYoLayout.formSheetMaxWidth,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final colors = sheetContext.shuyoColors;
      final isForm = ShuYoSheetPresentation.isFormSheetOf(sheetContext);
      const horizontal = ShuYoSheetSurface.horizontalPadding;
      return ShuYoSheetSurface(
        backgroundColor: Colors.transparent,
        topPadding: isForm ? 24 : 0,
        bottomPadding: isForm ? 24 : 20,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontal,
                0,
                isForm ? 14 : horizontal,
                0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      '添加首页内容',
                      style:
                          ShuYoTextStyles.pageTitle(color: colors.textPrimary),
                    ),
                  ),
                  if (isForm)
                    IconButton(
                      tooltip: '关闭',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: Icon(Icons.close,
                          size: 20, color: colors.textSecondary),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Divider(
              height: 1,
              indent: horizontal,
              endIndent: horizontal,
              color: colors.border,
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: horizontal,
                      ),
                      child: Text(
                        '已隐藏的模块',
                        style:
                            ShuYoTextStyles.meta(color: colors.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (hiddenModules.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: horizontal,
                          vertical: 10,
                        ),
                        child: Text(
                          '全部模块已在首页显示',
                          style: ShuYoTextStyles.bodyCompact(
                              color: colors.textMuted),
                        ),
                      )
                    else
                      for (final module in hiddenModules)
                        ListTile(
                          key: ValueKey('home-restore-module:${module.id}'),
                          leading: Icon(
                            homeModuleIcon(module),
                            size: 22,
                            color: colors.textSecondary,
                          ),
                          title: Text(
                            module.title,
                            style:
                                ShuYoTextStyles.body(color: colors.textPrimary),
                          ),
                          trailing: Icon(
                            Icons.add_circle_outline,
                            size: 22,
                            color: colors.accent,
                          ),
                          onTap: () => Navigator.of(sheetContext)
                              .pop(HomeLayoutRestoreModuleAction(module)),
                        ),
                    const SizedBox(height: 12),
                    Divider(
                      height: 1,
                      indent: horizontal,
                      endIndent: horizontal,
                      color: colors.border,
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: horizontal,
                      ),
                      child: Text(
                        '布局元素',
                        style:
                            ShuYoTextStyles.meta(color: colors.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ListTile(
                      key: const ValueKey('home-add-card'),
                      leading: Icon(
                        Icons.view_agenda_outlined,
                        size: 22,
                        color: colors.textSecondary,
                      ),
                      title: Text(
                        '添加新卡片',
                        style: ShuYoTextStyles.body(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        isTwoColumn ? '在较短一栏新增空白分组卡片' : '在首页底部新增空白分组卡片',
                        style: ShuYoTextStyles.meta(color: colors.textTertiary),
                      ),
                      trailing: Icon(
                        Icons.add,
                        size: 20,
                        color: colors.accent,
                      ),
                      onTap: () => Navigator.of(sheetContext)
                          .pop(const HomeLayoutAddCardAction()),
                    ),
                    ListTile(
                      key: const ValueKey('home-add-divider'),
                      leading: Icon(
                        Icons.horizontal_rule,
                        size: 22,
                        color: colors.textSecondary,
                      ),
                      title: Text(
                        '添加分割线',
                        style: ShuYoTextStyles.body(color: colors.textPrimary),
                      ),
                      subtitle: Text(
                        '插入一条可拖动的分割线',
                        style: ShuYoTextStyles.meta(color: colors.textTertiary),
                      ),
                      trailing: Icon(
                        Icons.add,
                        size: 20,
                        color: colors.accent,
                      ),
                      onTap: () => Navigator.of(sheetContext)
                          .pop(const HomeLayoutAddDividerAction()),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
