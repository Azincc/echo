import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/library/widgets/song_list_viewport_row.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/mocks.dart';

void main() {
  testWidgets('only resolves covers as rows enter the preload range', (
    tester,
  ) async {
    final api = MockSubsonicApiClient();
    when(
      () => api.getCoverArtUrl(any(), size: any(named: 'size')),
    ).thenReturn('');
    final range = ValueNotifier((start: 0, end: -1));
    addTearDown(range.dispose);
    final songs = List.generate(
      2,
      (index) =>
          Song(id: '$index', title: 'Song $index', coverArt: 'cover-$index'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [subsonicApiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Column(
            children: [
              for (int i = 0; i < songs.length; i++)
                SongListViewportRow(
                  song: songs[i],
                  index: i,
                  coverRange: range,
                  contentPadding: EdgeInsets.zero,
                  onTap: () {},
                  onLongPress: () {},
                ),
            ],
          ),
        ),
      ),
    );
    verifyZeroInteractions(api);

    range.value = (start: 1, end: 1);
    await tester.pump();
    verify(() => api.getCoverArtUrl('cover-1', size: 192)).called(1);

    range.value = (start: 0, end: 0);
    await tester.pump();
    verify(() => api.getCoverArtUrl('cover-0', size: 192)).called(1);

    range.value = (start: 1, end: 1);
    await tester.pump();
    verifyNoMoreInteractions(api);
  });
}
