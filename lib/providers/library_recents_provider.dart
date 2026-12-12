import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';

enum LibraryRecents {
  search(12),
  playlist(5);

  const LibraryRecents(this.limit);
  final int limit;
}

typedef LibraryRecentsKey = (String, LibraryRecents);

final libraryRecentsProvider =
    AsyncNotifierProvider.family<
      LibraryRecentsNotifier,
      List<String>,
      LibraryRecentsKey
    >(LibraryRecentsNotifier.new);

/// Recent search terms and playlist destinations never follow address changes
/// or overlap between libraries. Playlist IDs are case sensitive.
class LibraryRecentsNotifier
    extends FamilyAsyncNotifier<List<String>, LibraryRecentsKey> {
  Future<void> _pending = Future.value();
  String get _key => 'recent_${arg.$2.name}_v1_${arg.$1}';

  @override
  Future<List<String>> build(LibraryRecentsKey key) async {
    if (key.$1.isEmpty) return const [];
    final preferences = await SharedPreferences.getInstance();
    return preferences.getStringList(_key) ?? const [];
  }

  Future<void> record(String value) {
    final item = value.trim();
    if (item.isEmpty) return Future.value();
    return _change(
      (items) => [
        item,
        ...items
            .where(
              (old) => arg.$2 == LibraryRecents.search
                  ? old.toLowerCase() != item.toLowerCase()
                  : old != item,
            )
            .take(arg.$2.limit - 1),
      ],
    );
  }

  Future<void> remove(String item) =>
      _change((items) => items.where((old) => old != item).toList());

  Future<void> clear() => _change((_) => const []);

  Future<void> _change(List<String> Function(List<String>) update) {
    if (arg.$1.isEmpty) return Future.value();
    // A tap on a result can immediately follow an explicit submission.
    _pending = _pending
        .then((_) async {
          final values = update(await future);
          final preferences = await SharedPreferences.getInstance();
          if (!await preferences.setStringList(_key, values)) {
            throw StateError('Could not save library recents');
          }
          state = AsyncData(values);
        })
        .catchError((Object error) {
          Logger.warnWithTag(
            'RECENTS',
            'Could not save library recents',
            error,
          );
        });
    return _pending;
  }
}
