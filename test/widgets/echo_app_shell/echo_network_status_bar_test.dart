import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/widgets/echo_app_shell/echo_network_status_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opens verified local music from the offline notice', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: EchoNetworkStatusBar(
          status: EchoNetworkStatus.offline,
          offlineSongCount: 12,
          onOpenDownloads: () => opened++,
        ),
      ),
    );
    expect(find.text('当前离线 · 12 首可播放'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('去听歌'));
    expect(opened, 1);
  });
  testWidgets(
    'reveals and removes a compact notice through the same transition',
    (tester) async {
      final status = await _pumpStatusBar(
        tester,
        EchoNetworkStatus.online,
        onRetry: () {},
        onDismiss: () {},
      );
      expect(tester.getSize(_slot).height, 0);

      status.value = EchoNetworkStatus.offline;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getSize(_slot).height, inExclusiveRange(0, 48));
      await tester.pumpAndSettle();
      expect(tester.getSize(_slot).height, 48);
      expect(find.textContaining('已下载歌曲'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
      expect(find.bySemanticsLabel('关闭网络提示'), findsOneWidget);

      status.value = EchoNetworkStatus.online;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getSize(_slot).height, inExclusiveRange(0, 48));
      expect(find.textContaining('已下载歌曲'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.getSize(_slot).height, 0);
      expect(find.textContaining('已下载歌曲'), findsNothing);
    },
  );

  testWidgets(
    'retry and dismiss are separate accessible actions on a narrow display',
    (tester) async {
      var retries = 0;
      var dismissals = 0;
      final status = await _pumpStatusBar(
        tester,
        EchoNetworkStatus.unreachable,
        textScale: 2,
        width: 320,
        onRetry: () => retries++,
        onDismiss: () => dismissals++,
      );
      expect(find.bySemanticsLabel('无法连接音乐服务器'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('重试'));
      expect(retries, 1);
      expect(dismissals, 0);

      await tester.tap(find.bySemanticsLabel('关闭网络提示'));
      expect(dismissals, 1);
      await tester.fling(find.text('无法连接音乐服务器'), const Offset(-200, 0), 600);
      await tester.pumpAndSettle();
      expect(dismissals, 1);
      await tester.fling(find.text('无法连接音乐服务器'), const Offset(200, 0), 600);
      await tester.pumpAndSettle();
      expect(dismissals, 2);
      status.value = EchoNetworkStatus.online;
      await tester.pumpAndSettle();
      expect(tester.getSize(_slot).height, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('connecting animates and recovery removes the notice', (
    tester,
  ) async {
    final status = await _pumpStatusBar(
      tester,
      EchoNetworkStatus.reconnecting,
      onRetry: () {},
    );
    expect(find.byType(EchoGlassSurface), findsOneWidget);
    expect(find.byType(EchoSpinningIcon), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('重试'), findsNothing);
    status.value = EchoNetworkStatus.online;
    await tester.pumpAndSettle();
    expect(find.byType(EchoSpinningIcon), findsNothing);
    expect(tester.getSize(_slot).height, 0);
  });

  testWidgets(
    'reduced motion keeps reconnecting static and releases space immediately',
    (tester) async {
      final status = await _pumpStatusBar(
        tester,
        EchoNetworkStatus.reconnecting,
        reduceMotion: true,
      );
      expect(find.byType(EchoSpinningIcon), findsNothing);
      expect(find.byIcon(AppIcons.refresh), findsOneWidget);
      expect(find.text('正在重连服务器 · 已加载内容仍可用'), findsOneWidget);
      status.value = EchoNetworkStatus.online;
      await tester.pump();
      expect(tester.getSize(_slot).height, 0);
    },
  );
}

Finder get _slot =>
    find.byKey(const ValueKey<String>('echo-network-status-slot'));

Future<ValueNotifier<EchoNetworkStatus>> _pumpStatusBar(
  WidgetTester tester,
  EchoNetworkStatus initial, {
  double width = 390,
  double textScale = 1,
  bool reduceMotion = false,
  VoidCallback? onRetry,
  VoidCallback? onDismiss,
}) async {
  final status = ValueNotifier(initial);
  addTearDown(status.dispose);
  final size = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ValueListenableBuilder<EchoNetworkStatus>(
            valueListenable: status,
            builder: (_, value, _) => EchoNetworkStatusBar(
              status: value,
              onRetry: onRetry,
              onDismiss: onDismiss,
            ),
          ),
        ),
      ),
    ),
  );
  return status;
}
