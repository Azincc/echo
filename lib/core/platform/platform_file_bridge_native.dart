import 'dart:io';

bool isSocketException(Object? error) => error is SocketException;

/// Only return fixed categories. HTTP errors may contain a URI or body bytes.
String? httpExceptionReason(Object error) {
  if (error is! HttpException) return null;
  const reasons = {
    'Socket closed before request was sent': 'closed_before_request',
    'Connection closed before response was received': 'closed_before_response',
    'Connection closed before full header was received': 'incomplete_headers',
    'Connection closed before full body was received': 'incomplete_body',
    'Connection closed while receiving data': 'closed_during_transfer',
    'Content size below specified contentLength': 'body_too_short',
    'Content size exceeds specified contentLength': 'body_too_long',
    'No content even though contentLength was specified': 'empty_body',
    'Request has been aborted': 'request_aborted',
    'Connection reset by peer': 'connection_reset',
    'Connection timed out': 'connection_timeout',
  };
  for (final entry in reasons.entries) {
    if (error.message.startsWith(entry.key)) return entry.value;
  }
  return null;
}

dynamic fileForPath(String path) => File(path);

bool fileExistsSync(String path) => File(path).existsSync();

Future<bool> fileExists(String path) => File(path).exists();

Future<int> fileLength(String path) => File(path).length();
