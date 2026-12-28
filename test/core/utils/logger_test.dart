import 'dart:io';

import 'package:echoes/core/utils/logger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('release export keeps actions in order even with only one warning', () {
    final console = <String>[];
    final log = DiagnosticLog(releaseMode: true, console: console.add);

    log.write(LogLevel.debug, 'verbose network probe');
    log.write(LogLevel.info, 'open full_player', tag: 'PLAYER');
    log.write(LogLevel.info, 'open sheet=play_queue', tag: 'NAV');
    log.write(LogLevel.warn, 'no connection', tag: 'API');
    log.write(LogLevel.info, 'close full_player', tag: 'PLAYER');

    final lines = log.exportLogs().split('\n');
    expect(lines, hasLength(4));
    expect(lines[0], endsWith('[INFO][PLAYER] open full_player'));
    expect(lines[1], endsWith('[INFO][NAV] open sheet=play_queue'));
    expect(lines[2], endsWith('[WARN][API] no connection'));
    expect(lines[3], endsWith('[INFO][PLAYER] close full_player'));
    expect(console, [lines[2]]);
  });

  test('release export strips credentials, user text and exception details', () {
    final console = <String>[];
    final log = DiagnosticLog(releaseMode: true, console: console.add);
    log.write(LogLevel.info, 'search query="private search"');
    log.write(LogLevel.info, 'edit title="private title" path="/private/path"');
    log.write(LogLevel.info, 'download file=/private/file with spaces');
    log.write(
      LogLevel.info,
      'stream https://private:pass@private.invalid/?other=private',
    );
    log.write(
      LogLevel.info,
      'request /rest/stream?u=private&t=private&s=private&p=private&apiKey=private',
    );
    log.write(LogLevel.info, 'auth password=one private phrase token=private');
    log.write(LogLevel.info, 'auth {"apiKey": "private token"}');
    log.write(
      LogLevel.error,
      'bad response\r\nAuthorization: Bearer private',
      error: StateError('private cause'),
      stackTrace: StackTrace.fromString('private trace'),
    );

    final exported = log.exportLogs();
    expect(exported, isNot(contains('private')));
    expect(exported, contains('search query=<redacted>'));
    expect(exported, contains('error=<redacted:StateError>'));
    expect(exported, contains('stackTrace=<omitted in release>'));
    expect(exported.split('\n'), hasLength(log.length));
    expect(console.join('\n'), isNot(contains('private')));
  });

  test('release HTTP errors only expose known reason codes', () {
    final console = <String>[];
    final log = DiagnosticLog(releaseMode: true, console: console.add);
    final uri = Uri.parse('https://private.invalid/private?token=private');
    for (final message in [
      'Connection closed before full header was received',
      'Content size exceeds specified contentLength. [private body]',
      'private error\nConnection timed out',
    ]) {
      log.write(
        LogLevel.error,
        'Uncaught zone error',
        error: HttpException(message, uri: uri),
        stackTrace: StackTrace.fromString('private trace'),
      );
    }
    final lines = log.exportLogs().split('\n');
    expect(console, lines);
    expect(lines, hasLength(9));
    expect(
      lines[1],
      endsWith('error=<redacted:HttpException> reason=incomplete_headers'),
    );
    expect(
      lines[4],
      endsWith('error=<redacted:HttpException> reason=body_too_long'),
    );
    expect(lines[7], endsWith('error=<redacted:HttpException>'));
    expect(log.exportLogs(), isNot(contains('private')));
    expect(log.exportLogs(), isNot(contains('Connection closed')));
  });

  test(
    'bounded session keeps the newest actions and clears the counter',
    () async {
      final log = DiagnosticLog(releaseMode: true, console: (_) {});
      for (var i = 0; i < DiagnosticLog.capacity - 1; i++) {
        log.write(LogLevel.info, 'action $i');
      }
      final changes = <int>[];
      final subscription = log.lineCountChanges.listen(changes.add);
      addTearDown(subscription.cancel);
      log.write(LogLevel.info, 'full');
      log.write(LogLevel.info, 'newest');
      final lines = log.exportLogs().split('\n');
      expect(lines, hasLength(DiagnosticLog.capacity));
      expect(lines.first, endsWith('action 1'));
      expect(lines.last, endsWith('newest'));
      log.clear();
      await Future<void>.delayed(Duration.zero);
      expect(changes, [DiagnosticLog.capacity, 0]);
      expect(log.exportLogs(), isEmpty);
    },
  );
}
