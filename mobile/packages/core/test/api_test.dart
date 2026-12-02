import 'dart:convert' show jsonEncode;
import 'dart:io' show HandshakeException, HttpException, TlsException;
import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// An API whose every request fails with [status] and [body].
Event360Api failingApi(int status, Object? body) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example/v1'))
    ..interceptors.add(InterceptorsWrapper(
      onRequest: (o, h) => h.reject(DioException(requestOptions: o, response: Response(requestOptions: o, statusCode: status, data: body))),
    ));
  return Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), MemoryTokenStore(), dio: dio);
}

/// Answers every request with [status]; [paths] collects what was asked.
class _StatusAdapter implements HttpClientAdapter {
  _StatusAdapter(this.status, this.paths);
  final int status;
  final List<String> paths;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.path);
    return ResponseBody.fromString('{"message":"nope"}', status, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

/// Scripted server: [handle] answers each request (status + json body) or throws a DioException (a dropped connection).
class _ScriptAdapter implements HttpClientAdapter {
  _ScriptAdapter(this.handle, {this.grace});
  final (int, String) Function(RequestOptions o) handle;
  final paths = <String>[];

  /// Whether a response carries the server's grace-period header; by default every one does.
  final bool Function(RequestOptions o, int status)? grace;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.path);
    final (status, body) = handle(options);
    final g = grace?.call(options, status) ?? true;
    return ResponseBody.fromString(body, status, headers: {
      Headers.contentTypeHeader: ['application/json'],
      if (g) 'X-E360-Refresh-Grace': ['1'],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// Answers every request with the bytes 1, 2, 3 and hands the request to [seen].
class _BytesAdapter implements HttpClientAdapter {
  _BytesAdapter(this.seen);
  final void Function(RequestOptions) seen;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    seen(options);
    return ResponseBody.fromBytes([1, 2, 3], 200);
  }

  @override
  void close({bool force = false}) {}
}

/// A token store whose `save` fails once seeded (a full or locked keystore).
class _FailingSaveStore extends MemoryTokenStore {
  var _seeded = false;
  Future<void> seed(String a, String r) async {
    await super.save(a, r);
    _seeded = true;
  }

  @override
  Future<void> save(String access, String refresh) async {
    if (_seeded) throw StateError('keystore locked');
    await super.save(access, refresh);
  }
}

/// Saving and clearing both fail once seeded (a broken keystore); the marker still works.
class _BrokenStore extends MemoryTokenStore {
  var _seeded = false;
  Future<void> seed(String a, String r) async {
    await super.save(a, r);
    _seeded = true;
  }

  @override
  Future<void> save(String access, String refresh) async {
    if (_seeded) throw StateError('keystore locked');
    await super.save(access, refresh);
  }

  @override
  Future<void> clear() async {
    if (_seeded) throw StateError('keystore locked');
    await super.clear();
  }
}

class _NoMarkerStore extends MemoryTokenStore {
  @override
  Future<void> setRetryMarker(String marker) async => throw StateError('keystore locked');
}

void main() {
  group('verifyOtp', () {
    Future<(String?, MemoryTokenStore)> verify(String body) async {
      final store = MemoryTokenStore();
      final api = Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = _ScriptAdapter((o) => (200, body)));
      return (await api.verifyOtp('0979', '123456'), store);
    }

    test('returns the signed-in user id and saves the tokens', () async {
      final (id, store) = await verify('{"accessToken":"a","refreshToken":"r","user":{"id":"u7","phone":"0979"}}');
      expect(id, 'u7');
      expect(await store.accessToken(), 'a');
    });

    test('null when the response carries no user', () async {
      expect((await verify('{"accessToken":"a","refreshToken":"r"}')).$1, isNull);
      expect((await verify('{"accessToken":"a","refreshToken":"r","user":{"id":""}}')).$1, isNull);
    });
  });

  group('token refresh outcomes', () {
    ({Event360Api api, _ScriptAdapter ad, MemoryTokenStore store, List<int> ended}) setup((int, String) Function(RequestOptions) refresh,
        {void Function(MemoryTokenStore)? onStore, bool Function(RequestOptions, int)? grace}) {
      final store = MemoryTokenStore()..save('old', 'rt');
      onStore?.call(store);
      var fresh = false;
      final ad = _ScriptAdapter((o) {
        if (o.path == '/auth/refresh') {
          final r = refresh(o);
          if (r.$1 == 200) fresh = true;
          return r;
        }
        final auth = o.headers['Authorization'];
        return fresh && auth == 'Bearer new' ? (200, '{"id":"u","phone":"0","organizations":[]}') : (401, '{"message":"x"}');
      }, grace: grace);
      final api = Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      final ended = <int>[];
      api.onSessionExpired = () => ended.add(1);
      return (api: api, ad: ad, store: store, ended: ended);
    }

    const ok = (200, '{"accessToken":"new","refreshToken":"rt2"}');

    test('a connection that failed during refresh keeps the session and fails as a network error', () async {
      var drop = true;
      final h = setup((o) => drop ? throw DioException.connectionError(requestOptions: o, reason: 'offline') : ok);
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', true)));
      expect(h.ended, isEmpty);
      expect(await h.store.accessToken(), 'old');
      expect(await h.store.refreshToken(), 'rt');
      // a later request refreshes successfully
      drop = false;
      await h.api.myOrganizations();
      expect(await h.store.accessToken(), 'new');
      expect(h.ended, isEmpty);
    });

    test('a connect timeout during refresh keeps the session and fails as a network error', () async {
      var drop = true;
      final h = setup((o) => drop
          ? throw DioException.connectionTimeout(requestOptions: o, timeout: const Duration(seconds: 15))
          : ok);
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', true)));
      expect(h.ended, isEmpty);
      expect(await h.store.refreshToken(), 'rt');
      drop = false;
      await h.api.myOrganizations();
      expect(await h.store.accessToken(), 'new');
      expect(h.ended, isEmpty);
    });

    test('a connection closed after the refresh went out clears the tokens', () async {
      final h = setup((o) => throw DioException.connectionError(
          requestOptions: o, reason: 'Connection closed before full header was received', error: const HttpException('Connection closed before full header was received')));
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(h.ended.length, 1);
      expect(await h.store.accessToken(), isNull);
    });

    test('a refresh that may have reached the server clears the tokens and ends the session once', () async {
      final cases = <String, (int, String) Function(RequestOptions)>{
        'receiveTimeout': (o) => throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 20)),
        'sendTimeout': (o) => throw DioException.sendTimeout(requestOptions: o, timeout: const Duration(seconds: 20)),
        'cancel': (o) => throw DioException.requestCancelled(requestOptions: o, reason: 'x'),
        'unknown': (o) => throw DioException(requestOptions: o, type: DioExceptionType.unknown, error: 'boom'),
        '503': (o) => (503, '{"message":"down"}'),
        '429': (o) => (429, '{"message":"slow"}'),
        'non-map 2xx': (o) => (200, '[1,2]'),
        'missing tokens 2xx': (o) => (200, '{"accessToken":"new"}'),
      };
      for (final c in cases.entries) {
        final h = setup(c.value);
        await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)), reason: c.key);
        expect(h.ended.length, 1, reason: c.key);
        expect(await h.store.accessToken(), isNull, reason: c.key);
        expect(await h.store.refreshToken(), isNull, reason: c.key);
      }
    });

    test('an error while saving the new tokens clears them and ends the session', () async {
      final store = _FailingSaveStore();
      await store.seed('old', 'rt');
      final ended = <int>[];
      final ad = _ScriptAdapter((o) => o.path == '/auth/refresh' ? (200, '{"accessToken":"new","refreshToken":"rt2"}') : (401, '{"message":"x"}'));
      final api = Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      api.onSessionExpired = () => ended.add(1);
      await expectLater(api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(ended.length, 1);
      expect(await store.refreshToken(), isNull);
    });

    test('a refresh the server rejects (400, 401, 403) clears the tokens and ends the session once', () async {
      for (final code in [400, 401, 403]) {
        final h = setup((o) => (code, '{"message":"no"}'));
        await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
        expect(h.ended.length, 1, reason: '$code');
        expect(await h.store.accessToken(), isNull, reason: '$code');
      }
    });

    test('a lost refresh reply is retried once with the same token, never twice', () async {
      final sent = <Object?>[];
      var calls = 0;
      final h = setup((o) {
        sent.add((o.data as Map)['refreshToken']);
        calls++;
        if (calls == 1) throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 20));
        return ok;
      });
      await h.api.myOrganizations();
      expect(sent, ['rt', 'rt']);
      expect(h.ended, isEmpty);
      expect(await h.store.accessToken(), 'new');
      expect(await h.store.refreshToken(), 'rt2');
    });

    test('a refresh reply lost twice signs out once after exactly two requests', () async {
      final h = setup((o) => throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 20)));
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 2);
      expect(h.ended.length, 1);
      expect(await h.store.refreshToken(), isNull);
    });

    test('a lost reply then a 401 on the retry signs out; a 401 answer is never retried', () async {
      var calls = 0;
      final h = setup((o) {
        if (++calls == 1) throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 20));
        return (401, '{"message":"no"}');
      });
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 2);
      expect(h.ended.length, 1);
      final h2 = setup((o) => (401, '{"message":"no"}'));
      await expectLater(h2.api.myOrganizations(), throwsA(isA<ApiException>()));
      expect(h2.ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(h2.ended.length, 1);
    });

    test('a TLS failure on native never reached the server: tokens kept, no retry, no hook', () async {
      final errors = <String, Object? Function()>{
        'handshake': () => const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
        'tls': () => const TlsException('bad record mac'),
      };
      for (final c in errors.entries) {
        var bad = true;
        final h = setup((o) => bad ? throw DioException(requestOptions: o, type: DioExceptionType.unknown, error: c.value()) : ok);
        await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', true)), reason: c.key);
        expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 1, reason: c.key);
        expect(h.ended, isEmpty, reason: c.key);
        expect(await h.store.accessToken(), 'old', reason: c.key);
        expect(await h.store.refreshToken(), 'rt', reason: c.key);
        bad = false;
        await h.api.myOrganizations();
        expect(await h.store.accessToken(), 'new', reason: c.key);
      }
      // Dio's own badCertificate type (a custom certificate callback) is handled the same way.
      final h = setup((o) => throw DioException.badCertificate(requestOptions: o));
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', true)));
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(await h.store.refreshToken(), 'rt');
    });

    test('refresh requests use their own shorter timeouts', () async {
      final seen = <RequestOptions>[];
      final h = setup((o) {
        seen.add(o);
        return ok;
      });
      await h.api.myOrganizations();
      expect(seen.single.connectTimeout, const Duration(seconds: 5));
      expect(seen.single.receiveTimeout, const Duration(seconds: 20));
    });

    test('a lost reply: the retry is marked first and the marker is cleared with the new pair', () async {
      String? markerAtRetry;
      var calls = 0;
      late MemoryTokenStore store;
      final h = setup((o) {
        if (++calls == 1) throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 10));
        markerAtRetry = store.marker;
        return ok;
      }, onStore: (s) => store = s);
      await h.api.myOrganizations();
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 2);
      expect(markerAtRetry, isNotNull);
      expect(markerAtRetry, isNot(contains('rt2')));
      expect(await h.store.retryMarker(), isNull);
      expect(h.ended, isEmpty);
    });

    test('retry succeeded but saving and clearing both fail: the next refresh presents nothing and ends the session', () async {
      final store = _BrokenStore();
      await store.seed('old', 'rt');
      final sent = <Object?>[];
      var first = true;
      final ended = <int>[];
      final ad = _ScriptAdapter((o) {
        if (o.path == '/auth/refresh') {
          sent.add((o.data as Map)['refreshToken']);
          if (first) {
            first = false;
            throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 10));
          }
          return (200, '{"accessToken":"new","refreshToken":"rt2"}');
        }
        return (401, '{"message":"x"}');
      });
      final api = Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      api.onSessionExpired = () => ended.add(1);
      await expectLater(api.myOrganizations(), throwsA(isA<ApiException>()));
      expect(sent, ['rt', 'rt']);
      expect(ended.length, 1);
      await expectLater(api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(sent, ['rt', 'rt'], reason: 'no third presentation');
      expect(ended.length, 2, reason: 'the session ends again locally');
    });

    test('restart with the marker present: nothing is presented and the session ends locally', () async {
      final store = MemoryTokenStore()..save('old', 'rt-secret-token');
      await store.setRetryMarker(tokenMarker('rt-secret-token'));
      final ended = <int>[];
      final ad = _ScriptAdapter((o) => o.path == '/auth/refresh' ? ok : (401, '{"message":"x"}'));
      final api = Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      api.onSessionExpired = () => ended.add(1);
      await expectLater(api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(ad.paths.where((p) => p == '/auth/refresh'), isEmpty);
      expect(ended.length, 1);
      expect(await store.refreshToken(), isNull);
      expect(await store.retryMarker(), isNull);
    });

    test('a marker for another token does not block a refresh', () async {
      final store = MemoryTokenStore()..save('old', 'rt');
      await store.setRetryMarker(tokenMarker('something-else'));
      final ad = _ScriptAdapter((o) => o.path == '/auth/refresh' ? ok : ((o.headers['Authorization'] == 'Bearer new') ? (200, '{"id":"u","phone":"0","organizations":[]}') : (401, '{"message":"x"}')));
      final api = Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      await api.myOrganizations();
      expect(await store.refreshToken(), 'rt2');
    });

    test('a marker that cannot be saved means no retry and the session ends', () async {
      final store = _NoMarkerStore();
      await store.save('old', 'rt');
      final ended = <int>[];
      final ad = _ScriptAdapter((o) {
        if (o.path == '/auth/refresh') throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 10));
        return (401, '{"message":"x"}');
      });
      final api = Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      api.onSessionExpired = () => ended.add(1);
      await expectLater(api.myOrganizations(), throwsA(isA<ApiException>()));
      expect(ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(ended.length, 1);
    });

    test('server without the grace header: a lost reply is not retried, the session ends locally', () async {
      final h = setup((o) => throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 20)), grace: (o, s) => false);
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(h.ended.length, 1);
      expect(await h.store.refreshToken(), isNull);
    });

    test('the grace header seen on an earlier response allows the retry (any header case)', () async {
      var calls = 0;
      final h = setup((o) {
        if (++calls == 1) throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 20));
        return ok;
      });
      await h.api.myOrganizations();
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 2);
      expect(await h.store.refreshToken(), 'rt2');
    });

    test('the grace header on the failed attempt\'s own error response counts as seen', () async {
      var calls = 0;
      // only the refresh 503 carries it; the 401 that started the refresh does not
      final h = setup((o) => ++calls == 1 ? (503, '{"message":"down"}') : ok, grace: (o, s) => o.path == '/auth/refresh' && s == 503);
      await h.api.myOrganizations();
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 2);
      expect(h.ended, isEmpty);
    });

    test('a 503 without the header, and no header ever seen, is not retried', () async {
      final h = setup((o) => (503, '{"message":"down"}'), grace: (o, s) => false);
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(h.ended.length, 1);
    });

    test('a refresh that never left the phone is not retried and keeps the tokens', () async {
      final h = setup((o) => throw DioException.connectionError(requestOptions: o, reason: 'offline'));
      await expectLater(h.api.myOrganizations(), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', true)));
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(h.ended, isEmpty);
      expect(await h.store.refreshToken(), 'rt');
    });

    test('parallel 401s share the one retry', () async {
      var calls = 0;
      final h = setup((o) {
        if (++calls == 1) throw DioException.receiveTimeout(requestOptions: o, timeout: const Duration(seconds: 20));
        return ok;
      });
      await Future.wait([h.api.myOrganizations(), h.api.myOrganizations(), h.api.myOrganizations()]);
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 2);
      expect(h.ended, isEmpty);
    });

    test('parallel 401s share one refresh when it was not sent', () async {
      final h = setup((o) => throw DioException.connectionError(requestOptions: o, reason: 'offline'));
      final rs = await Future.wait([for (var i = 0; i < 3; i++) h.api.myOrganizations().then<Object?>((_) => null, onError: (Object e) => e)]);
      expect(rs.every((e) => e is ApiException && e.isNetwork), isTrue);
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(h.ended, isEmpty);
      expect(await h.store.refreshToken(), 'rt');
    });

    test('parallel 401s share one refresh when it cleared the session', () async {
      final h = setup((o) => (503, '{"message":"down"}'));
      final rs = await Future.wait([for (var i = 0; i < 3; i++) h.api.myOrganizations().then<Object?>((_) => null, onError: (Object e) => e)]);
      expect(rs.every((e) => e is ApiException && e.isUnauthorized), isTrue);
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 2);
      expect(h.ended.length, 1);
      expect(await h.store.accessToken(), isNull);
    });

    test('parallel 401s share one refresh', () async {
      final h = setup((o) => ok);
      await Future.wait([h.api.myOrganizations(), h.api.myOrganizations(), h.api.myOrganizations()]);
      expect(h.ad.paths.where((p) => p == '/auth/refresh').length, 1);
      expect(h.ended, isEmpty);
    });
  });

  group('onSessionExpired', () {
    Event360Api apiWith(int status, MemoryTokenStore store, List<String> paths) => Event360Api(
        const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), store,
        dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = _StatusAdapter(status, paths));

    test('a 401 that survives the refresh calls the hook once and clears the tokens', () async {
      final store = MemoryTokenStore()..save('a', 'r');
      final paths = <String>[];
      var ended = 0;
      final api = apiWith(401, store, paths)..onSessionExpired = () => ended++;
      await expectLater(api.me(), throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', true)));
      expect(ended, 1);
      expect(paths, ['/auth/me', '/auth/refresh']);
      expect(await store.accessToken(), isNull);
    });

    test('a failed sign-in (no session) does not call the hook', () async {
      final api = apiWith(401, MemoryTokenStore(), <String>[]);
      var ended = 0;
      api.onSessionExpired = () => ended++;
      await expectLater(api.passwordLogin('a@b.c', 'x'), throwsA(isA<ApiException>()));
      expect(ended, 0);
    });

    test('other errors do not call the hook', () async {
      final store = MemoryTokenStore()..save('a', 'r');
      final api = apiWith(403, store, <String>[]);
      var ended = 0;
      api.onSessionExpired = () => ended++;
      await expectLater(api.me(), throwsA(isA<ApiException>().having((e) => e.isForbidden, '403', true)));
      expect(ended, 0);
    });
  });

  test('SeatsChanged carries the reasonCode', () async {
    final api = failingApi(409, {'message': 'Some seats are no longer available', 'reasonCode': 'SEATS_NOT_AVAILABLE', 'takenSeats': ['A:1:1']});
    await expectLater(api.holdSeats('o', 'e', ['A:1:1'], 'x'), throwsA(isA<SeatsChanged>().having((e) => e.reasonCode, 'reasonCode', 'SEATS_NOT_AVAILABLE')));
  });

  test('ApiException carries reasonCode from the error body', () async {
    final api = failingApi(400, {'message': 'This code has been used up', 'reasonCode': 'USED_UP'});
    await expectLater(
      api.createOrder('e1', {'tt': 1}, idempotencyKey: 'k', promoCode: 'X'),
      throwsA(isA<ApiException>()
          .having((e) => e.status, 'status', 400)
          .having((e) => e.message, 'message', 'This code has been used up')
          .having((e) => e.reasonCode, 'reasonCode', 'USED_UP')),
    );
  });

  test('ApiException has no reasonCode when the body has none', () async {
    final api = failingApi(409, {'message': 'Some seats were just taken', 'takenSeats': ['A:1:1']});
    await expectLater(
      api.createOrder('e1', const {}, idempotencyKey: 'k', seats: ['A:1:1']),
      throwsA(isA<ApiException>().having((e) => e.reasonCode, 'reasonCode', isNull).having((e) => e.takenSeats, 'takenSeats', ['A:1:1'])),
    );
  });

  test('WaitlistEntry: an OFFERED entry is a live offer whatever its orderId; an expired one is not', () {
    Map<String, dynamic> row(String status, Duration left, {String? orderId}) => {
          'id': 'w1',
          'ticketTypeId': 'tt',
          'eventId': 'e1',
          'status': status,
          'quantity': 2,
          'position': null,
          'offeredQty': 2,
          'offerExpiresAt': DateTime.now().toUtc().add(left).toIso8601String(),
          'seatKeys': ['A:1:1', 'A:1:2'],
          'orderId': orderId,
          'event': {'id': 'e1', 'slug': 's', 'title': 'T', 'titleMy': null},
          'ticketType': {'id': 'tt', 'name': 'General', 'nameMy': null},
        };
    final reopened = WaitlistEntry.fromJson(row('OFFERED', const Duration(minutes: 5), orderId: 'old'));
    expect(reopened.isOffered, isTrue);
    expect(reopened.isSeated, isTrue);
    expect(reopened.seatKeys, ['A:1:1', 'A:1:2']);
    expect(WaitlistEntry.fromJson(row('OFFERED', const Duration(minutes: -1))).isOffered, isFalse);
    expect(WaitlistEntry.fromJson(row('PURCHASED', const Duration(minutes: 5))).isOffered, isFalse);
    expect(WaitlistEntry.fromJson(row('WAITING', Duration.zero)).isWaiting, isTrue);
  });

  test('WaitlistEntry counts the offer down on the server clock', () {
    final now = DateTime.now().toUtc();
    final e = WaitlistEntry.fromJson({
      'id': 'w1',
      'ticketTypeId': 'tt',
      'eventId': 'e1',
      'status': 'OFFERED',
      'quantity': 1,
      'serverNow': now.subtract(const Duration(hours: 1)).toIso8601String(), // the phone is an hour ahead
      'offerExpiresAt': now.subtract(const Duration(minutes: 55)).toIso8601String(),
    });
    expect(e.isOffered, isTrue);
    expect(e.offerExpiresAt!.difference(e.serverNow).inMinutes, inInclusiveRange(4, 5));
  });

  group('community api', () {
    const person = {'userId': 'u1', 'name': 'Ko Aung', 'photoUrl': null, 'listedByDefault': false};
    ({Event360Api api, List<RequestOptions> seen}) setup((int, String) Function(RequestOptions) handle) {
      final seen = <RequestOptions>[];
      final ad = _ScriptAdapter((o) {
        seen.add(o);
        return handle(o);
      });
      final api = Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), MemoryTokenStore(),
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      return (api: api, seen: seen);
    }

    test('profile calls', () async {
      const profile = '{"displayName":"Ko Aung","contacts":[],"exists":true}';
      final t = setup((o) => o.method == 'DELETE' && o.path == '/me/profile' ? (204, '') : (200, profile));
      expect((await t.api.myProfile()).displayName, 'Ko Aung');
      expect((await t.api.saveProfile({'company': 'Acme'})).exists, isTrue);
      await t.api.deleteProfile();
      expect((await t.api.deleteProfilePhoto()).exists, isTrue);
      expect((await t.api.uploadProfilePhoto([1, 2, 3], 'me.png')).exists, isTrue);
      expect(t.seen.map((o) => '${o.method} ${o.path}'), [
        'GET /me/profile',
        'PUT /me/profile',
        'DELETE /me/profile',
        'DELETE /me/profile/photo',
        'PUT /me/profile/photo',
      ]);
      expect(t.seen[1].data, {'company': 'Acme'});
      expect(t.seen[4].data, isA<FormData>());
    });

    test('community, listing, people, person', () async {
      final t = setup((o) {
        if (o.path.endsWith('/attendees')) return (200, '{"items":[${_j(person)}],"nextCursor":"c2"}');
        if (o.path.contains('/attendees/')) return (200, '{"userId":"u1","name":"Ko Aung","contacts":[{"kind":"EMAIL","value":"a@b.co","label":null}]}');
        return (200, '{"listing":{"state":"LISTED","source":"JOINED"},"readable":true,"counts":{"people":2}}');
      });
      expect((await t.api.community('e 1')).listingState, 'LISTED');
      expect((await t.api.setListed('e1', true)).people, 2);
      await t.api.communityPeople('e1', q: '', cursor: '');
      expect(t.seen.last.queryParameters, isEmpty);
      final page = await t.api.communityPeople('e1', q: 'ko', cursor: 'c1');
      expect(page.items.single.name, 'Ko Aung');
      expect(page.nextCursor, 'c2');
      expect((await t.api.communityPerson('e1', 'u1')).contacts.single.value, 'a@b.co');
      expect(t.seen.map((o) => '${o.method} ${o.path}'), [
        'GET /me/events/e%201/community',
        'PUT /me/events/e1/listing',
        'GET /me/events/e1/attendees',
        'GET /me/events/e1/attendees',
        'GET /me/events/e1/attendees/u1',
      ]);
      expect(t.seen[1].data, {'listed': true});
      expect(t.seen[3].queryParameters, {'q': 'ko', 'cursor': 'c1'});
    });

    test('myListings reads items, with the Myanmar title and optional fields', () async {
      final t = setup((o) => (200, '{"items":[{"eventId":"e1","title":"Gala","titleMy":"ပွဲ","startsAt":"2027-01-15T03:00:00Z","endsAt":"2027-01-15T10:00:00Z","state":"LISTED","source":"DEFAULT"},'
          '{"eventId":"e2","title":"Fair","startsAt":"2027-02-15T03:00:00Z","endsAt":"2027-02-15T10:00:00Z","state":"HIDDEN"}]}'));
      final l = await t.api.myListings();
      expect(t.seen.single.path, '/me/listings');
      expect(l.map((e) => (e.eventId, e.title, e.titleMy, e.state, e.source)), [('e1', 'Gala', 'ပွဲ', 'LISTED', 'DEFAULT'), ('e2', 'Fair', null, 'HIDDEN', null)]);
      expect(l.first.startsAt, DateTime.utc(2027, 1, 15, 3));
      expect(l.first.endsAt, DateTime.utc(2027, 1, 15, 10));
    });

    test('posts', () async {
      final post = '{"id":"p1","kind":"NEED","body":"hi","createdAt":"2027-01-15T03:00:00.000Z","author":${_j(person)},"mine":true,"reportedByMe":false}';
      final t = setup((o) {
        if (o.method == 'DELETE') return (204, '');
        if (o.path.endsWith('/report')) return (200, '{"ok":true}');
        if (o.method == 'POST') return (201, post);
        return (200, '{"items":[$post],"nextCursor":null}');
      });
      expect((await t.api.communityPosts('e1', 'NEED', cursor: 'x')).items.single.id, 'p1');
      await t.api.communityPosts('e1', 'OFFER', cursor: '');
      expect(t.seen.last.queryParameters, {'kind': 'OFFER'});
      t.seen.removeLast();
      expect((await t.api.createPost('e1', 'OFFER', 'hello')).mine, isTrue);
      await t.api.deletePost('e1', 'p1');
      await t.api.reportPost('e1', 'p1', reason: 'spam');
      await t.api.reportPost('e1', 'p1');
      expect(t.seen[0].queryParameters, {'kind': 'NEED', 'cursor': 'x'});
      expect(t.seen[1].data, {'kind': 'OFFER', 'body': 'hello'});
      expect(t.seen.map((o) => '${o.method} ${o.path}').skip(2), ['DELETE /me/events/e1/posts/p1', 'POST /me/events/e1/posts/p1/report', 'POST /me/events/e1/posts/p1/report']);
      expect(t.seen[3].data, {'reason': 'spam'});
      expect(t.seen[4].data, anyOf(isNull, isEmpty));
    });

    test('privatePhoto reads bytes with the bearer, drops the /v1 prefix, never public', () async {
      final store = MemoryTokenStore();
      await store.save('tok', 'rt');
      RequestOptions? seen;
      final ad = _BytesAdapter((o) => seen = o);
      final api = Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), store,
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      final bytes = await api.privatePhoto('/v1/me/events/e1/attendees/u1/photo?v=5');
      expect(bytes, isA<Uint8List>());
      expect(bytes, [1, 2, 3]);
      expect(seen!.responseType, ResponseType.bytes);
      expect(seen!.headers['Authorization'], 'Bearer tok');
      expect(seen!.uri.toString(), 'https://api.example/v1/me/events/e1/attendees/u1/photo?v=5');
      await api.privatePhoto('/v1/me/profile/photo?v=a1B2_c-3');
      expect(seen!.uri.toString(), 'https://api.example/v1/me/profile/photo?v=a1B2_c-3');
    });

    test('privatePhoto refuses anything that is not an API path', () async {
      final t = setup((o) => (200, ''));
      for (final bad in ['https://evil.example/x', '//evil.example/x', 'me/profile/photo', '/v1/media/abc.png', '/etc/passwd', '/v1/me/../x', '/v1/me/%2e%2e/x', '/v1/me/x?u=//h', '/v1/me//x', '/v1/me/x?v=1&u=2', '/v1/me/x?v=%2e', '/v1/me/']) {
        await expectLater(t.api.privatePhoto(bad), throwsA(isA<ArgumentError>()), reason: bad);
      }
      expect(t.seen, isEmpty);
    });

    test('a 410 is gone, with its reason code', () async {
      final api = failingApi(410, {'message': 'closed', 'reasonCode': 'COMMUNITY_CLOSED'});
      await expectLater(
          api.communityPeople('e1'), throwsA(isA<ApiException>().having((e) => e.isGone, 'gone', true).having((e) => e.reasonCode, 'reason', 'COMMUNITY_CLOSED')));
    });
  });

  group('listNoticeShown', () {
    Future<List<Map<String, dynamic>>> bodies(Future<void> Function(Event360Api) run) async {
      final sent = <Map<String, dynamic>>[];
      final ad = _ScriptAdapter((o) {
        sent.add(Map<String, dynamic>.from(o.data as Map));
        return o.path.endsWith('/registrations') ? (200, '{"ticketIds":["t"]}') : (500, '{"message":"x"}');
      });
      final api = Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), MemoryTokenStore(),
          dio: Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = ad);
      try {
        await run(api);
      } on ApiException {
        // createOrder's reply is not parsed here; only the request body matters.
      }
      return sent;
    }

    test('register sends it only when true', () async {
      expect((await bodies((a) => a.register('e', 'tt', 1))).single.containsKey('listNoticeShown'), isFalse);
      expect((await bodies((a) => a.register('e', 'tt', 1, listNoticeShown: true))).single['listNoticeShown'], true);
    });
    test('createOrder sends it only when true', () async {
      expect((await bodies((a) => a.createOrder('e', {'tt': 1}, idempotencyKey: 'k'))).single.containsKey('listNoticeShown'), isFalse);
      expect((await bodies((a) => a.createOrder('e', {'tt': 1}, idempotencyKey: 'k', listNoticeShown: true))).single['listNoticeShown'], true);
    });
  });
}

String _j(Object o) => jsonEncode(o);
