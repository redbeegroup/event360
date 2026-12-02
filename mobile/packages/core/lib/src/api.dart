import 'dart:typed_data' show Uint8List;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'app_config.dart';
import 'community.dart';
import 'org_community.dart';
import 'crew.dart';
import 'streams.dart';
import 'models.dart';
import 'notifications.dart';
import 'orders.dart';
import 'places.dart';
import 'org.dart';
import 'tls_error.dart';
import 'token_store.dart';

/// Error with a user-presentable message from the API (`message` field) and the HTTP status.
class ApiException implements Exception {
  ApiException(this.status, this.message, {this.takenSeats = const [], this.reasonCode, this.tables = const [], this.details});
  final int? status;
  final String message;

  /// A machine-readable reason from the error body (e.g. a rejected promo code's `USED_UP`), for localized text.
  final String? reasonCode;

  /// Seat keys that were just taken (409 on a seated order).
  final List<String> takenSeats;

  /// Table keys a whole-table refusal names (409 `WHOLE_TABLE`, `TABLE_IN_USE`).
  final List<String> tables;

  /// The error body when it was a JSON object (extra figures of a refusal), else null.
  final Map<String, dynamic>? details;

  bool get isRateLimited => status == 429;
  bool get isUnauthorized => status == 401;
  bool get isForbidden => status == 403;
  bool get isNotFound => status == 404;
  bool get isGone => status == 410;
  bool get isNetwork => status == null;

  @override
  String toString() => message;
}

/// What this client can draw and buy; sent as `X-E360-Caps` on every request so the server can tell a current app from an older one.
const kClientCaps = 'tables';

final _photoPath = RegExp(r'^/v1/me(/[A-Za-z0-9_-]+)+(\?v=[A-Za-z0-9_-]+)?$');

/// The organizer's photo route for one person of an event's attendee view, and nothing else.
final _staffPhotoPath = RegExp(r'^/v1/organizations/[A-Za-z0-9-]+/events/[A-Za-z0-9-]+/community/attendees/[A-Za-z0-9-]+/photo(\?v=[A-Za-z0-9_-]+)?$');

/// Runs a parser of an answer; an answer that is missing a key or has a garbled value becomes the client's ordinary failure
/// ([ApiException] `BAD_RESPONSE`) instead of a raw TypeError or FormatException.
T _readable<T>(T Function() parse) {
  try {
    return parse();
  } on TypeError {
    throw ApiException(200, 'Unexpected answer from the server', reasonCode: 'BAD_RESPONSE');
  } on FormatException {
    throw ApiException(200, 'Unexpected answer from the server', reasonCode: 'BAD_RESPONSE');
  }
}

/// Typed client for the Event 360 API. Adds the access token, refreshes it once on 401, and
/// converts errors to [ApiException].
class Event360Api {
  Event360Api(AppConfig config, this.tokens, {Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: '${config.apiBaseUrl}/v1',
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
            )) {
    // The server marks every response when it supports the refresh grace period (an old server during a rolling deploy
    // does not). Dio's header lookup is case-insensitive; on the web the server exposes it through CORS.
    _dio.interceptors.add(InterceptorsWrapper(
      onResponse: (r, handler) {
        _noteGrace(r);
        handler.next(r);
      },
      onError: (e, handler) {
        final r = e.response;
        if (r != null) _noteGrace(r);
        handler.next(e);
      },
    ));
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final access = await tokens.accessToken();
        if (access != null && options.extra['auth'] != false) options.headers['Authorization'] = 'Bearer $access';
        // Tells the server this app draws and buys tables (read by nothing yet)
        options.headers['X-E360-Caps'] = kClientCaps;
        handler.next(options);
      },
      onError: (e, handler) async {
        final retried = e.requestOptions.extra['retried'] == true;
        var announced = false;
        if (e.response?.statusCode == 401 && !retried && e.requestOptions.extra['auth'] != false) {
          final out = await _refresh();
          // Requests sharing one refresh that cleared the session sign the user out once, not once each.
          announced = out.announced;
          if (!out.ok && out.failure == null) out.announced = true;
          if (out.ok) {
            final opts = e.requestOptions..extra['retried'] = true;
            opts.headers['Authorization'] = 'Bearer ${await tokens.accessToken()}';
            try {
              return handler.resolve(await _dio.fetch(opts));
            } on DioException catch (e2) {
              return handler.next(e2);
            }
          }
          if (out.failure != null) {
            // The refresh request never reached the server, so the old refresh token is unused and the session is still good.
            // The request fails with what went wrong, the tokens stay, and the next request refreshes again.
            final f = out.failure!;
            return handler.next(DioException(requestOptions: e.requestOptions, response: f.response, type: f.type, error: f.error, message: f.message));
          }
        }
        if (e.response?.statusCode == 401 && e.requestOptions.extra['auth'] != false && !announced) onSessionExpired?.call();
        handler.next(e);
      },
    ));
  }

  final Dio _dio;
  final TokenStore tokens;
  Future<_Refresh>? _refreshing;
  bool _graceSeen = false;

  void _noteGrace(Response<dynamic> r) {
    if (r.headers.value('x-e360-refresh-grace') == '1') _graceSeen = true;
  }

  /// Called when a signed-in request still gets 401 after the token refresh (the session is over). The app signs the
  /// user out here, once, instead of every screen handling it. Requests that carry no session (sign-in, refresh) never call it.
  void Function()? onSessionExpired;

  /// One refresh at a time, shared by every request that needs it. Three outcomes: done; not sent (the request certainly
  /// never reached the server: the tokens are kept and a later request tries again); or cleared (anything else: this
  /// device's tokens are cleared and the session is over here).
  ///
  /// The server rotates refresh tokens and treats a reused rotated token as theft, revoking the user's sessions on every
  /// device. Keeping the old token is therefore only safe when the server cannot have seen the request: a failed connect
  /// ([DioExceptionType.connectionError]) or a connect that timed out ([DioExceptionType.connectionTimeout]). Every other
  /// failure may have happened after the server rotated the token (a lost response, a receive or send timeout, a 5xx or
  /// 429 answer, an unreadable body, a failure saving the new tokens), and replaying the old token later could sign the
  /// user out everywhere, so those clear the tokens and cost only this device's session. On the web an XHR error or
  /// timeout says nothing about whether the request was sent, so nothing counts as not sent there.
  Future<_Refresh> _refresh() => _refreshing ??= () async {
        try {
          final rt = await tokens.refreshToken();
          if (rt == null) return _Refresh.rejected();
          // A token that was (or may have been) presented twice is never presented again: a third presentation, or one
          // after the grace period, would end every session of the user on every device.
          if (_presentedTwice.contains(rt) || await tokens.retryMarker() == tokenMarker(rt)) {
            await tokens.clear();
            return _Refresh.rejected();
          }
          try {
            return await _presentRefresh(rt);
          } on DioException catch (e) {
            if (_neverSent(e)) return _Refresh.notSent(e);
            // The reply may have been lost after the server rotated the token. The server accepts that same token exactly
            // once more for a short grace period, so present it once, at once. That second answer is final: never a third.
            if (_answered4xx(e)) {
              await tokens.clear();
              return _Refresh.rejected();
            }
            // Against a server without the grace period (an old pod during a rolling deploy) a second presentation is a
            // theft signal that ends every session of the user, so only retry once the server has said it supports it.
            if (!_graceSeen) {
              await tokens.clear();
              return _Refresh.rejected();
            }
            // Web: several tabs share the token storage but not this single-flight, so two tabs can refresh at once and
            // one of them may present a rotated token. That is accepted; the server's grace period absorbs it.
            _presentedTwice.add(rt);
            try {
              // Written before the retry goes out: if the app dies or the new pair cannot be saved, the token is still
              // recognised as spent next time and not presented a third time.
              await tokens.setRetryMarker(tokenMarker(rt));
              return await _presentRefresh(rt);
            } catch (_) {
              await tokens.clear();
              return _Refresh.rejected();
            }
          }
        } catch (_) {
          try {
            await tokens.clear();
          } catch (_) {
            // The storage is broken; the markers keep the spent token from being presented again.
          }
          return _Refresh.rejected();
        } finally {
          _refreshing = null;
        }
      }();

  /// Refresh tokens already presented twice in this process; never presented again.
  final _presentedTwice = <String>{};

  Future<_Refresh> _presentRefresh(String rt) async {
    final r = await _dio.post<Map<String, dynamic>>('/auth/refresh',
        data: {'refreshToken': rt},
        // A shorter connect timeout than the client's, so the retry starts well inside the server's 60 s grace period; the
        // receive timeout stays at 20 s because a slow but successful renewal under load must not sign the user out.
        options: Options(extra: {'auth': false}, connectTimeout: const Duration(seconds: 5), receiveTimeout: const Duration(seconds: 20)));
    final access = r.data!['accessToken'] as String;
    final refresh = r.data!['refreshToken'] as String;
    try {
      await tokens.save(access, refresh);
    } catch (_) {
      // Saving failed after the server rotated the token: the token cannot be presented again, so this is not retried.
      try {
        await tokens.clear();
      } catch (_) {
        // The marker and the in-memory set still keep it from being presented again.
      }
      return _Refresh.rejected();
    }
    return _Refresh.ok();
  }

  static bool _answered4xx(DioException e) {
    final c = e.response?.statusCode;
    return c != null && c >= 400 && c < 500;
  }

  static bool _neverSent(DioException e) {
    if (kIsWeb) return false;
    // A TLS failure (a captive portal's certificate) means no request was sent. A real handshake failure arrives as
    // `unknown` with the dart:io exception as its error; `badCertificate` only comes from a custom certificate callback.
    if (e.type == DioExceptionType.badCertificate || isTlsFailure(e.error)) return true;
    if (e.type != DioExceptionType.connectionError && e.type != DioExceptionType.connectionTimeout) return false;
    // Dio also reports a connection closed after the request went out (before the response headers) as a connectionError.
    return !'${e.error} ${e.message}'.contains('closed before full header');
  }

  Future<T> _call<T>(Future<Response<dynamic>> Function() send, T Function(dynamic data) parse) async {
    try {
      final r = await send();
      return parse(r.data);
    } on DioException catch (e) {
      final data = e.response?.data;
      var msg = 'Network error';
      if (data is Map && data['message'] != null) {
        final m = data['message'];
        msg = m is List ? m.join(', ') : m.toString();
      } else if (e.response != null) {
        msg = 'HTTP ${e.response!.statusCode}';
      }
      final taken = data is Map && data['takenSeats'] is List ? (data['takenSeats'] as List).whereType<String>().toList() : const <String>[];
      final reasonCode = data is Map && data['reasonCode'] is String ? data['reasonCode'] as String : null;
      final tables = data is Map && data['tables'] is List ? (data['tables'] as List).whereType<String>().toList() : const <String>[];
      throw ApiException(e.response?.statusCode, msg, takenSeats: taken, reasonCode: reasonCode, tables: tables, details: data is Map<String, dynamic> ? data : null);
    }
  }

  // ───── Catalog & events (public) ─────

  Future<List<Category>> categories() => _call(
        () => _dio.get('/categories', options: Options(extra: {'auth': false})),
        (d) => (d as List).map((c) => Category.fromJson(c as Map<String, dynamic>)).toList(),
      );

  Future<EventPage> events({String? q, String? category, String? city, bool? free, DateTime? from, DateTime? to, int page = 1, int limit = 20}) =>
      _call(
        () => _dio.get('/events', queryParameters: {
          if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
          if (category != null) 'category': category,
          if (city != null && city.isNotEmpty) 'city': city,
          if (free != null) 'free': '$free',
          if (from != null) 'from': from.toUtc().toIso8601String(),
          if (to != null) 'to': to.toUtc().toIso8601String(),
          'page': page,
          'limit': limit,
        }, options: Options(extra: {'auth': false})),
        (d) => EventPage.fromJson(d as Map<String, dynamic>),
      );

  Future<EventSummary> event(String idOrSlug) => _call(
        () => _dio.get('/events/${Uri.encodeComponent(idOrSlug)}', options: Options(extra: {'auth': false})),
        (d) => EventSummary.fromJson(d as Map<String, dynamic>),
      );

  /// The raw event JSON (what [event] parses), for the offline event cache.
  Future<Map<String, dynamic>> eventRaw(String idOrSlug) => _call(
        () => _dio.get('/events/${Uri.encodeComponent(idOrSlug)}', options: Options(extra: {'auth': false})),
        (d) => d as Map<String, dynamic>,
      );

  /// Organizer announcements for an event the signed-in user holds a ticket for.
  Future<List<EventAnnouncement>> eventAnnouncements(String eventId) => _call(
        () => _dio.get('/me/events/${Uri.encodeComponent(eventId)}/announcements'),
        (d) => (d as List).map((a) => EventAnnouncement.fromJson(a as Map<String, dynamic>)).toList(),
      );

  Future<OrganizerProfile> organizer(String slug) => _call(
        () => _dio.get('/organizers/${Uri.encodeComponent(slug)}', options: Options(extra: {'auth': false})),
        (d) => OrganizerProfile.fromJson(d as Map<String, dynamic>),
      );

  /// URL of the event's iCalendar file ("Add to calendar").
  Uri calendarUri(String eventId) => Uri.parse('${_dio.options.baseUrl}/events/$eventId/calendar.ics');

  // ───── Auth (phone OTP) ─────

  /// Returns the dev code when the server echoes it (dev environment only).
  Future<String?> requestOtp(String phone) => _call(
        () => _dio.post('/auth/otp/request', data: {'phone': phone}, options: Options(extra: {'auth': false})),
        (d) => (d as Map<String, dynamic>)['devCode'] as String?,
      );

  /// Signs in; returns the id of the user the server signed in (null if the response carries none).
  Future<String?> verifyOtp(String phone, String code) async {
    final d = await _call(
      () => _dio.post('/auth/otp/verify', data: {'phone': phone, 'code': code}, options: Options(extra: {'auth': false})),
      (d) => d as Map<String, dynamic>,
    );
    await tokens.save(d['accessToken'] as String, d['refreshToken'] as String);
    final user = d['user'];
    final id = user is Map ? user['id'] : null;
    return id is String && id.isNotEmpty ? id : null;
  }

  Future<Me> me() => _call(() => _dio.get('/auth/me'), (d) => Me.fromJson(d as Map<String, dynamic>));

  Future<void> logout() => tokens.clear();

  // ───── Registration & tickets ─────

  /// [listNoticeShown]: true when the buyer was shown the "this event lists attendees by name" notice before confirming.
  Future<List<String>> register(String eventId, String ticketTypeId, int quantity, {bool listNoticeShown = false}) => _call(
        () => _dio.post('/events/$eventId/registrations',
            data: {'ticketTypeId': ticketTypeId, 'quantity': quantity, if (listNoticeShown) 'listNoticeShown': true}),
        (d) => ((d as Map<String, dynamic>)['ticketIds'] as List).cast<String>(),
      );

  // ───── Waitlist ─────

  /// Joins the line of a sold-out ticket type for [quantity] tickets (1..maxPerOrder). 409 when it is not sold out, the
  /// line is closed or paused, the buyer is already in line, or the per-person limit is reached.
  Future<WaitlistJoin> joinWaitlist(String ticketTypeId, int quantity) => _call(
        () => _dio.post('/ticket-types/$ticketTypeId/waitlist', data: {'quantity': quantity}),
        (d) => WaitlistJoin.fromJson(d as Map<String, dynamic>),
      );

  Future<void> leaveWaitlist(String ticketTypeId) => _call(() => _dio.delete('/ticket-types/$ticketTypeId/waitlist'), (_) {});

  /// The buyer's entries: active ones (place in line, or a live offer with its expiry and seat keys) and recently ended ones.
  Future<List<WaitlistEntry>> myWaitlist() => _call(
        () => _dio.get('/me/waitlist'),
        (d) => (d as List).map((x) => WaitlistEntry.fromJson(x as Map<String, dynamic>)).toList(),
      );

  // ───── Notifications ─────

  Future<Inbox> notifications({DateTime? before, int limit = 30}) => _call(
        () => _dio.get('/me/notifications', queryParameters: {'limit': limit, if (before != null) 'before': before.toIso8601String()}),
        (d) => Inbox.fromJson(d as Map<String, dynamic>),
      );

  /// ids empty → mark everything read.
  Future<void> markNotificationsRead([List<String> ids = const []]) =>
      _call(() => _dio.post('/me/notifications/read', data: {if (ids.isNotEmpty) 'ids': ids}), (_) {});

  Future<void> registerDevice(String pushToken, String platform, {String appId = 'user_app'}) =>
      _call(() => _dio.post('/me/devices', data: {'pushToken': pushToken, 'platform': platform, 'appId': appId}), (_) {});

  Future<void> removeDevice(String pushToken) => _call(() => _dio.post('/me/devices/remove', data: {'pushToken': pushToken}), (_) {});

  // ───── Paid checkout ─────

  Future<List<PaymentMethod>> paymentMethods() => _call(
        () => _dio.get('/payments/methods', options: Options(extra: {'auth': false})),
        (d) => (d as List).map((x) => PaymentMethod.fromJson(x as Map<String, dynamic>)).toList(),
      );

  /// Creates an order (free → confirmed with tickets; paid → seats held for 10 minutes).
  ///
  /// [seats] (seated events) are seat keys; they are claimed all or none, and a 409 carries [ApiException.takenSeats].
  /// [listNoticeShown]: true when the buyer was shown the attendee-list notice before confirming (sent only when true).
  /// [waitlistEntryId] buys from the buyer's live waitlist offer (see [myWaitlist]); other types may be added from normal sale.
  Future<Order> createOrder(String eventId, Map<String, int> quantities,
          {required String idempotencyKey, String channel = 'APP', String? promoCode, List<String> seats = const [], String? waitlistEntryId, bool listNoticeShown = false}) =>
      _call(
        () => _dio.post('/events/$eventId/orders', data: {
          'items': [for (final e in quantities.entries) if (e.value > 0) {'ticketTypeId': e.key, 'quantity': e.value}],
          if (seats.isNotEmpty) 'seats': seats,
          'idempotencyKey': idempotencyKey,
          'channel': channel,
          if (promoCode != null && promoCode.isNotEmpty) 'promoCode': promoCode,
          if (waitlistEntryId != null) 'waitlistEntryId': waitlistEntryId,
          if (listNoticeShown) 'listNoticeShown': true,
        }),
        (d) => Order.fromJson(d as Map<String, dynamic>),
      );

  /// Seat map and live availability of a seated event (cheap to poll: the server caches it for 2 s).
  Future<SeatMapData> seatMap(String eventId) => _call(
        () => _dio.get('/events/$eventId/seats', options: Options(extra: {'auth': false})),
        (d) => SeatMapData.fromJson(d as Map<String, dynamic>),
      );

  /// Server-picked seats (adjacent where possible). Holds nothing. 409 'Not enough seats together' when none fit.
  /// With [waitlistEntryId] (the buyer's live offer) the seats reserved for them count as free; that call is signed in.
  Future<List<String>> bestSeats(String eventId, String ticketTypeId, int quantity, {String? waitlistEntryId}) => _call(
        () => _dio.post('/events/$eventId/seats/best',
            data: {'ticketTypeId': ticketTypeId, 'quantity': quantity, if (waitlistEntryId != null) 'waitlistEntryId': waitlistEntryId},
            options: waitlistEntryId == null ? Options(extra: {'auth': false}) : null),
        (d) => ((d as Map<String, dynamic>)['seats'] as List).cast<String>(),
      );

  /// Gives back one of the holder's free tickets before the event starts; its seat goes back on sale.
  Future<void> cancelTicket(String ticketId) => _call(() => _dio.post('/me/tickets/$ticketId/cancel'), (_) {});

  /// Previews a promo code. [seats] (seat keys of a seated order) count as one ticket of their own type each; [quantities] may then be empty.
  Future<PromoCheck> checkPromo(String eventId, String code, Map<String, int> quantities, {List<String> seats = const []}) => _call(
        () => _dio.post('/events/$eventId/promo-check', data: {
          'code': code,
          'items': [for (final e in quantities.entries) if (e.value > 0) {'ticketTypeId': e.key, 'quantity': e.value}],
          if (seats.isNotEmpty) 'seats': seats,
        }),
        (d) => PromoCheck.fromJson(d as Map<String, dynamic>),
      );

  /// Sends a ticket to another phone number; returns the masked number it went to.
  Future<String> transferTicket(String ticketId, String phone) =>
      _call(() => _dio.post('/me/tickets/$ticketId/transfer', data: {'phone': phone}), (d) => (d as Map<String, dynamic>)['to'] as String);

  // ───── Sharing a table's tickets (the host sends places to guests by phone number) ─────

  /// Events where the caller hosts places or holds several outright.
  Future<List<PlacesEvent>> myPlaces() => _call(
        () => _dio.get('/me/places'),
        (d) => _readable(() => (d as List).map((x) => PlacesEvent.fromJson(x as Map<String, dynamic>)).toList()),
      );

  /// The host's view of one event: each place and its state, plus the outlines of the tables they are at.
  Future<PlacesView> eventPlaces(String eventId) => _call(
        () => _dio.get('/me/events/${Uri.encodeComponent(eventId)}/places'),
        (d) => _readable(() => PlacesView.fromJson(d as Map<String, dynamic>)),
      );

  /// Sends places to guests by phone number (up to 24 at once); returns how many went (0 when the answer does not say). [alsoText] asks Event 360 to text a guest who has no push.
  Future<int> sendPlaces(String eventId, List<PlaceToSend> places, {bool alsoText = false}) => _call(
        () => _dio.post('/me/events/${Uri.encodeComponent(eventId)}/places/send', data: {
          'places': [
            for (final p in places) {'ticketId': p.ticketId, 'phone': p.phone, if (p.name != null) 'name': p.name},
          ],
          if (alsoText) 'alsoText': true,
        }),
        (d) => d is Map && d['places'] is num ? (d['places'] as num).toInt() : 0,
      );

  /// Takes a sent place back (until its guest is checked in).
  Future<void> takeBackPlace(String eventId, String ticketId) =>
      _call(() => _dio.post('/me/events/${Uri.encodeComponent(eventId)}/places/${Uri.encodeComponent(ticketId)}/take-back'), (_) {});

  /// Takes a sent place back and sends it to someone else.
  Future<void> sendPlaceTo(String eventId, String ticketId, String phone, {String? name, bool alsoText = false}) => _call(
        () => _dio.post('/me/events/${Uri.encodeComponent(eventId)}/places/${Uri.encodeComponent(ticketId)}/send-to', data: {
          'phone': phone,
          if (name != null) 'name': name,
          if (alsoText) 'alsoText': true,
        }),
        (_) {},
      );

  /// Gives a sent place away fully: the guest owns it from now on and the host cannot take it back.
  Future<void> releasePlace(String eventId, String ticketId) =>
      _call(() => _dio.post('/me/events/${Uri.encodeComponent(eventId)}/places/${Uri.encodeComponent(ticketId)}/release'), (_) {});

  /// Tells the server the holder of a place sent by a host has seen it. Callers ignore its errors.
  Future<void> ticketOpened(String ticketId) => _call(() => _dio.post('/me/tickets/${Uri.encodeComponent(ticketId)}/opened'), (_) {});

  Future<Order> order(String id) => _call(() => _dio.get('/orders/$id'), (d) => Order.fromJson(d as Map<String, dynamic>));

  Future<Order> payOrder(String id, String provider, {String? returnUrl}) => _call(
        () => _dio.post('/orders/$id/pay', data: {'provider': provider, if (returnUrl != null) 'returnUrl': returnUrl}),
        (d) => Order.fromJson(d as Map<String, dynamic>),
      );

  Future<Order> cancelOrder(String id) => _call(() => _dio.post('/orders/$id/cancel'), (d) => Order.fromJson(d as Map<String, dynamic>));

  Future<List<Order>> pendingOrders() => _call(
        () => _dio.get('/me/orders', queryParameters: {'pending': '1'}),
        (d) => (d as List).map((x) => Order.fromJson(x as Map<String, dynamic>)).toList(),
      );

  Future<List<MyTicket>> myTickets() => _call(
        () => _dio.get('/me/tickets'),
        (d) => (d as List).map((t) => MyTicket.fromApi(t as Map<String, dynamic>)).toList(),
      );

  /// Holder-only information cards of an event (needs a usable ticket; empty when the guide is off).
  Future<List<InfoCard>> eventInfo(String eventId) => _call(
        () => _dio.get('/me/events/${Uri.encodeComponent(eventId)}/info'),
        (d) => (d as List).map((c) => InfoCard.fromJson(c as Map<String, dynamic>)).toList(),
      );

  // ───── Event community (signed in; every response is private and never cached) ─────

  Future<MyProfile> myProfile() => _call(() => _dio.get('/me/profile'), (d) => MyProfile.fromJson(d as Map<String, dynamic>));

  /// Sends only the keys given; a missing key keeps the value, `null` clears it.
  Future<MyProfile> saveProfile(Map<String, dynamic> fields) =>
      _call(() => _dio.put('/me/profile', data: fields), (d) => MyProfile.fromJson(d as Map<String, dynamic>));

  Future<void> deleteProfile() => _call(() => _dio.delete('/me/profile'), (_) {});

  Future<MyProfile> uploadProfilePhoto(List<int> bytes, String filename) => _call(
        () => _dio.put('/me/profile/photo', data: FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: filename)})),
        (d) => MyProfile.fromJson(d as Map<String, dynamic>),
      );

  Future<MyProfile> deleteProfilePhoto() => _call(() => _dio.delete('/me/profile/photo'), (d) => MyProfile.fromJson(d as Map<String, dynamic>));

  /// The signed-in person's own events with the community on, one request. An older server (404) does not know the route.
  Future<List<EventListing>> myListings() => _call(
        () => _dio.get('/me/listings'),
        (d) => [for (final x in ((d as Map<String, dynamic>)['items'] as List? ?? const [])) EventListing.fromJson(x as Map<String, dynamic>)],
      );

  String _community(String eventId) => '/me/events/${Uri.encodeComponent(eventId)}';

  Future<CommunityState> community(String eventId) =>
      _call(() => _dio.get('${_community(eventId)}/community'), (d) => CommunityState.fromJson(d as Map<String, dynamic>));

  /// Join (true) or hide (false) on the attendee list. Returns the new state.
  Future<CommunityState> setListed(String eventId, bool listed) => _call(
        () => _dio.put('${_community(eventId)}/listing', data: {'listed': listed}),
        (d) => CommunityState.fromJson(d as Map<String, dynamic>),
      );

  Future<CommunityPage<CommunityPerson>> communityPeople(String eventId, {String? q, String? cursor}) => _call(
        () => _dio.get('${_community(eventId)}/attendees', queryParameters: {if (q != null && q.isNotEmpty) 'q': q, if (cursor != null && cursor.isNotEmpty) 'cursor': cursor}),
        (d) => CommunityPage.fromJson(d as Map<String, dynamic>, CommunityPerson.fromJson),
      );

  /// One person, with the contact details they chose to show.
  Future<CommunityPerson> communityPerson(String eventId, String userId) => _call(
        () => _dio.get('${_community(eventId)}/attendees/${Uri.encodeComponent(userId)}'),
        (d) => CommunityPerson.fromJson(d as Map<String, dynamic>),
      );

  /// [kind] is NEED or OFFER.
  Future<CommunityPage<CommunityPost>> communityPosts(String eventId, String kind, {String? cursor}) => _call(
        () => _dio.get('${_community(eventId)}/posts', queryParameters: {'kind': kind, if (cursor != null && cursor.isNotEmpty) 'cursor': cursor}),
        (d) => CommunityPage.fromJson(d as Map<String, dynamic>, CommunityPost.fromJson),
      );

  Future<CommunityPost> createPost(String eventId, String kind, String body) => _call(
        () => _dio.post('${_community(eventId)}/posts', data: {'kind': kind, 'body': body}),
        (d) => CommunityPost.fromJson(d as Map<String, dynamic>),
      );

  Future<void> deletePost(String eventId, String postId) => _call(() => _dio.delete('${_community(eventId)}/posts/${Uri.encodeComponent(postId)}'), (_) {});

  Future<void> reportPost(String eventId, String postId, {String? reason}) => _call(
        () => _dio.post('${_community(eventId)}/posts/${Uri.encodeComponent(postId)}/report', data: reason == null ? null : {'reason': reason}),
        (_) {},
      );

  /// A person's photo (or your own) from the `photoUrl` the API gave, e.g. `/v1/me/events/<id>/attendees/<id>/photo?v=1`.
  /// Fetched with the bearer token as bytes, only for showing: never write them to disk or a network image cache.
  /// Only `/v1/me/<letters, digits, / _ ->` paths with an optional `?v=` are accepted (no dots, `%` or other hosts), so the token cannot be sent anywhere else.
  Future<Uint8List> privatePhoto(String path) async {
    final rel = _photoPath.hasMatch(path) ? path.substring(3) : null;
    if (rel == null) throw ArgumentError.value(path, 'path', 'not a private API path');
    return await _call(
      () => _dio.get<List<int>>(rel, options: Options(responseType: ResponseType.bytes)),
      (d) => Uint8List.fromList((d as List).cast<int>()),
    );
  }

  Future<String> ticketPublicKey() => _call(
        () => _dio.get('/meta/ticket-public-key', options: Options(extra: {'auth': false})),
        (d) => (d as Map<String, dynamic>)['publicKey'] as String,
      );

  // ───── Crew (door check-in) ─────

  /// Portal-staff sign-in (invited crew, organizers).
  Future<void> passwordLogin(String email, String password) async {
    final d = await _call(
      () => _dio.post('/auth/password/login', data: {'email': email, 'password': password}, options: Options(extra: {'auth': false})),
      (d) => d as Map<String, dynamic>,
    );
    await tokens.save(d['accessToken'] as String, d['refreshToken'] as String);
  }

  /// Volunteer device: event code → a session scoped to one event (no refresh token).
  Future<CrewRedeem> crewRedeem(String code, String deviceName) async {
    final r = await _call(
      () => _dio.post('/crew/redeem', data: {'code': code, 'deviceName': deviceName}, options: Options(extra: {'auth': false})),
      (d) => CrewRedeem.fromJson(d as Map<String, dynamic>),
    );
    await tokens.save(r.accessToken, '');
    return r;
  }

  Future<List<CrewEvent>> crewEvents() =>
      _call(() => _dio.get('/crew/events'), (d) => (d as List).map((e) => CrewEvent.fromJson(e as Map<String, dynamic>)).toList());

  Future<CrewManifest> crewManifest(String eventId) =>
      _call(() => _dio.get('/crew/events/$eventId/manifest'), (d) => CrewManifest.fromJson(d as Map<String, dynamic>));

  Future<ScanOutcome> crewScan(String eventId, String qr, {String? gate, String? deviceId, DateTime? scannedAt}) => _call(
        () => _dio.post('/crew/events/$eventId/scan', data: {
          'qr': qr,
          if (gate != null && gate.isNotEmpty) 'gate': gate,
          if (deviceId != null) 'deviceId': deviceId,
          'scannedAt': (scannedAt ?? DateTime.now()).toUtc().toIso8601String(),
        }),
        (d) => ScanOutcome.fromJson(d as Map<String, dynamic>),
      );

  /// Uploads scans recorded offline. Each map: clientId, qr|ticketId, method, gate, deviceId, scannedAt.
  Future<List<ScanOutcome>> crewSync(String eventId, List<Map<String, dynamic>> scans) => _call(
        () => _dio.post('/crew/events/$eventId/sync', data: {'scans': scans}),
        (d) => ((d as Map<String, dynamic>)['results'] as List).map((r) => ScanOutcome.fromJson(r as Map<String, dynamic>)).toList(),
      );

  Future<List<CrewTicket>> crewSearch(String eventId, String q) => _call(
        () => _dio.get('/crew/events/$eventId/search', queryParameters: {'q': q}),
        (d) => (d as List).map((t) => CrewTicket.fromJson(t as Map<String, dynamic>)).toList(),
      );

  Future<ScanOutcome> crewManualCheckin(String eventId, String ticketId, {String? gate, String? deviceId}) => _call(
        () => _dio.post('/crew/events/$eventId/tickets/$ticketId/checkin', data: {
          if (gate != null && gate.isNotEmpty) 'gate': gate,
          if (deviceId != null) 'deviceId': deviceId,
          'scannedAt': DateTime.now().toUtc().toIso8601String(),
        }),
        (d) => ScanOutcome.fromJson(d as Map<String, dynamic>),
      );

  Future<CrewTicket> crewUndo(String eventId, String ticketId) => _call(
        () => _dio.post('/crew/events/$eventId/tickets/$ticketId/undo'),
        (d) => CrewTicket.fromJson((d as Map<String, dynamic>)['ticket'] as Map<String, dynamic>),
      );

  Future<CrewStats> crewStats(String eventId) =>
      _call(() => _dio.get('/crew/events/$eventId/stats'), (d) => CrewStats.fromJson(d as Map<String, dynamic>));

  // ───── Live & recordings ─────

  Future<EventStreams> eventStreams(String idOrSlug) => _call(
        () => _dio.get('/events/${Uri.encodeComponent(idOrSlug)}/streams', options: Options(extra: {'auth': false})),
        (d) => EventStreams.fromJson(d as Map<String, dynamic>),
      );

  /// kind: 'live' (channel id) or 'vod' (recording id). 403 = no ticket, 410 = not live now.
  Future<WatchGrant> watchToken(String kind, String id) =>
      _call(() => _dio.post('/watch/$kind/$id/token'), (d) => WatchGrant.fromJson(d as Map<String, dynamic>));

  /// 409 = another device took over playback.
  Future<void> watchHeartbeat(String sessionId) => _call(() => _dio.post('/watch/sessions/$sessionId/heartbeat'), (_) {});

  // ───── Organizer app ─────

  Future<List<OrgMembership>> myOrganizations() => _call(
        () => _dio.get('/auth/me'),
        (d) => ((d as Map<String, dynamic>)['organizations'] as List? ?? const []).map((x) => OrgMembership.fromJson(x as Map<String, dynamic>)).toList(),
      );

  Future<List<OrgEvent>> orgEvents(String orgId) =>
      _call(() => _dio.get('/organizations/$orgId/events'), (d) => (d as List).map((x) => OrgEvent.fromJson(x as Map<String, dynamic>)).toList());

  Future<EventDashboard> eventDashboard(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/dashboard'), (d) => EventDashboard.fromJson(d as Map<String, dynamic>));

  /// Live check-in numbers (same shape as the crew stats).
  Future<CrewStats> eventAttendance(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/attendance'), (d) => CrewStats.fromJson(d as Map<String, dynamic>));

  Future<List<RecentOrder>> recentOrders(String orgId, String eventId) => _call(
        () => _dio.get('/organizations/$orgId/events/$eventId/sales'),
        (d) => ((d as Map<String, dynamic>)['recent'] as List).map((x) => RecentOrder.fromJson(x as Map<String, dynamic>)).toList(),
      );

  Future<EventSales> eventSales(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/sales'), (d) => EventSales.fromJson(d as Map<String, dynamic>));

  Future<OrgOrderPage> eventOrders(String orgId, String eventId, {String? status, String? q, String? cursor, int limit = 30}) => _call(
        () => _dio.get('/organizations/$orgId/events/$eventId/orders', queryParameters: {if (status != null) 'status': status, if (q != null) 'q': q, if (cursor != null) 'cursor': cursor, 'limit': limit}),
        (d) => OrgOrderPage.fromJson(d as Map<String, dynamic>),
      );

  Future<OrgOrderDetail> eventOrder(String orgId, String eventId, String orderId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/orders/$orderId'), (d) => OrgOrderDetail.fromJson(d as Map<String, dynamic>));

  Future<PayoutSummary> payoutSummary(String orgId) =>
      _call(() => _dio.get('/organizations/$orgId/payouts/summary'), (d) => PayoutSummary.fromJson(d as Map<String, dynamic>));

  Future<List<CrewCode>> crewCodes(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/crew-codes'), (d) => (d as List).map((x) => CrewCode.fromJson(x as Map<String, dynamic>)).toList());

  Future<CrewCode> createCrewCode(String orgId, String eventId, String label, {String? gate}) => _call(
        () => _dio.post('/organizations/$orgId/events/$eventId/crew-codes', data: {'label': label, if (gate != null && gate.isNotEmpty) 'gate': gate}),
        (d) => CrewCode.fromJson(d as Map<String, dynamic>),
      );

  Future<void> revokeCrewCode(String orgId, String eventId, String codeId) =>
      _call(() => _dio.delete('/organizations/$orgId/events/$eventId/crew-codes/$codeId'), (_) {});

  Future<Announcements> announcements(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/announcements'), (d) => Announcements.fromJson(d as Map<String, dynamic>));

  Future<void> sendAnnouncement(String orgId, String eventId, {required String title, required String body, String? titleMy, String? bodyMy}) => _call(
        () => _dio.post('/organizations/$orgId/events/$eventId/announcements', data: {
          'title': title,
          'body': body,
          if (titleMy != null && titleMy.isNotEmpty) 'titleMy': titleMy,
          if (bodyMy != null && bodyMy.isNotEmpty) 'bodyMy': bodyMy,
        }),
        (_) {},
      );

  Future<List<PromoCodeInfo>> promoCodes(String orgId, String eventId) => _call(
        () => _dio.get('/organizations/$orgId/events/$eventId/promo-codes'),
        (d) => (d as List).map((x) => PromoCodeInfo.fromJson(x as Map<String, dynamic>)).toList(),
      );

  Future<void> createPromoCode(String orgId, String eventId, {required String code, required String kind, required int value, int? maxUses}) => _call(
        () => _dio.post('/organizations/$orgId/events/$eventId/promo-codes', data: {'code': code, 'kind': kind, 'value': value, if (maxUses != null) 'maxUses': maxUses}),
        (_) {},
      );

  Future<void> setPromoActive(String orgId, String eventId, String promoId, bool active) =>
      _call(() => _dio.patch('/organizations/$orgId/events/$eventId/promo-codes/$promoId', data: {'isActive': active}), (_) {});

  // ───── Event night: attendees, seating, guest tickets, waitlist ─────

  Future<List<Attendee>> attendees(String orgId, String eventId) => _call(
        () => _dio.get('/organizations/$orgId/events/$eventId/attendees'),
        (d) => (d as List).map((x) => Attendee.fromJson(x as Map<String, dynamic>)).toList(),
      );

  /// The organizer's view of one event: the conference guide and community settings and the event's groups.
  Future<OrgEventDetail> orgEventDetail(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId'), (d) => OrgEventDetail.fromJson(d as Map<String, dynamic>));

  /// Only the tickets labelled with [groupId] (conference guide on; 400 for a group not on this event, 409 with the guide off).
  Future<List<Attendee>> attendeesInGroup(String orgId, String eventId, String groupId) => _call(
        () => _dio.get('/organizations/$orgId/events/$eventId/attendees', queryParameters: {'group': groupId}),
        (d) => (d as List).map((x) => Attendee.fromJson(x as Map<String, dynamic>)).toList(),
      );

  /// Sets a ticket's groups by hand (owners and managers; 409 on a completed or cancelled event).
  Future<TicketGroups> setTicketGroups(String orgId, String eventId, String ticketId, List<String> groupIds) => _call(
        () => _dio.put('/organizations/$orgId/events/$eventId/tickets/$ticketId/groups', data: {'groupIds': groupIds}),
        (d) => TicketGroups.fromJson(d as Map<String, dynamic>),
      );

  /// Back to the groups of the ticket type.
  Future<TicketGroups> resetTicketGroups(String orgId, String eventId, String ticketId) => _call(
        () => _dio.delete('/organizations/$orgId/events/$eventId/tickets/$ticketId/groups'),
        (d) => TicketGroups.fromJson(d as Map<String, dynamic>),
      );

  // ───── Organizer: event community moderation (owners and managers; one page at a time, nothing is exported) ─────

  String _staffCommunity(String orgId, String eventId) => '/organizations/$orgId/events/$eventId/community';

  /// One page of the attendee view (listed and removed people), server-side search by name or company.
  Future<CommunityPage<StaffPerson>> staffPeople(String orgId, String eventId, {String? q, String? cursor}) => _call(
        () => _dio.get('${_staffCommunity(orgId, eventId)}/attendees', queryParameters: {if (q != null && q.isNotEmpty) 'q': q, if (cursor != null && cursor.isNotEmpty) 'cursor': cursor}),
        (d) => CommunityPage.fromJson(d as Map<String, dynamic>, StaffPerson.fromJson),
      );

  /// One person, with the contact details they chose to show. Costs one of the staff member's daily views and is audited by the server.
  Future<StaffPerson> staffPerson(String orgId, String eventId, String userId) => _call(
        () => _dio.get('${_staffCommunity(orgId, eventId)}/attendees/${Uri.encodeComponent(userId)}'),
        (d) => StaffPerson.fromJson(d as Map<String, dynamic>),
      );

  Future<StaffListing> staffRemovePerson(String orgId, String eventId, String userId) => _call(
        () => _dio.post('${_staffCommunity(orgId, eventId)}/attendees/${Uri.encodeComponent(userId)}/remove'),
        (d) => StaffListing.fromJson(d as Map<String, dynamic>),
      );

  Future<StaffListing> staffRestorePerson(String orgId, String eventId, String userId) => _call(
        () => _dio.post('${_staffCommunity(orgId, eventId)}/attendees/${Uri.encodeComponent(userId)}/restore'),
        (d) => StaffListing.fromJson(d as Map<String, dynamic>),
      );

  /// One page of the posts: reported ones first, removed and author-deleted ones included.
  Future<CommunityPage<StaffPost>> staffPosts(String orgId, String eventId, {String? cursor}) => _call(
        () => _dio.get('${_staffCommunity(orgId, eventId)}/posts', queryParameters: {if (cursor != null && cursor.isNotEmpty) 'cursor': cursor}),
        (d) => CommunityPage.fromJson(d as Map<String, dynamic>, StaffPost.fromJson),
      );

  Future<StaffPost> staffRemovePost(String orgId, String eventId, String postId) => _call(
        () => _dio.post('${_staffCommunity(orgId, eventId)}/posts/${Uri.encodeComponent(postId)}/remove'),
        (d) => StaffPost.fromJson(d as Map<String, dynamic>),
      );

  /// A listed person's photo from the `photoUrl` the staff routes gave. Fetched with the bearer token as bytes, only for showing: never
  /// write them to disk or a network image cache. Only `/v1/organizations/<id>/events/<id>/community/attendees/<id>/photo` with an
  /// optional `?v=` is accepted, so the token cannot be sent anywhere else.
  Future<Uint8List> staffPhoto(String path) async {
    final rel = _staffPhotoPath.hasMatch(path) ? path.substring(3) : null;
    if (rel == null) throw ArgumentError.value(path, 'path', 'not a staff photo path');
    return await _call(
      () => _dio.get<List<int>>(rel, options: Options(responseType: ResponseType.bytes)),
      (d) => Uint8List.fromList((d as List).cast<int>()),
    );
  }

  Future<OrgSeating> orgSeating(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/seating'), (d) => OrgSeating.fromJson(d as Map<String, dynamic>));

  Future<List<GuestTicket>> guestTickets(String orgId, String eventId) => _call(
        () => _dio.get('/organizations/$orgId/events/$eventId/seating/guests'),
        (d) => (d as List).map((x) => GuestTicket.fromJson(x as Map<String, dynamic>)).toList(),
      );

  /// Like [_call], but a 409 carrying `takenSeats` becomes [SeatsChanged].
  Future<T> _seatsCall<T>(Future<Response<dynamic>> Function() send, T Function(dynamic data) parse) async {
    try {
      return await _call(send, parse);
    } on ApiException catch (e) {
      if (e.status == 409 && e.takenSeats.isNotEmpty) throw SeatsChanged(e.message, e.takenSeats, reasonCode: e.reasonCode);
      rethrow;
    }
  }

  Future<int> holdSeats(String orgId, String eventId, List<String> seats, String label) => _seatsCall(
        () => _dio.post('/organizations/$orgId/events/$eventId/seating/hold', data: {'seats': seats, 'label': label}),
        (d) => ((d as Map<String, dynamic>)['held'] as num).toInt(),
      );

  Future<int> releaseSeats(String orgId, String eventId, List<String> seats) => _seatsCall(
        () => _dio.post('/organizations/$orgId/events/$eventId/seating/release', data: {'seats': seats}),
        (d) => ((d as Map<String, dynamic>)['released'] as num).toInt(),
      );

  /// Issues complimentary tickets for [seats]; returns how many were issued.
  Future<int> issueGuestTickets(String orgId, String eventId, List<String> seats, {required String guestName, required String phone, String? label}) => _seatsCall(
        () => _dio.post('/organizations/$orgId/events/$eventId/seating/comps', data: {
          'seats': seats,
          'guestName': guestName,
          'phone': phone,
          if (label != null && label.isNotEmpty) 'label': label,
        }),
        (d) => ((d as Map<String, dynamic>)['tickets'] as List).length,
      );

  /// Revokes a guest ticket. At a table that is sold whole, every guest ticket of the table goes together: [wholeTable] says so
  /// (without it the server refuses with `WHOLE_TABLE`). The body is unchanged for any other ticket.
  Future<void> revokeGuestTicket(String orgId, String eventId, String ticketId, {bool wholeTable = false}) =>
      _call(() => _dio.post('/organizations/$orgId/events/$eventId/seating/comps/$ticketId/revoke', data: wholeTable ? {'wholeTable': true} : null), (_) {});

  // ───── Direct sales (seats or tables sold outside the app) ─────

  String _direct(String orgId, String eventId) => '/organizations/$orgId/events/$eventId/seating/direct-sales';

  Map<String, dynamic> _directBody(List<String> seats, String phone, String buyerName, int amountMmk, String method, String? note) => {
        'seats': seats,
        'phone': phone,
        'buyerName': buyerName,
        'amountMmk': amountMmk,
        'method': method,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      };

  /// The check step: the listed price, the rate and the fee this sale would carry (`?dryRun=1`). Nothing is saved.
  Future<DirectSalePreview> previewDirectSale(String orgId, String eventId,
          {required List<String> seats, required String phone, required String buyerName, required int amountMmk, required String method, String? note}) =>
      _call(() => _dio.post(_direct(orgId, eventId), queryParameters: {'dryRun': '1'}, data: _directBody(seats, phone, buyerName, amountMmk, method, note)),
          (d) => DirectSalePreview.fromJson(d as Map<String, dynamic>));

  /// Saves the sale. [expectedFeeMmk] is the fee the check step showed; if the fee is different now the server refuses and nothing is
  /// saved: [FeeChanged].
  Future<DirectSale> recordDirectSale(String orgId, String eventId,
      {required List<String> seats, required String phone, required String buyerName, required int amountMmk, required String method, String? note, required int expectedFeeMmk}) async {
    try {
      return await _seatsCall(() => _dio.post(_direct(orgId, eventId), data: {..._directBody(seats, phone, buyerName, amountMmk, method, note), 'expectedFeeMmk': expectedFeeMmk}),
          (d) => DirectSale.fromJson(d as Map<String, dynamic>));
    } on ApiException catch (e) {
      if (e.status == 409 && e.reasonCode == 'FEE_CHANGED') {
        final d = e.details;
        throw FeeChanged(e.message, d != null && d['feeMmk'] is num ? DirectSalePreview.fromJson(d) : null);
      }
      rethrow;
    }
  }

  Future<List<DirectSale>> directSales(String orgId, String eventId) =>
      _call(() => _dio.get(_direct(orgId, eventId)), (d) => [for (final x in (d as List).whereType<Map<String, dynamic>>()) DirectSale.fromJson(x)]);

  /// Cancels a sale: [outcome] is `ON_SALE` (seats go back on sale) or `ON_HOLD` (they stay held for the organizer).
  Future<DirectSale> cancelDirectSale(String orgId, String eventId, String orderId, String outcome) =>
      _call(() => _dio.post('${_direct(orgId, eventId)}/${Uri.encodeComponent(orderId)}/cancel', data: {'outcome': outcome}), (d) => DirectSale.fromJson(d as Map<String, dynamic>));

  Future<WaitlistCounts> waitlistCounts(String orgId, String eventId) =>
      _call(() => _dio.get('/organizations/$orgId/events/$eventId/waitlist'), (d) => WaitlistCounts.fromJson(d as Map<String, dynamic>));

  Future<Inbox> organizerNotifications() =>
      _call(() => _dio.get('/me/notifications', queryParameters: {'audience': 'organizer'}), (d) => Inbox.fromJson(d as Map<String, dynamic>));

  Future<void> markOrganizerNotificationsRead([List<String> ids = const []]) =>
      _call(() => _dio.post('/me/notifications/read', data: ids.isEmpty ? {'audience': 'organizer'} : {'ids': ids}), (_) {});
}

/// Result of a token refresh: done, cleared (the session is over on this device), or not sent ([failure] says what went wrong).
class _Refresh {
  _Refresh.ok()
      : ok = true,
        failure = null;
  _Refresh.rejected()
      : ok = false,
        failure = null;
  _Refresh.notSent(DioException this.failure) : ok = false;
  final bool ok;
  final DioException? failure;

  /// Set by the first request that reports this outcome.
  bool announced = false;
}
