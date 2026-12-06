import 'package:mocktail/mocktail.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/repositories/library_repository.dart';
import 'package:echoes/data/sources/subsonic_api_client.dart';

/// Mock SubsonicApiClient for repository tests.
class MockSubsonicApiClient extends Mock implements SubsonicApiClient {}

class EmptyLibraryRepository extends Fake implements LibraryRepository {
  @override
  Stream<List<MusicLibrary>> watchLibraries() => Stream.value(const []);
}
