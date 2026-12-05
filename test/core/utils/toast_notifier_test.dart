import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/core/utils/network_error_notifier.dart';
import 'package:echoes/core/utils/toast_notifier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('fault banner replaces only passive network messages', (
    tester,
  ) async {
    addTearDown(() => NetworkErrorNotifier.setConnectionFault(false));
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        theme: AppTheme.light(),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );

    NetworkErrorNotifier.showPassive('等待横幅判定');
    await tester.pump(const Duration(milliseconds: 1200));
    NetworkErrorNotifier.setConnectionFault(true);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('等待横幅判定'), findsNothing);

    NetworkErrorNotifier.setConnectionFault(false);
    NetworkErrorNotifier.showPassive('歌曲列表加载失败');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('歌曲列表加载失败'), findsOneWidget);

    expect(
      tester.widget<EchoMessage>(find.byType(EchoMessage)).kind,
      EchoMessageKind.info,
    );

    NetworkErrorNotifier.setConnectionFault(true);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('歌曲列表加载失败'), findsNothing);
    NetworkErrorNotifier.showPassive('重复的网络故障');
    NetworkErrorNotifier.show('歌单修改失败');
    await tester.pumpAndSettle();
    expect(find.text('重复的网络故障'), findsNothing);
    expect(find.text('歌单修改失败'), findsOneWidget);
  });

  testWidgets('global notifications use the Echo message surface', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        theme: AppTheme.light(),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );

    ToastNotifier.show('网络异常', kind: EchoMessageKind.error);
    await tester.pump();

    expect(find.text('网络异常'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
