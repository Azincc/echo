/// Describes the configured endpoint. A DNS name alone cannot reveal whether
/// split DNS routes it through the LAN or the public internet.
String serverRouteScope(String url) {
  final host = Uri.tryParse(
    url,
  )?.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
  if (host == null || host.isEmpty) return '网络类型未知';
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local') ||
      host.endsWith('.lan') ||
      host.endsWith('.home.arpa')) {
    return '内网';
  }
  if (host.contains(':')) {
    try {
      final bytes = Uri.parseIPv6Address(host.split('%').first);
      if (bytes.take(10).every((n) => n == 0) &&
          bytes[10] == 255 &&
          bytes[11] == 255) {
        return _ipv4Scope(bytes.sublist(12));
      }
      if ((bytes[0] & 0xfe) == 0xfc ||
          (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) ||
          (bytes.take(15).every((n) => n == 0) && bytes[15] == 1)) {
        return '内网';
      }
      return (bytes[0] & 0xe0) == 0x20 ? '外网' : '网络类型未知';
    } on FormatException {
      return '网络类型未知';
    }
  }
  try {
    return _ipv4Scope(Uri.parseIPv4Address(host));
  } on FormatException {
    return '网络类型未知';
  }
}

String _ipv4Scope(List<int> bytes) {
  final a = bytes[0], b = bytes[1];
  if (a == 10 ||
      a == 127 ||
      (a == 172 && b >= 16 && b <= 31) ||
      (a == 192 && b == 168) ||
      (a == 169 && b == 254)) {
    return '内网';
  }
  if (a == 0 || a >= 224 || (a == 100 && b >= 64 && b <= 127)) return '网络类型未知';
  return '外网';
}
