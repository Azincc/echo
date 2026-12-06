import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/sources/remote/gd_music_api_client.dart';
import '../data/sources/remote/external_track_media.dart';
import 'offline_download_provider.dart';

final gdMusicApiClientProvider = Provider<GdMusicApiClient>((ref) {
  return GdMusicApiClient();
});

final externalTrackMediaProvider = Provider<ExternalTrackMedia>((ref) {
  return ExternalTrackMedia(
    ref.watch(activeEmbedServiceConfigProvider),
    ref.watch(embedServiceClientProvider),
    ref.watch(gdMusicApiClientProvider),
  );
});
