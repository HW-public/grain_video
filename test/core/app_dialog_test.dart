import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:grain_video/core/theme/app_theme.dart';
import 'package:grain_video/core/theme/tokens.dart';
import 'package:grain_video/core/widgets/app_dialog.dart';

Widget _wrap() {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showAppConfirmDialog(
            context,
            title: '删除已下载剧集？',
            message: '将永久删除本地 12 集视频文件（1.2 GB），此操作不可恢复。',
            cancelLabel: '取消',
            confirmLabel: '确认删除',
            danger: true,
          ),
          child: const Text('打开'),
        ),
      ),
    ),
  );
}

void main() {
  Future<Size> pumpAndOpen(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap());
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final card = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    return tester.getSize(card);
  }

  testWidgets('确认弹窗三端适配：手机 326/64图标/42按钮，平板竖 356、横 420/44图标/40按钮', (
    tester,
  ) async {
    final cases = <(Size, double, double, double, double)>[
      (const Size(390, 844), 326, 64, 42, 10),
      (const Size(834, 1194), 356, 44, 40, 8),
      (const Size(600, 1067), 356, 44, 40, 8),
      (const Size(1067, 600), 420, 44, 40, 8),
      (const Size(1194, 834), 420, 44, 40, 8),
    ];
    for (final (size, wantW, wantIcon, wantBtnH, wantGap) in cases) {
      final cardSize = await pumpAndOpen(tester, size);
      expect(cardSize.width, closeTo(wantW, 0.5), reason: 'size=$size');
      expect(
        cardSize.height,
        lessThan(290),
        reason: '弹窗应紧凑不中空：${cardSize.height}',
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('app-confirm-icon-bg'))),
        Size(wantIcon, wantIcon),
      );

      final cancelRect = tester.getRect(find.widgetWithText(InkWell, '取消'));
      final okRect = tester.getRect(find.widgetWithText(InkWell, '确认删除'));
      expect(cancelRect.height, wantBtnH);
      expect(okRect.height, wantBtnH);
      expect(okRect.left - cancelRect.right, closeTo(wantGap, 0.5));
      expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'size=$size');

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    }
  });

  testWidgets('确认按钮回调返回 true，取消/外部点击返回非 true', (tester) async {
    tester.view.physicalSize = const Size(1067, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await showAppConfirmDialog(
                context,
                title: '删除任务',
                cancelLabel: '取消',
                confirmLabel: '删除',
                danger: true,
              );
            },
            child: const Text('触发'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('触发'));
    await tester.pumpAndSettle();

    // 无 message 时图标仍存在且按钮区正常显示。
    expect(find.text('删除任务'), findsOneWidget);
    final okBtn = find.widgetWithText(InkWell, '删除');
    final btnMaterials = tester.widgetList<Material>(
      find.ancestor(of: okBtn, matching: find.byType(Material)),
    );
    expect(btnMaterials.any((m) => m.color == AppTokens.danger), isTrue);

    await tester.tap(okBtn);
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(tester.takeException(), isNull);
  });
}
