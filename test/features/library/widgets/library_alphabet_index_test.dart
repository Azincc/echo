import 'dart:ui' show Tristate;

import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/features/library/widgets/library_alphabet_index.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _tags = ['A', 'D', 'M', 'Z', '#'];
final _thumb = find.byKey(const ValueKey('library-index-thumb'));
final _rail = find.byKey(const ValueKey('library-index-rail'));

Future<void> _pumpIndex(
  WidgetTester tester, {
  required LibraryAlphabetIndexMode mode,
  required ValueChanged<String> onJump,
  VoidCallback? onRow,
}) async {
  final tag = ValueNotifier('A');
  addTearDown(tag.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: LibraryAlphabetIndex(
          tags: _tags,
          currentTag: tag,
          mode: mode,
          onJump: (next) {
            tag.value = next;
            onJump(next);
          },
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: libraryCollectionMaxWidth,
              ),
              child: ListView.builder(
                itemCount: 100,
                itemExtent: 60,
                itemBuilder: (_, i) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onRow,
                  child: Text('Row $i'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'floating thumb leaves rows tappable and scrubs to the final group',
    (tester) async {
      var taps = 0;
      final jumps = <String>[];
      await _pumpIndex(
        tester,
        mode: LibraryAlphabetIndexMode.floating,
        onJump: jumps.add,
        onRow: () => taps++,
      );
      await tester.tapAt(tester.getCenter(_thumb));
      expect(taps, 1);
      await tester.drag(find.byType(ListView), const Offset(0, -100));
      await tester.pumpAndSettle();
      final start = tester.getCenter(_thumb);
      // The part of the potential track below the thumb must stay tappable.
      await tester.tapAt(start + const Offset(0, 75));
      expect(taps, 2);
      final gesture = await tester.startGesture(start);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      await tester.pump();
      expect(_rail, findsOneWidget);
      await gesture.moveTo(tester.getBottomLeft(_rail) + const Offset(12, -2));
      await tester.pump();
      expect(jumps.last, '#');
      final letters = find.text('#');
      expect(letters, findsNWidgets(2));
      expect(
        tester.getRect(letters.last).right,
        lessThan(tester.getRect(_rail).left),
      );
      await gesture.up();
      await tester.pump();
      expect(letters, findsOneWidget);
      expect(_rail, findsNothing);
      await tester.dragFrom(tester.getCenter(_thumb), const Offset(0, -90));
      await tester.pump();
      expect(jumps.last, 'A');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(_thumb));
      expect(taps, 3);
      expect(find.text('选择首字母'), findsNothing);
    },
  );

  testWidgets(
    'tapping the floating thumb returns an available letter from the sheet',
    (tester) async {
      final jumps = <String>[];
      await _pumpIndex(
        tester,
        mode: LibraryAlphabetIndexMode.floating,
        onJump: jumps.add,
      );
      await tester.drag(find.byType(ListView), const Offset(0, -100));
      await tester.pumpAndSettle();
      await tester.tap(_thumb);
      await tester.pumpAndSettle();
      expect(find.text('选择首字母'), findsOneWidget);
      expect(find.text('B'), findsNothing);
      await tester.tap(find.text('M'));
      await tester.pumpAndSettle();
      expect(jumps, ['M']);
      expect(find.text('选择首字母'), findsNothing);
    },
  );

  testWidgets('picker fits seven equal targets and reflows for large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const Scaffold()),
    );
    final tags = 'ABCDEFGHIJKLMNOPQRSTUWXYZ#'.split('');
    final result = showLibraryLetterPicker(
      tester.element(find.byType(Scaffold)),
      tags,
      currentTag: 'S',
    );
    await tester.pumpAndSettle();

    Finder target(String tag) => find.bySemanticsLabel('跳到 $tag');
    final firstRow = [
      for (final tag in tags.take(7)) tester.getRect(target(tag)),
    ];
    expect(firstRow.first.left, closeTo(16, 0.01));
    expect(firstRow.last.right, closeTo(390 - 16, 0.01));
    for (final rect in firstRow) {
      expect(rect.top, firstRow.first.top);
      expect(rect.width, closeTo(firstRow.first.width, 0.01));
      expect(rect.width, greaterThanOrEqualTo(48));
      expect(rect.height, greaterThanOrEqualTo(48));
    }
    final secondRowStart = tester.getRect(target('H'));
    expect(secondRowStart.left, firstRow.first.left);
    expect(secondRowStart.top, greaterThanOrEqualTo(firstRow.first.bottom));
    expect(
      tester.getSemantics(target('S')).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(
      tester.getSemantics(target('A')).flagsCollection.isSelected,
      Tristate.isFalse,
    );
    expect(target('V'), findsNothing);

    tester.view.physicalSize = const Size(320, 460);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(target('G')).dy,
      greaterThan(tester.getTopLeft(target('A')).dy),
    );
    await tester.ensureVisible(find.text('#'));
    await tester.pumpAndSettle();
    await tester.tap(target('#').hitTestable());
    await tester.pumpAndSettle();
    expect(await result, '#');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'external rail fits outside the full content column and jumps on tap',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1528, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      expect(libraryHasIndexGutter(1527), isFalse);
      expect(libraryHasIndexGutter(1528), isTrue);
      final jumps = <String>[];
      await _pumpIndex(
        tester,
        mode: LibraryAlphabetIndexMode.external,
        onJump: jumps.add,
      );
      final content = tester.getRect(find.byType(ListView));
      final rail = tester.getRect(_rail);
      expect(content.width, libraryCollectionMaxWidth);
      expect(rail.left, greaterThan(content.right));
      await tester.tap(find.text('#'));
      await tester.pump();
      expect(jumps, ['#']);
    },
  );
}
