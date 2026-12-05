import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:echoes/core/constants/api_constants.dart';
import 'package:echoes/data/models/music_library.dart';

/// Subsonic 认证工具类
class SubsonicAuth {
  static Map<String, String> forLibrary(MusicLibrary? library) {
    if (library?.authType == MusicLibraryAuthType.apiKey &&
        library?.apiKey != null) {
      return generateApiKeyAuthParams(
        apiKey: library!.apiKey!,
        version: ApiConstants.apiVersion,
        clientName: ApiConstants.clientName,
        format: ApiConstants.format,
      );
    }
    if (library?.password != null) {
      return generateTokenAuthParams(
        username: library!.username ?? '',
        password: library.password!,
        version: ApiConstants.apiVersion,
        clientName: ApiConstants.clientName,
        format: ApiConstants.format,
      );
    }
    return {
      'v': ApiConstants.apiVersion,
      'c': ApiConstants.clientName,
      'f': ApiConstants.format,
    };
  }

  /// 生成随机 salt（用于 Token/Salt 认证）
  static String generateSalt() {
    final random = Random.secure();
    final values = List<int>.generate(16, (i) => random.nextInt(256));
    return base64Url.encode(values).substring(0, 16);
  }

  /// 生成 Token（MD5(password + salt)）
  static String generateToken(String password, String salt) {
    final bytes = utf8.encode(password + salt);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  /// 生成 Token/Salt 认证参数
  static Map<String, String> generateTokenAuthParams({
    required String username,
    required String password,
    required String version,
    required String clientName,
    required String format,
  }) {
    final salt = generateSalt();
    final token = generateToken(password, salt);

    return {
      'u': username,
      't': token,
      's': salt,
      'v': version,
      'c': clientName,
      'f': format,
    };
  }

  /// 生成 API Key 认证参数
  static Map<String, String> generateApiKeyAuthParams({
    required String apiKey,
    required String version,
    required String clientName,
    required String format,
  }) {
    return {'apiKey': apiKey, 'v': version, 'c': clientName, 'f': format};
  }
}
