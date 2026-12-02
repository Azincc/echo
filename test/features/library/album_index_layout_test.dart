import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/album.dart';
import 'package:echoes/features/library/pages/album_list_page.dart';
import 'package:echoes/features/library/widgets/library_alphabet_index.dart';
import 'package:echoes/features/library/widgets/library_collection_components.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('album grid keeps its margins and jumps to real initials', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final monitor = ConnectivityMonitor(AddressPool(Dio()));
    addTearDown(monitor.stop);
    final albums = [
      for (final name in [
        'A1',
        'A2',
        'A3',
        for (var i = 0; i < 50; i++) 'B$i',
        '1989',
      ])
        Album(id: name, name: name, songCount: 1, duration: 1),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityMonitorProvider.overrideWithValue(monitor),
          allAlbumsProvider.overrideWith((ref) async => albums),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AlbumListPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Rect tile(String name) => tester.getRect(
      find.byWidgetPredicate((w) => w is EchoAlbumTile && w.album.name == name),
    );

    final first = tile('A1');
    final second = tile('A2');
    expect(first.left, 16);
    expect(second.right, 390 - 16);
    expect(first.width, 173);
    expect(second.width, first.width);
    expect(second.left - first.right, 12);
    expect(tile('A3').left, first.left);
    expect(tile('B0').top, greaterThan(tile('A3').bottom));
    expect(find.byType(LibraryAlphabetIndex), findsNothing);

    await tester.tap(find.text('A–Z'));
    await tester.pumpAndSettle();
    expect(find.text('选择首字母'), findsOneWidget);
    final letterTargets = find.bySemanticsLabel(RegExp(r'^跳到 [A-Z#]$'));
    expect(letterTargets, findsNWidgets(3));
    for (final letter in ['A', 'B', '#']) {
      expect(find.bySemanticsLabel('跳到 $letter'), findsOneWidget);
    }
    await tester.tap(find.bySemanticsLabel('跳到 #'));
    await tester.pumpAndSettle();
    expect(find.text('选择首字母'), findsNothing);
    expect(find.text('1989').hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(1600, 900);
    await tester.pumpAndSettle();
    final rail = tester.widget<LibraryAlphabetIndex>(
      find.byType(LibraryAlphabetIndex),
    );
    expect(rail.mode, LibraryAlphabetIndexMode.external);
    expect(rail.tags, ['A', 'B', '#']);
    expect(find.text('A–Z'), findsNothing);
    final grid = tester.getRect(
      find.byKey(const ValueKey('album-list-scroll')),
    );
    expect(grid.left, (1600 - libraryCollectionMaxWidth) / 2);
    expect(grid.width, libraryCollectionMaxWidth);
    expect(tester.takeException(), isNull);
  });
}
