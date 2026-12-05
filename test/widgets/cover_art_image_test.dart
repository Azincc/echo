import 'package:cached_network_image/cached_network_image.dart';
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/utils/cover_ref_security.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/widgets/cover_art_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mocks.dart';

void main() {
  final networkCover = find.byWidgetPredicate(
    (widget) => widget is Image && widget.image is CachedNetworkImageProvider,
  );

  Widget buildSubject(String? coverArtId) {
    return ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Center(child: CoverArtImage(coverArtId: coverArtId, size: 48)),
        ),
      ),
    );
  }

  testWidgets('blocks raw file paths and raw external urls', (tester) async {
    await tester.pumpWidget(buildSubject('file:///sdcard/secret.jpg'));
    await tester.pump();

    expect(networkCover, findsNothing);
    expect(find.byIcon(AppIcons.music), findsOneWidget);
    expect(find.bySemanticsLabel('暂无封面'), findsOneWidget);

    await tester.pumpWidget(buildSubject('https://evil.example/cover.jpg'));
    await tester.pump();

    expect(networkCover, findsNothing);
    expect(find.byIcon(AppIcons.music), findsOneWidget);
  });

  testWidgets('allows trusted direct cover url refs', (tester) async {
    await tester.pumpWidget(
      buildSubject(
        toTrustedCoverUrlRef('https://img.example.com/cover.jpg?size=800'),
      ),
    );
    await tester.pump();

    expect(networkCover, findsOneWidget);
    expect(find.byType(EchoSkeleton), findsOneWidget);
    expect(
      find.descendant(of: networkCover, matching: find.byType(AnimatedSize)),
      findsNothing,
    );
    expect(find.bySemanticsLabel('专辑封面'), findsOneWidget);
  });

  testWidgets('a rebuild keeps the current signed cover and its reveal', (
    tester,
  ) async {
    final api = MockSubsonicApiClient();
    var signatures = 0;
    when(
      () => api.getCoverArtUrl('same', size: 192),
    ).thenAnswer((_) => 'https://img.example.test/cover?token=${++signatures}');
    final label = ValueNotifier('封面');
    addTearDown(label.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [subsonicApiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: ValueListenableBuilder<String>(
            valueListenable: label,
            builder: (context, value, _) => CoverArtImage(
              coverArtId: 'same',
              requestSize: 192,
              size: 48,
              semanticLabel: value,
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(tester.element(networkCover));
    final route = container.read(activeAddressProvider.notifier);
    const address = ServerAddress(
      id: 'lan',
      libraryId: 'home',
      label: 'LAN',
      url: 'https://home.test',
      priority: 0,
      status: ServerAddressStatus.ok,
    );
    route.state = address;
    await tester.pump();
    final image = tester.element(networkCover);
    final signatureCount = signatures;
    label.value = '歌曲封面';
    route.state = address.copyWith(status: ServerAddressStatus.failed);
    await tester.pump();
    expect(tester.element(networkCover), same(image));
    expect(signatures, signatureCount);
    route.state = address.copyWith(url: 'https://public.test');
    await tester.pump();
    expect(signatures, signatureCount + 1);
  });

  testWidgets('uses a caller-provided accessible cover label', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CoverArtImage(
              coverArtId: null,
              size: 48,
              semanticLabel: '测试歌曲封面',
            ),
          ),
        ),
      ),
    );

    expect(find.bySemanticsLabel('测试歌曲封面'), findsOneWidget);
  });

  testWidgets('size-null loading skeleton stays finite in loose constraints', (
    tester,
  ) async {
    Widget subject({
      required Widget Function(Widget) layout,
      required String id,
    }) {
      return ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: layout(
              CoverArtImage(
                coverArtId: toTrustedCoverUrlRef(
                  'https://img.example.com/$id.jpg',
                ),
                semanticLabel: '$id 封面',
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(
      subject(
        id: 'bounded',
        layout: (child) =>
            Center(child: SizedBox(width: 120, height: 80, child: child)),
      ),
    );
    await tester.pump();

    expect(tester.getSize(find.byType(EchoSkeleton)), const Size(120, 80));
    expect(find.bySemanticsLabel('bounded 封面'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      subject(
        id: 'unbounded',
        layout: (child) => UnconstrainedBox(child: child),
      ),
    );
    await tester.pump();

    expect(tester.getSize(find.byType(EchoSkeleton)), const Size(48, 48));
    expect(find.bySemanticsLabel('unbounded 封面'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
