import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/core/utils/cover_ref_security.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/sources/subsonic_api_client.dart';
import 'package:echoes/features/library/widgets/media_detail_components.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/palette_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palette_generator/palette_generator.dart';

void main() {
  PaletteGenerator palette(Color color) =>
      PaletteGenerator.fromColors(<PaletteColor>[PaletteColor(color, 100)]);

  Color headerColor(WidgetTester tester) {
    final surface = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey<String>('media-detail-header-surface')),
    );
    return (surface.decoration as BoxDecoration).color!;
  }

  testWidgets('fallback tint remains readable in light and dark modes', (
    tester,
  ) async {
    for (final theme in <ThemeData>[AppTheme.light(), AppTheme.dark()]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            key: ValueKey<Brightness>(theme.brightness),
            theme: theme,
            home: const MediaDetailHeaderSurface(child: Text('媒体详情')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final colors = theme.extension<EchoColors>()!;
      final background = headerColor(tester);
      expect(
        EchoColors.contrastRatio(colors.ink, background),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        EchoColors.contrastRatio(colors.muted, background),
        greaterThanOrEqualTo(4.5),
      );
      expect(background, isNot(colors.canvas));
    }
  });

  testWidgets('trusted preview artwork transitions from fallback to its tint', (
    tester,
  ) async {
    final completer = Completer<PaletteGenerator?>();
    ImageProvider? requestedImage;
    final coverReference = toTrustedCoverUrlRef(
      'https://images.example.test/preview.jpg#player',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          mediaPaletteLoaderProvider.overrideWithValue((imageProvider) {
            requestedImage = imageProvider;
            return completer.future;
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: MediaDetailHeaderSurface(
            coverArtId: coverReference,
            child: const Text('预览详情'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fallback = headerColor(tester);
    expect(fallback, AppTheme.light().extension<EchoColors>()!.canvas);

    completer.complete(palette(const Color(0xFF0057A8)));
    await tester.pump();
    await tester.pump();
    expect(headerColor(tester), fallback);
    await tester.pump(EchoMotion.standard.scene ~/ 2);
    final middle = headerColor(tester);
    await tester.pumpAndSettle();
    final resolved = headerColor(tester);
    expect(requestedImage, isA<CachedNetworkImageProvider>());
    expect(
      (requestedImage! as CachedNetworkImageProvider).url,
      'https://images.example.test/preview.jpg',
    );
    expect(resolved, isNot(fallback));
    expect(middle, isNot(fallback));
    expect(middle, isNot(resolved));
    final colors = AppTheme.light().extension<EchoColors>()!;
    expect(
      EchoColors.contrastRatio(colors.ink, resolved),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets(
    'warm and interrupted detail tints continue from the painted color',
    (tester) async {
      const blue = Color(0xFF0057A8);
      const red = Color(0xFFBD2921);
      const green = Color(0xFF357448);
      final cover = ValueNotifier('blue');
      final pending = Completer<PaletteGenerator?>();
      addTearDown(cover.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaPaletteProvider.overrideWith(
              (ref, request) => switch (request.reference) {
                'blue' => palette(blue),
                'red' => pending.future,
                _ => palette(green),
              },
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ValueListenableBuilder<String>(
              valueListenable: cover,
              builder: (_, id, _) => MediaDetailHeaderSurface(
                coverArtId: id,
                child: const Text('详情'),
              ),
            ),
          ),
        ),
      );
      final context = tester.element(find.byType(MediaDetailHeaderSurface));
      final canvas = context.echoColors.canvas;
      final blueTint = mediaDetailHeaderBackgroundColor(context, blue);
      final redTint = mediaDetailHeaderBackgroundColor(context, red);
      final greenTint = mediaDetailHeaderBackgroundColor(context, green);
      expect(headerColor(tester), canvas);
      await tester.pump(EchoMotion.standard.scene ~/ 2);
      expect(headerColor(tester), isNot(anyOf(canvas, blueTint)));
      await tester.pumpAndSettle();
      expect(headerColor(tester), blueTint);

      cover.value = 'red';
      await tester.pumpAndSettle();
      expect(headerColor(tester), blueTint);
      pending.complete(palette(red));
      await tester.pump();
      await tester.pump();
      await tester.pump(EchoMotion.standard.scene ~/ 2);
      final painted = headerColor(tester);
      expect(painted, isNot(anyOf(blueTint, redTint)));
      cover.value = 'green';
      await tester.pump();
      expect(headerColor(tester), painted);
      await tester.pumpAndSettle();
      expect(headerColor(tester), greenTint);
    },
  );

  testWidgets('reduced motion paints a warm palette on the first frame', (
    tester,
  ) async {
    const seed = Color(0xFF0057A8);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaPaletteProvider.overrideWith((ref, request) => palette(seed)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: MediaDetailHeaderSurface(
              coverArtId: 'warm',
              child: Text('详情'),
            ),
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(MediaDetailHeaderSurface));
    expect(
      headerColor(tester),
      mediaDetailHeaderBackgroundColor(context, seed),
    );
  });

  testWidgets('Subsonic cover ids share one in-flight extraction', (
    tester,
  ) async {
    final now = DateTime(2026, 7, 15);
    final library = MusicLibrary(
      id: 'library-a',
      name: 'Library A',
      addresses: const [
        ServerAddress(
          id: 'test',
          libraryId: 'library-a',
          label: 'Music',
          url: 'https://music.example.test',
          priority: 0,
        ),
      ],
      createdAt: now,
      updatedAt: now,
    );
    final client = SubsonicApiClient(
      dio: Dio(BaseOptions(baseUrl: 'https://music.example.test')),
    )..setLibrary(library);
    final completer = Completer<PaletteGenerator?>();
    ImageProvider? requestedImage;
    var loadCount = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          activeLibraryProvider.overrideWithValue(library),
          subsonicApiClientProvider.overrideWithValue(client),
          mediaPaletteLoaderProvider.overrideWithValue((imageProvider) {
            loadCount += 1;
            requestedImage = imageProvider;
            return completer.future;
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Column(
            children: <Widget>[
              MediaDetailHeaderSurface(
                coverArtId: 'cover-1',
                child: Text('专辑'),
              ),
              MediaDetailHeaderSurface(
                coverArtId: 'cover-1',
                child: Text('歌手'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(loadCount, 1);
    expect(requestedImage, isA<CachedNetworkImageProvider>());
    expect(
      (requestedImage! as CachedNetworkImageProvider).url,
      contains('id=cover-1'),
    );

    completer.complete(palette(const Color(0xFF8B4F53)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('palette extraction failure keeps the content tint fallback', (
    tester,
  ) async {
    final coverReference = toTrustedCoverUrlRef(
      'https://images.example.test/unavailable.jpg',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          mediaPaletteLoaderProvider.overrideWithValue(
            (imageProvider) async => throw StateError('offline'),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: MediaDetailHeaderSurface(
            coverArtId: coverReference,
            child: const Text('失败回退'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(MediaDetailHeaderSurface));
    expect(
      headerColor(tester),
      mediaDetailHeaderBackgroundColor(context, null),
    );
    expect(tester.takeException(), isNull);
  });
}
