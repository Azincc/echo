import 'dart:convert';

import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/features/discover/pages/home_layout_editor_page.dart';
import 'package:echoes/providers/home_layout_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'independent recent modes survive reordering and invalid options fall back per feed',
    () {
      final layout =
          HomeLayout.fromJson({
                'displays': {
                  'recentAlbums': {'style': 'rail', 'count': 6},
                  'randomSongs': {'style': 'grid', 'count': -1},
                  'unknown': true,
                },
              })
              .withRecentSongs(true)
              .withDisplay(
                HomeFeed.recentSongs,
                style: HomeStyle.numbered,
                count: 10,
              )
              .withLibraryMerged(true)
              .move(HomeSection.playlists, 0)
              .withVisibility(HomeSection.favorites, false);
      final restored = HomeLayout.fromJson(jsonDecode(jsonEncode(layout)));
      expect(
        restored.displayFor(HomeFeed.randomSongs),
        HomeFeed.randomSongs.display(),
      );
      expect(restored.displayFor(HomeFeed.recentSongs), (
        style: HomeStyle.numbered,
        count: 10,
      ));
      expect(
        restored.withRecentSongs(false).displayFor(HomeFeed.recentAlbums),
        (style: HomeStyle.rail, count: 6),
      );
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();

  test('an unreadable layout still opens the default home', () async {
    SharedPreferences.setMockInitialValues({'home_layout_v1': '{invalid'});
    final device = ProviderContainer();
    addTearDown(device.dispose);
    await device.read(homeLayoutReadyProvider.future);
    expect(device.read(homeLayoutProvider), HomeLayout.defaults);
  });

  test(
    'saved order and hidden sections survive library toggles and restart',
    () async {
      SharedPreferences.setMockInitialValues({
        'home_layout_v1': jsonEncode({
          'order': ['randomSongs', 'obsolete', 'randomSongs', 'recentAlbums'],
          'hidden': ['recentAlbums'],
        }),
      });
      final device = ProviderContainer();
      addTearDown(device.dispose);
      final editor = device.read(homeLayoutProvider.notifier);
      // Opening the editor before preferences finish loading must keep prior edits.
      await editor.setLibraryMerged(true);
      expect(
        device.read(homeLayoutProvider).order.first,
        HomeSection.randomSongs,
      );
      expect(
        device.read(homeLayoutProvider).order.toSet(),
        HomeSection.values.toSet(),
      );
      expect(device.read(homeLayoutProvider).hidden, {
        HomeSection.recentAlbums,
      });
      await editor.move(HomeSection.libraryBrowse, 0);
      await Future.wait([
        editor.setVisible(HomeSection.playlists, false),
        editor.setLibraryMerged(false),
      ]);
      expect(device.read(homeLayoutProvider).visibleSections, [
        HomeSection.randomSongs,
        HomeSection.newestAlbums,
        HomeSection.frequentAlbums,
      ]);

      final restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      final next = restarted.read(homeLayoutProvider.notifier);
      await next.setLibraryMerged(true);
      final layout = restarted.read(homeLayoutProvider);
      expect(layout.visibleSections.first, HomeSection.libraryBrowse);
      expect(layout.visibleSections, isNot(contains(HomeSection.playlists)));
      expect(layout.visibleSections, isNot(contains(HomeSection.recentAlbums)));
    },
  );

  testWidgets('editor can reorder, hide every section, and restore defaults', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final device = ProviderContainer();
    addTearDown(device.dispose);
    await device.read(homeLayoutProvider.notifier).loaded;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: device,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const HomeLayoutEditorPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder control) async {
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tap(find.bySemanticsLabel('上移随心听'));
    expect(
      device.read(homeLayoutProvider).visibleSections.first,
      HomeSection.randomSongs,
    );
    await tap(find.bySemanticsLabel('下移随心听'));
    expect(
      device.read(homeLayoutProvider).visibleSections.first,
      HomeSection.recentAlbums,
    );
    Finder handle(HomeSection section) => find.descendant(
      of: find.byKey(ValueKey(section)),
      matching: find.byType(ReorderableDragStartListener),
    );
    final drop = tester.getCenter(handle(HomeSection.newestAlbums));
    final drag = await tester.startGesture(
      tester.getCenter(handle(HomeSection.recentAlbums)),
    );
    await drag.moveBy(const Offset(0, 20));
    await tester.pump();
    await drag.moveTo(drop);
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      device.read(homeLayoutProvider).visibleSections.first,
      HomeSection.randomSongs,
    );

    for (final section in HomeLayout.defaults.visibleSections) {
      await tap(find.bySemanticsLabel(section.label));
    }
    expect(device.read(homeLayoutProvider).visibleSections, isEmpty);
    await tap(find.bySemanticsLabel(HomeSection.randomSongs.label));
    expect(device.read(homeLayoutProvider).visibleSections, [
      HomeSection.randomSongs,
    ]);
    await tap(find.text('恢复默认布局'));
    expect(
      device.read(homeLayoutProvider).visibleSections,
      HomeLayout.defaults.visibleSections,
    );
  });
}
