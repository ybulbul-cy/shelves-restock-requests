import 'package:flutter/foundation.dart';

/// Build-time configuration. The API base URL is supplied with
/// `--dart-define=API_BASE_URL=...`; nothing is hardcoded.
class AppConfig {
  AppConfig._(this.baseUrl);

  final Uri baseUrl;

  static const String _raw = String.fromEnvironment('API_BASE_URL');

  /// Validates [raw]. Release builds accept only `https`; debug builds also
  /// accept `http` for a local development server (NFR-01).
  static AppConfig parse(String raw, {bool release = kReleaseMode}) {
    final value = raw.trim();
    if (value.isEmpty) {
      throw const ConfigError('API_BASE_URL is not set');
    }
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const ConfigError('API_BASE_URL is not a valid absolute URL');
    }
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw const ConfigError('API_BASE_URL must not contain credentials, query or fragment');
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'https' && !(scheme == 'http' && !release)) {
      throw const ConfigError('API_BASE_URL must use https');
    }
    final path = uri.path.endsWith('/') ? uri.path.substring(0, uri.path.length - 1) : uri.path;
    return AppConfig._(uri.replace(path: path));
  }

  static AppConfig fromEnvironment() => parse(_raw);
}

class ConfigError implements Exception {
  const ConfigError(this.message);
  final String message;
  @override
  String toString() => 'ConfigError: $message';
}
