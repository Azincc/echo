import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/sources/local_storage.dart';
import 'package:echoes/providers/replay_gain_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final tagged = Song(
    id: 'song',
    title: 'Song',
    replayGain: const ReplayGain(trackGain: -8, albumGain: -2),
  );

  test(
    'OpenSubsonic fields survive Song copies, JSON and detail enrichment',
    () {
      final tags = {
        'trackGain': -8,
        'trackPeak': 0.9,
        'albumGain': -2,
        'albumPeak': 1.05,
        'baseGain': -18,
        'fallbackGain': -3,
      };
      final song = Song.fromJson({
        'id': 's',
        'title': 'Song',
        'replayGain': tags,
      });
      final restored = Song.fromJson(song.copyWith(starred: true).toJson());
      expect(restored.replayGain!.toJson(), tags);
      final merged = ReplayGain.merge(tagged.replayGain, restored.replayGain);
      expect(merged!.toJson(), tags);
      expect(ReplayGain.merge(merged, tagged.replayGain), same(merged));
    },
  );

  test('smart selects album or track, explicit modes ignore queue context', () {
    const smart = ReplayGainSettings(mode: ReplayGainMode.smart);
    expect(
      smart.targetVolume(tagged, preferAlbum: true),
      closeTo(0.79433, 0.00001),
    );
    expect(
      smart.targetVolume(tagged, preferAlbum: false),
      closeTo(0.39811, 0.00001),
    );
    expect(
      smart
          .copyWith(mode: ReplayGainMode.album)
          .targetVolume(tagged, preferAlbum: false),
      smart.targetVolume(tagged, preferAlbum: true),
    );
    expect(
      smart
          .copyWith(mode: ReplayGainMode.track)
          .targetVolume(tagged, preferAlbum: true),
      smart.targetVolume(tagged, preferAlbum: false),
    );
  });

  test('gain fallback uses matching peak and respects output ceiling', () {
    const settings = ReplayGainSettings(
      mode: ReplayGainMode.track,
      preAmpDb: 3,
    );
    final albumOnly = tagged.copyWith(
      replayGain: const ReplayGain(albumGain: 2, trackPeak: 0.8, albumPeak: 2),
    );
    expect(settings.targetVolume(albumOnly, preferAlbum: false), 0.5);
    expect(
      settings
          .copyWith(peakProtection: false)
          .targetVolume(albumOnly, preferAlbum: false),
      1,
    );
    expect(
      const ReplayGainSettings().targetVolume(albumOnly, preferAlbum: false),
      1,
    );
    final offline = Song(id: 'local', title: 'Offline');
    expect(
      settings
          .copyWith(untaggedGainDb: -9)
          .targetVolume(offline, preferAlbum: false),
      closeTo(0.50119, 0.00001),
    );
  });

  test(
    'edits during preference loading preserve and persist other settings',
    () async {
      SharedPreferences.setMockInitialValues({});
      await LocalStorage.setReplayGainSettings(
        const ReplayGainSettings(
          preAmpDb: -2,
          untaggedGainDb: -5,
          peakProtection: false,
        ),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(replayGainSettingsProvider.notifier);
      await Future.wait([
        notifier.update(mode: ReplayGainMode.track),
        notifier.update(mode: ReplayGainMode.album),
      ]);
      final live = container.read(replayGainSettingsProvider);
      expect(live.mode, ReplayGainMode.album);
      expect(live.preAmpDb, -2);
      expect(live.untaggedGainDb, -5);
      expect(live.peakProtection, false);
      expect(
        (await LocalStorage.getReplayGainSettings()).toJson(),
        live.toJson(),
      );
    },
  );
}
