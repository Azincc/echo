import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/audio_quality.dart';
import 'package:echoes/data/sources/local_storage.dart';
import 'package:echoes/features/settings/pages/audio_quality_page.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassSegmentedControl;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/standard_glass_host.dart';

void main() {
  testWidgets('glass sliders keep Wi-Fi and mobile quality independent', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final monitor = ConnectivityMonitor(AddressPool(Dio()));
    addTearDown(monitor.stop);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [connectivityMonitorProvider.overrideWithValue(monitor)],
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => StandardGlassHost(child: child!),
          home: const AudioQualityPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final sliders = find.byType(GlassSegmentedControl);
    expect(sliders, findsNWidgets(2));
    expect(find.textContaining('192 kbps'), findsOneWidget);

    await tester.tap(find.text('高品质').first);
    await tester.pumpAndSettle();
    expect(find.text(AudioQualityLevel.high.displayName), findsOneWidget);
    final mobile = tester.getRect(sliders.last);
    await tester.dragFrom(
      mobile.centerLeft + Offset(mobile.width * 3 / 8, 0),
      Offset(-mobile.width / 4, 0),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('128 kbps'), findsOneWidget);
    final saved = await LocalStorage.getAudioQualitySettings();
    expect(saved.wifiQuality, AudioQualityLevel.high);
    expect(saved.mobileQuality, AudioQualityLevel.dataSaver);

    await tester.tap(find.text('按网络自动切换'));
    await tester.pumpAndSettle();
    expect(sliders, findsOneWidget);
    expect(find.text('全局音质'), findsOneWidget);
    expect(find.textContaining('320 kbps'), findsOneWidget);
  });
}
