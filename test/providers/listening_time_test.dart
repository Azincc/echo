import 'package:echoes/providers/listening_time_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'counts playing time per library and resets at the local week boundary',
    () async {
      SharedPreferences.setMockInitialValues({});
      final recorder = ListeningTimeRecorder((_) {});
      recorder.setPlayingLibrary('home');
      await Future<void>.delayed(const Duration(milliseconds: 15));
      recorder.setPlayingLibrary('office');
      final homeTime = await recorder.read('home', DateTime.now());
      expect(homeTime, greaterThan(Duration.zero));
      await Future<void>.delayed(const Duration(milliseconds: 15));
      recorder.setPlayingLibrary(null);
      expect(
        await recorder.read('office', DateTime.now()),
        greaterThan(Duration.zero),
      );
      expect(await recorder.read('home', DateTime.now()), homeTime);

      final reopened = ListeningTimeRecorder((_) {});
      expect(await reopened.read('home', DateTime.now()), homeTime);
      expect(
        await reopened.read(
          'home',
          DateTime.now().add(const Duration(days: 8)),
        ),
        Duration.zero,
      );
    },
  );
}
