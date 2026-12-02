import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where access/refresh tokens live. Secure storage on devices; an in-memory version for tests.
abstract class TokenStore {
  Future<String?> accessToken();
  Future<String?> refreshToken();
  Future<void> save(String access, String refresh);
  Future<void> clear();

  /// A marker naming the refresh token that was presented a second time (see [tokenMarker]), or null. Written
  /// before that second presentation and removed by [save] and [clear], so a token that may already have been
  /// presented twice is recognised after a restart or a failed save and is never presented again.
  Future<String?> retryMarker();
  Future<void> setRetryMarker(String marker);
}

/// What the retry marker holds for [refreshToken]: its last characters, never the token itself.
String tokenMarker(String refreshToken) => refreshToken.length <= 8 ? refreshToken : refreshToken.substring(refreshToken.length - 8);

class SecureTokenStore implements TokenStore {
  /// [prefix] keeps apps apart when they share storage (e.g. the user and crew web previews on one origin).
  SecureTokenStore([FlutterSecureStorage? storage, String prefix = 'e360']) : _s = storage ?? const FlutterSecureStorage(), _a = '${prefix}_access', _r = '${prefix}_refresh',
        _m = '${prefix}_retry';
  final FlutterSecureStorage _s;
  final String _a;
  final String _r;
  final String _m;

  @override
  Future<String?> accessToken() => _s.read(key: _a);
  @override
  Future<String?> refreshToken() => _s.read(key: _r);
  @override
  Future<void> save(String access, String refresh) async {
    await _s.write(key: _a, value: access);
    await _s.write(key: _r, value: refresh);
    await _s.delete(key: _m);
  }

  @override
  Future<String?> retryMarker() => _s.read(key: _m);
  @override
  Future<void> setRetryMarker(String marker) => _s.write(key: _m, value: marker);

  @override
  Future<void> clear() async {
    await _s.delete(key: _a);
    await _s.delete(key: _r);
    await _s.delete(key: _m);
  }
}

class MemoryTokenStore implements TokenStore {
  String? _access;
  String? _refresh;
  String? _marker;

  /// The retry marker, for tests.
  String? get marker => _marker;
  @override
  Future<String?> retryMarker() async => _marker;
  @override
  Future<void> setRetryMarker(String marker) async => _marker = marker;
  @override
  Future<String?> accessToken() async => _access;
  @override
  Future<String?> refreshToken() async => _refresh;
  @override
  Future<void> save(String access, String refresh) async {
    _access = access;
    _refresh = refresh;
    _marker = null;
  }

  @override
  Future<void> clear() async {
    _access = null;
    _refresh = null;
    _marker = null;
  }
}
