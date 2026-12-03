import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum ExploreChart {
  hongKong('hk', '香港'),
  japan('jp', '日本'),
  unitedStates('us', '美国');

  const ExploreChart(this.storefront, this.label);

  final String storefront;
  final String label;
}

typedef ExploreChartSong = ({int rank, String title, String artist});

final selectedExploreChartProvider = StateProvider<ExploreChart>(
  (ref) => ExploreChart.hongKong,
);

final _chartHttpProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'https://itunes.apple.com',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      // The iTunes JSON feed uses the text/javascript content type.
      responseType: ResponseType.plain,
    ),
  );
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

final exploreChartSongsProvider = FutureProvider.autoDispose
    .family<List<ExploreChartSong>, ExploreChart>((ref, chart) async {
      final cancelToken = CancelToken();
      ref.onDispose(cancelToken.cancel);
      final response = await ref
          .watch(_chartHttpProvider)
          .get<String>(
            '/${chart.storefront}/rss/topsongs/limit=25/json',
            cancelToken: cancelToken,
          );
      final json = jsonDecode(response.data ?? '');
      if (json is! Map || json['feed'] is! Map) {
        throw const FormatException('缺少榜单数据');
      }
      final entries = json['feed']['entry'];
      if (entries == null) return [];
      if (entries is! List) throw const FormatException('榜单格式有误');

      final songs = <ExploreChartSong>[];
      for (final (index, entry) in entries.indexed) {
        if (entry case {
          'im:name': {'label': final String title},
          'im:artist': {'label': final String artist},
        }) {
          final name = title.trim();
          final performer = artist.trim();
          if (name.isNotEmpty && performer.isNotEmpty) {
            songs.add((rank: index + 1, title: name, artist: performer));
          }
        }
      }
      if (songs.isEmpty && entries.isNotEmpty) {
        throw const FormatException('缺少歌曲和歌手信息');
      }

      // Reuse a completed chart on quick switches and when clearing a search.
      // There are only three storefronts, so no eviction timer is needed.
      if (!cancelToken.isCancelled && songs.isNotEmpty) {
        ref.keepAlive();
        final expires = DateTime.now().add(const Duration(hours: 1));
        ref.onResume(() {
          if (DateTime.now().isAfter(expires)) ref.invalidateSelf();
        });
      }
      return songs;
    });
