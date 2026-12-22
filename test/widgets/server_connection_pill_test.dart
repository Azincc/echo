import 'dart:async';

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/network/server_route_scope.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/repositories/library_repository.dart';
import 'package:echoes/data/sources/local_storage.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/audio_quality_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/widgets/server_connection_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/standard_glass_host.dart';

class _LibraryRepository extends Fake implements LibraryRepository {
  _LibraryRepository(this.items);
  final List<MusicLibrary> items;
  String? selectedId;

  @override
  Stream<List<MusicLibrary>> watchLibraries() => Stream.value(items);

  @override
  Future<void> setActiveLibrary(String id) async => selectedId = id;
}

void main() {
  test(
    'route scope distinguishes local and public addresses from unresolved DNS',
    () {
      expect(serverRouteScope('http://192.168.1.8:4533'), '内网');
      expect(serverRouteScope('http://[fd42::1]/music'), '内网');
      expect(serverRouteScope('https://8.8.8.8'), '外网');
      expect(serverRouteScope('https://music.example.org'), '网络类型未知');
    },
  );

  testWidgets(
    'connection menu opens below its pill and keeps route and library controls usable',
    (tester) async {
      SharedPreferences.setMockInitialValues({'auto_fallback': false});
      const lan = ServerAddress(
        id: 'lan',
        libraryId: 'music',
        label: '家里',
        url: 'http://192.168.1.8',
        priority: 0,
        status: ServerAddressStatus.ok,
        lastLatencyMs: 12,
      );
      final remote = lan.copyWith(
        id: 'remote',
        label: '备用',
        url: 'https://music.example.org',
        priority: 1,
      );
      final library = MusicLibrary(
        id: 'music',
        name: '家用 NAS',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
        addresses: [lan, remote],
      );
      final network = StreamController<NetworkType>();
      addTearDown(network.close);
      final second = library.copyWith(id: 'office', name: '办公室');
      final repository = _LibraryRepository([
        library,
        for (var i = 0; i < 5; i++)
          library.copyWith(id: 'archive-$i', name: '归档 $i'),
        second,
      ]);
      final current = StateProvider((_) => library);
      final container = ProviderContainer(
        overrides: [
          activeLibraryProvider.overrideWith((ref) => ref.watch(current)),
          activeLibrarySynchronizerProvider.overrideWith((_) {}),
          networkManagerProvider.overrideWith((_) {}),
          libraryRepositoryProvider.overrideWithValue(repository),
          currentNetworkTypeProvider.overrideWith((_) => network.stream),
        ],
      );
      addTearDown(container.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 760);
      addTearDown(tester.view.reset);
      container.read(activeAddressProvider.notifier).state = lan;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.6)),
              child: StandardGlassHost(child: child!),
            ),
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.fromLTRB(16, 64, 16, 0),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ServerConnectionPill(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pill = find.byType(ServerConnectionPill);
      final glass = find.descendant(
        of: pill,
        matching: find.byType(EchoGlassSurface),
      );
      expect(tester.widget<EchoGlassSurface>(glass).interactive, isTrue);
      final action = find.descendant(
        of: glass,
        matching: find.byType(EchoPressable),
      );
      expect(tester.widget<EchoPressable>(action).scaleOnPress, isFalse);
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      final colors = tester.element(pill).echoColors;
      final fill = find.descendant(
        of: pill,
        matching: find.byKey(const ValueKey('connection-pill-content')),
      );
      network.add(NetworkType.wifi);
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS · 内网'), findsOneWidget);
      container.read(completedAddressProbeProvider.notifier).state = (
        libraryId: library.id,
        round: 1,
      );
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS · 内网'), findsOneWidget);
      expect(find.textContaining('12ms'), findsNothing);
      container.read(activeAddressProvider.notifier).state = lan.copyWith(
        status: ServerAddressStatus.failed,
      );
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS · 内网'), findsOneWidget);
      network.add(NetworkType.none);
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS · 内网'), findsOneWidget);
      network.add(NetworkType.wifi);
      await tester.pumpAndSettle();
      container.read(activeAddressProvider.notifier).state = remote;
      container.read(completedAddressProbeProvider.notifier).state = (
        libraryId: library.id,
        round: 2,
      );
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS · 备用'), findsOneWidget);
      final connectedWidth = tester.getSize(fill).width;
      container.read(completedAddressProbeProvider.notifier).state = null;
      container.read(activeAddressProvider.notifier).state = null;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final intermediateWidth = tester.getSize(fill).width;
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS'), findsOneWidget);
      expect(
        intermediateWidth,
        inExclusiveRange(tester.getSize(fill).width, connectedWidth),
      );

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      container.read(completedAddressProbeProvider.notifier).state = (
        libraryId: library.id,
        round: 3,
      );
      container.read(activeAddressProvider.notifier).state = lan.copyWith(
        isLocked: true,
        status: ServerAddressStatus.failed,
      );
      container.read(probingAddressIdsProvider.notifier).state = {
        'lan',
        'remote',
      };
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS · 内网'), findsOneWidget);
      container.read(activeAddressProvider.notifier).state = lan.copyWith(
        status: ServerAddressStatus.failed,
      );
      container.read(probingAddressIdsProvider.notifier).state = {'remote'};
      await tester.pumpAndSettle();
      expect(find.text('家用 NAS · 内网'), findsOneWidget);
      expect(glass, findsNothing);
      final feedback = find.descendant(
        of: pill,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.position == DecorationPosition.foreground,
        ),
      );
      final target = tester.getRect(find.byType(EchoPressable));
      final outline = tester.getRect(fill);
      expect(tester.getRect(feedback), outline);
      expect(outline.center.dy, closeTo(target.center.dy, .01));
      expect(outline.height, lessThan(target.height));
      expect(target.height, greaterThanOrEqualTo(48));
      // Tap the transparent part below the visible capsule.
      await tester.tapAt(
        Offset(target.center.dx, (outline.bottom + target.bottom) / 2),
      );
      await tester.pumpAndSettle();
      final menu = find.byKey(const ValueKey('server-connection-menu'));
      final bounds = tester.getRect(menu);
      expect(bounds.left, closeTo(outline.left, 1));
      expect(bounds.top - outline.bottom, inInclusiveRange(0, 8));
      expect(bounds.bottom, lessThanOrEqualTo(760));

      Future<void> tapPill() async {
        await tester.tapAt(outline.center);
        await tester.pumpAndSettle();
      }

      await tapPill();
      expect(menu, findsNothing);
      await tapPill();
      await tester.tapAt(const Offset(350, 20));
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      await tapPill();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      await tapPill();
      expect(find.bySemanticsLabel('探测中…'), findsOneWidget);
      container.read(probingAddressIdsProvider.notifier).state = {};
      await tester.pumpAndSettle();

      void expectHeaderAction(String heading, String action) {
        final title = tester.getRect(find.text(heading));
        final button = tester.getRect(find.bySemanticsLabel(action));
        expect(
          button.left,
          greaterThanOrEqualTo(title.right - 1),
          reason: action,
        );
        expect(
          title.center.dy,
          inInclusiveRange(button.top, button.bottom),
          reason: action,
        );
      }

      expectHeaderAction('连接线路', '测延迟');
      expectHeaderAction('音乐库', '添加音乐库');
      expect(find.bySemanticsLabel('编辑 家用 NAS'), findsOneWidget);
      expect(find.text('12 ms'), findsWidgets);
      final signal = find.descendant(
        of: menu,
        matching: find.byIcon(AppIcons.signalTower),
      );
      expect(tester.widget<Icon>(signal.first).color, colors.accent);
      expect(tester.widget<Icon>(signal.last).color, colors.muted);
      expect(find.text('线路自动回退'), findsNothing);

      container.read(current.notifier).state = library.copyWith(
        addresses: [lan.copyWith(isLocked: true), remote],
      );
      await tester.pumpAndSettle();
      final toggle = find.bySemanticsLabel(RegExp('线路自动回退，已关闭'));
      expect(toggle, findsOneWidget);
      expect(container.read(addressPoolProvider).autoFallback, isFalse);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(container.read(autoFallbackProvider), isTrue);
      expect(container.read(addressPoolProvider).autoFallback, isTrue);
      expect(await LocalStorage.getAutoFallback(), isTrue);

      final destination = find.text('办公室');
      await tester.ensureVisible(destination);
      expect(destination.hitTestable(), findsOneWidget);
      await tester.tap(destination);
      await tester.pumpAndSettle();
      expect(repository.selectedId, 'office');
      expect(menu, findsNothing);
      expect(find.text('已切换到“办公室”'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
