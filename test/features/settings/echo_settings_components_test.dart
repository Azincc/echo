import 'dart:ui' show ImageByteFormat;

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/features/settings/widgets/echo_settings_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

void main() {
  Finder toggleTrack() => find.byWidgetPredicate(
    (widget) =>
        widget is AnimatedContainer &&
        widget.constraints?.minWidth == 52 &&
        widget.constraints?.maxWidth == 52 &&
        widget.constraints?.minHeight == 30 &&
        widget.constraints?.maxHeight == 30,
  );

  Widget appFor({
    required double textScale,
    required ValueChanged<bool> onChanged,
    required VoidCallback onConfigure,
    String title = '歌词提供商',
    String description = '用于获取当前歌曲的同步歌词。',
  }) {
    return MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        );
      },
      home: Scaffold(
        body: ReorderableListView(
          onReorder: (_, _) {},
          children: <Widget>[
            EchoProviderSettingRow(
              key: const ValueKey<String>('lyrics-provider'),
              index: 0,
              title: title,
              description: description,
              enabled: false,
              onChanged: onChanged,
              onConfigure: onConfigure,
            ),
          ],
        ),
      ),
    );
  }

  testWidgets('provider toggle keeps a 52x30 track inside a 60x48 target', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const title = '一个名称很长的歌词提供商';

    for (final textScale in <double>[1, 2]) {
      var changeCount = 0;
      bool? changedValue;
      await tester.pumpWidget(
        appFor(
          textScale: textScale,
          title: title,
          description: '用于获取当前歌曲的同步歌词，并验证窄屏大字体下的布局。',
          onChanged: (value) {
            changeCount += 1;
            changedValue = value;
          },
          onConfigure: () {},
        ),
      );
      await tester.pump();

      final toggleTarget = find.bySemanticsLabel('启用$title');
      expect(toggleTrack(), findsOneWidget);
      final trackRect = tester.getRect(toggleTrack());
      final targetRect = tester.getRect(toggleTarget);
      expect(trackRect.size, const Size(52, 30));
      expect(targetRect.width, greaterThanOrEqualTo(60));
      expect(targetRect.height, greaterThanOrEqualTo(48));
      expect(trackRect.center.dx, closeTo(targetRect.center.dx, 0.001));
      expect(trackRect.center.dy, closeTo(targetRect.center.dy, 0.001));

      await tester.tapAt(Offset(targetRect.center.dx, targetRect.top + 2));
      await tester.pump();

      expect(changeCount, 1);
      expect(changedValue, isTrue);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('standard phone width keeps provider controls inline', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      appFor(textScale: 1, onChanged: (_) {}, onConfigure: () {}),
    );
    await tester.pump();

    final titleRect = tester.getRect(find.text('歌词提供商'));
    final toggleRect = tester.getRect(find.bySemanticsLabel('启用歌词提供商'));
    expect(toggleRect.top, lessThan(titleRect.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text keeps provider actions stacked and interactive', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    bool? changedValue;
    var configureCount = 0;

    await tester.pumpWidget(
      appFor(
        textScale: 2,
        onChanged: (value) => changedValue = value,
        onConfigure: () => configureCount += 1,
      ),
    );
    await tester.pump();

    final toggleTarget = find.bySemanticsLabel('启用歌词提供商');
    final configure = find.bySemanticsLabel('配置歌词提供商');
    final dragHandle = find.byType(ReorderableDragStartListener);
    final descRect = tester.getRect(find.text('用于获取当前歌曲的同步歌词。'));
    final toggleRect = tester.getRect(toggleTarget);
    final configureRect = tester.getRect(configure);

    expect(toggleRect.top, greaterThanOrEqualTo(descRect.bottom));
    expect(configureRect.top, greaterThanOrEqualTo(descRect.bottom));
    expect(tester.getSize(dragHandle), const Size.square(48));

    await tester.tap(toggleTarget);
    await tester.pump();
    await tester.tap(configure);
    await tester.pump();

    expect(changedValue, isTrue);
    expect(configureCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('setting row places short value on trailing side when wide', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: EchoSettingRow(
            icon: AppIcons.quality,
            title: '音质设置',
            value: '原始无损',
            description: '按网络选择码率',
            onPressed: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    final titleRect = tester.getRect(find.text('音质设置'));
    final valueRect = tester.getRect(find.text('原始无损'));
    expect(valueRect.left, greaterThan(titleRect.right));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'grouped setting rows fill card corners seamlessly without outer gaps',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: EchoSettingsSection(
              title: '服务器与连接',
              grouped: true,
              children: <Widget>[
                EchoSettingRow(title: '第一项', onPressed: () {}),
                EchoSettingRow(title: '第二项', onPressed: () {}),
                EchoSettingRow(title: '添加新音乐库', onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final groupFinder = find.byType(EchoCanvasGroup);
      final groupRect = tester.getRect(groupFinder);
      final firstPressable = find.ancestor(
        of: find.text('第一项'),
        matching: find.byType(EchoPressable),
      );
      final middlePressable = find.ancestor(
        of: find.text('第二项'),
        matching: find.byType(EchoPressable),
      );
      final lastPressable = find.ancestor(
        of: find.text('添加新音乐库'),
        matching: find.byType(EchoPressable),
      );

      expect(tester.getRect(firstPressable).top, groupRect.top);
      expect(tester.getRect(lastPressable).bottom, groupRect.bottom);
      expect(
        tester.getRect(middlePressable).top,
        tester.getRect(firstPressable).bottom,
      );
      expect(
        tester.getRect(lastPressable).top,
        tester.getRect(middlePressable).bottom,
      );

      const sceneCorner = Radius.circular(26);
      expect(
        tester.widget<EchoPressable>(firstPressable).borderRadius,
        const BorderRadius.vertical(top: sceneCorner),
      );
      expect(
        tester.widget<EchoPressable>(middlePressable).borderRadius,
        BorderRadius.zero,
      );
      expect(
        tester.widget<EchoPressable>(lastPressable).borderRadius,
        const BorderRadius.vertical(bottom: sceneCorner),
      );
    },
  );

  testWidgets(
    'pressing last grouped row shades to bottom edge and clips to 26dp corners',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 480);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const boundaryKey = ValueKey<String>('grouped-card-boundary');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: EchoColors.dayCanvas,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: EchoSettingsSection(
                    title: '服务器与连接',
                    grouped: true,
                    children: <Widget>[
                      EchoSettingRow(title: '线路自动回退', onPressed: () {}),
                      EchoSettingRow(title: '添加新音乐库', onPressed: () {}),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final target = find.text('添加新音乐库');
      final groupRect = tester.getRect(find.byType(EchoCanvasGroup));
      final colors = tester.element(target).echoColors;
      final pressColor = Color.alphaBlend(
        colors.ink.withValues(alpha: .06),
        colors.surface,
      );

      final gesture = await tester.startGesture(tester.getCenter(target));
      await tester.pump(const Duration(milliseconds: 120));

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundaryKey),
      );
      final samples = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final bytes = (await image.toByteData(
            format: ImageByteFormat.rawRgba,
          ))!;
          Color at(double dx, double dy) {
            final x = dx.round().clamp(0, image.width - 1);
            final y = dy.round().clamp(0, image.height - 1);
            final i = (y * image.width + x) * 4;
            return Color.fromARGB(
              bytes.getUint8(i + 3),
              bytes.getUint8(i),
              bytes.getUint8(i + 1),
              bytes.getUint8(i + 2),
            );
          }

          return (
            bottomCenter: at(groupRect.center.dx, groupRect.bottom - 1),
            outerBottomCorner: at(groupRect.left + 2, groupRect.bottom - 2),
            topBoundary: at(
              groupRect.left + 2,
              tester
                      .getRect(
                        find.ancestor(
                          of: target,
                          matching: find.byType(EchoPressable),
                        ),
                      )
                      .top +
                  1,
            ),
          );
        } finally {
          image.dispose();
        }
      });

      Color quantize(Color c) => Color.fromARGB(
        (c.a * 255).round(),
        (c.r * 255).round(),
        (c.g * 255).round(),
        (c.b * 255).round(),
      );

      expect(samples!.bottomCenter, quantize(pressColor));
      expect(samples.outerBottomCorner, quantize(EchoColors.dayCanvas));
      expect(samples.topBoundary, quantize(pressColor));

      await gesture.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'ungrouped setting rows keep control radius and vertical spacing',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: EchoSettingsSection(
              title: '音质',
              grouped: false,
              children: <Widget>[
                EchoChoiceRow(title: '标准', selected: false, onPressed: () {}),
                EchoChoiceRow(title: '无损', selected: true, onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final first = find.ancestor(
        of: find.text('标准'),
        matching: find.byType(EchoPressable),
      );
      final second = find.ancestor(
        of: find.text('无损'),
        matching: find.byType(EchoPressable),
      );
      expect(
        tester.widget<EchoPressable>(first).borderRadius,
        EchoRadii.standard.control,
      );
      expect(
        tester.getRect(second).top - tester.getRect(first).bottom,
        EchoSpacing.forDensity(EchoDensity.standard).xxs,
      );
    },
  );

  testWidgets(
    'provider toggle keeps 60x48 hit target while feedback hugs 52x30 switch',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: EchoProviderSettingRow(
              index: 0,
              title: 'LRCLIB',
              description: '同步歌词源',
              enabled: true,
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      final toggle = find.ancestor(
        of: toggleTrack(),
        matching: find.byType(EchoPressable),
      );
      final feedback = find.descendant(
        of: toggle,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      expect(tester.getSize(toggle), const Size(60, 48));
      expect(tester.getSize(feedback), const Size(52, 30));
    },
  );
}
