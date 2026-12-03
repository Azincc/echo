import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:echoes/core/design/components/echo_page_route.dart';
import 'package:echoes/features/library/widgets/media_detail_components.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/widgets/echo_artwork.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/mocks.dart';

const _thumbnailColor = Color(0xffda2168);
// The shared blue channel survives a crossfade between these opaque images.
const _detailColor = Color(0xff128c68);

ImageInfo _decodedFrame(Color color) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final picture = recorder.endRecording();
  try {
    return ImageInfo(image: picture.toImageSync(8, 8));
  } finally {
    picture.dispose();
  }
}

Future<Color?> _paintedColor(WidgetTester tester, Key key) {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final offset = ((image.height ~/ 3) * image.width + image.width ~/ 3) * 4;
      return Color.fromARGB(
        bytes.getUint8(offset + 3),
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2),
      );
    } finally {
      image.dispose();
    }
  });
}

void main() {
  for (final fails in [false, true]) {
    testWidgets(
      fails
          ? 'detail retains the flown thumbnail when the larger image fails'
          : 'detail paints the flown thumbnail until the larger image arrives',
      (tester) async {
        const coverId = 'same-cover';
        const heroTag = 'album-cover-album';
        const sourceKey = ValueKey('thumbnail-pixels');
        const detailKey = ValueKey('detail-pixels');
        final navigator = GlobalKey<NavigatorState>();
        final api = MockSubsonicApiClient();
        final pendingDetail = Completer<ImageInfo>();
        void cacheRendition(int size, Future<ImageInfo> frame) {
          final url = 'https://images.example.test/cover?size=$size';
          when(() => api.getCoverArtUrl(coverId, size: size)).thenReturn(url);
          final key = CachedNetworkImageProvider(
            url,
            cacheKey: '${coverId}_$size',
          );
          imageCache.putIfAbsent(
            key,
            () => OneFrameImageStreamCompleter(frame),
          );
          addTearDown(() => imageCache.evict(key));
        }

        cacheRendition(192, SynchronousFuture(_decodedFrame(_thumbnailColor)));
        cacheRendition(720, pendingDetail.future);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [subsonicApiClientProvider.overrideWithValue(api)],
            child: MaterialApp(
              navigatorKey: navigator,
              home: const Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: RepaintBoundary(
                    key: sourceKey,
                    child: EchoArtwork(
                      coverArtId: coverId,
                      semanticLabel: '列表封面',
                      size: 64,
                      requestSize: 192,
                      heroTag: heroTag,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(await _paintedColor(tester, sourceKey), _thumbnailColor);

        final detailRoute = EchoPageRoute<void>(
          context: navigator.currentContext!,
          builder: (_) => const Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 240,
                child: RepaintBoundary(
                  key: detailKey,
                  child: MediaDetailArtwork(
                    coverArtId: coverId,
                    semanticLabel: '详情封面',
                    heroTag: heroTag,
                  ),
                ),
              ),
            ),
          ),
        );
        navigator.currentState!.push(detailRoute);
        await tester.pump();
        await tester.pump(detailRoute.transitionDuration);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump();
        expect(detailRoute.animation!.isCompleted, isTrue);

        if (fails) {
          pendingDetail.completeError(
            StateError('detail rendition unavailable'),
          );
        } else {
          expect(
            await _paintedColor(tester, detailKey),
            _thumbnailColor,
            reason:
                'The thumbnail should still paint on the detail page after the Hero finishes.',
          );
          pendingDetail.complete(_decodedFrame(_detailColor));
        }
        await tester.pump();
        if (!fails) {
          await tester.pump(const Duration(milliseconds: 16));
          final firstFrame = (await _paintedColor(tester, detailKey))!;
          expect(firstFrame.a, 1);
          expect(firstFrame.b, closeTo(_thumbnailColor.b, 1 / 255));
        }
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          await _paintedColor(tester, detailKey),
          fails ? _thumbnailColor : _detailColor,
        );
      },
    );
  }
}
