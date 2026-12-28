import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../platform/platform_file_bridge.dart' show httpExceptionReason;

enum LogLevel { debug, info, warn, error }

/// Session diagnostics for Settings → Export logs.
abstract final class Logger {
  static final _buffer = DiagnosticLog(
    releaseMode: kReleaseMode,
    console: (line) => debugPrint(line),
  );

  static void debug(String message, [dynamic error, StackTrace? stackTrace]) {
    _buffer.write(
      LogLevel.debug,
      message,
      error: error,
      stackTrace: stackTrace,
    );
  }

  static void debugWithTag(
    String tag,
    String message, [
    dynamic error,
    StackTrace? stackTrace,
  ]) {
    _buffer.write(
      LogLevel.debug,
      message,
      tag: tag,
      error: error,
      stackTrace: stackTrace,
    );
  }

  static void info(String message) {
    _buffer.write(LogLevel.info, message);
  }

  static void infoWithTag(String tag, String message) {
    _buffer.write(LogLevel.info, message, tag: tag);
  }

  static void warn(String message, [dynamic error]) {
    _buffer.write(LogLevel.warn, message, error: error);
  }

  static void warnWithTag(String tag, String message, [dynamic error]) {
    _buffer.write(LogLevel.warn, message, tag: tag, error: error);
  }

  static void error(String message, [dynamic error, StackTrace? stackTrace]) {
    _buffer.write(
      LogLevel.error,
      message,
      error: error,
      stackTrace: stackTrace,
    );
  }

  static void errorWithTag(
    String tag,
    String message, [
    dynamic error,
    StackTrace? stackTrace,
  ]) {
    _buffer.write(
      LogLevel.error,
      message,
      tag: tag,
      error: error,
      stackTrace: stackTrace,
    );
  }

  // ---------------------------------------------------------------------------
  // Log export
  // ---------------------------------------------------------------------------

  static const capacity = DiagnosticLog.capacity;

  static String exportLogs() => _buffer.exportLogs();

  static int get bufferedLineCount => _buffer.length;

  static Stream<int> get lineCountChanges => _buffer.lineCountChanges;

  static void clearBuffer() => _buffer.clear();
}

/// The app's release builds include the dev channel. Ordinary operations
/// belong in the user-initiated export, not in the system console.
final class DiagnosticLog {
  DiagnosticLog({required this.releaseMode, required this.console});

  final bool releaseMode;
  final void Function(String) console;
  static const capacity = 5000;
  static const _maxReleaseMessageLength = 2048;
  final _lines = ListQueue<String>(capacity);
  final _counts = StreamController<int>.broadcast();

  int get length => _lines.length;
  Stream<int> get lineCountChanges => _counts.stream;

  String exportLogs() => _lines.join('\n');

  void clear() {
    if (_lines.isEmpty) return;
    _lines.clear();
    if (_counts.hasListener) _counts.add(0);
  }

  void write(
    LogLevel level,
    String message, {
    String? tag,
    dynamic error,
    StackTrace? stackTrace,
  }) {
    if (releaseMode && level == LogLevel.debug) return;
    final printLine = !releaseMode || level.index >= LogLevel.warn.index;
    final now = DateTime.now().toIso8601String();
    final tagText = (tag == null || tag.isEmpty) ? '' : '[$tag]';
    final prefix = '[$now][${level.name.toUpperCase()}]$tagText ';
    final before = length;

    void append(String text) {
      final line = '$prefix$text';
      if (length == capacity) _lines.removeFirst();
      _lines.addLast(line);
      if (printLine) console(line);
    }

    append(_redact(message));
    if (error != null) {
      final detail = releaseMode
          ? '<redacted:${error.runtimeType}>'
          : _redact(error.toString());
      final reason = releaseMode ? httpExceptionReason(error) : null;
      append(reason == null ? 'error=$detail' : 'error=$detail reason=$reason');
    }
    if (stackTrace != null) {
      final trace = releaseMode
          ? '<omitted in release>'
          : _redact(stackTrace.toString());
      append('stackTrace=$trace');
    }
    if (_counts.hasListener && length != before) _counts.add(length);
  }

  static final _signedQuery = RegExp(
    r'([?&](?:u|t|s|p|api[_-]?key|password|token|access_token|auth|signature)=)[^&#\s]*',
    caseSensitive: false,
  );
  static final _userinfo = RegExp(
    r'(https?://)[^/\s?#@]+@',
    caseSensitive: false,
  );
  static final _credentials = RegExp(
    r'(\b(?:authorization|password|api[_-]?key|access_token|token)\s*[:=]\s*)(?:(?:Bearer|Basic)\s+)?(?:"[^"]*"|[^\s,;&]+)',
    caseSensitive: false,
  );
  static final _url = RegExp(r'(?:https?|file)://\S+', caseSensitive: false);
  static final _lineBreaks = RegExp(r'[\r\n]+');

  // Free-form fields can contain embedded quotes, spaces and even other
  // field names. Keep only the operational context before the first one.
  static final _privateFields = RegExp(
    r'\b(?:keyword|query|title|artist|album|file|path|pagePath|latestPath|'
    r'pageTitle|latestTitle|first|last|name|label|coverRef|cover|username|'
    r'authorization|password|api[_-]?key|access[_-]?token|token)["\x27]?\s*[:=]',
    caseSensitive: false,
  );

  String _redact(String text) {
    var safe = text;
    if (releaseMode) {
      final field = _privateFields.firstMatch(safe);
      if (field != null) safe = '${safe.substring(0, field.end)}<redacted>';
      safe = safe.replaceAll(_lineBreaks, ' ').replaceAll(_url, '<url>');
      if (safe.length > _maxReleaseMessageLength) {
        safe = '${safe.substring(0, _maxReleaseMessageLength)}…';
      }
    } else {
      safe = safe.replaceAllMapped(_userinfo, (m) => '${m[1]}<redacted>@');
    }
    if (safe.contains('?') || safe.contains('&')) {
      safe = safe.replaceAllMapped(_signedQuery, (m) => '${m[1]}<redacted>');
    }
    if (releaseMode) return safe;
    return safe.replaceAllMapped(_credentials, (m) => '${m[1]}<redacted>');
  }
}
