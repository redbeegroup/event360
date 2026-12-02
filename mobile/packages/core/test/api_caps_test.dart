import 'package:dio/dio.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records every request's path and capability header; answers by [handle].
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handle);
  final (int, String) Function(RequestOptions o, int n) handle;
  final seen = <(String path, Object? caps, Object? auth)>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    seen.add((options.path, options.headers['X-E360-Caps'], options.headers['Authorization']));
    final (status, body) = handle(options, seen.length);
    return ResponseBody.fromString(body, status, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

Event360Api _api(_Adapter a, MemoryTokenStore store) {
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example/v1'))..httpClientAdapter = a;
  return Event360Api(const AppConfig(app: Event360App.user, apiBaseUrl: 'https://api.example'), store, dio: dio);
}

void main() {
  test('the capability is tables', () => expect(kClientCaps, 'tables'));

  test('every request carries the capability header', () async {
    // public request, no session
    final pub = _Adapter((o, n) => (200, '[]'));
    await _api(pub, MemoryTokenStore()).categories();
    expect(pub.seen.single.$2, kClientCaps);
    expect(pub.seen.single.$3, isNull);

    // signed in
    final store = MemoryTokenStore();
    await store.save('acc-1', 'ref-1');
    final signed = _Adapter((o, n) => (200, '[]'));
    await _api(signed, store).myTickets();
    expect(signed.seen.single.$2, kClientCaps);
    expect(signed.seen.single.$3, 'Bearer acc-1');

    // 401, token refresh, and the retried request: all three carry it
    final store2 = MemoryTokenStore();
    await store2.save('old', 'ref-2');
    final retry = _Adapter((o, n) {
      if (o.path == '/auth/refresh') return (200, '{"accessToken":"new","refreshToken":"ref-3"}');
      return o.headers['Authorization'] == 'Bearer new' ? (200, '[]') : (401, '{"message":"expired"}');
    });
    await _api(retry, store2).myTickets();
    expect(retry.seen.map((e) => e.$1), ['/me/tickets', '/auth/refresh', '/me/tickets']);
    expect(retry.seen.map((e) => e.$2), everyElement(kClientCaps));
    expect(retry.seen.last.$3, 'Bearer new');
  });
}
