import 'package:dio/dio.dart';
import 'package:event360_core/event360_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// An API that records each request and answers with [answer]'s status and body.
({Event360Api api, List<RequestOptions> seen}) stubApi((int, Object?) Function(RequestOptions) answer) {
  final seen = <RequestOptions>[];
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example/v1', validateStatus: (s) => s != null && s >= 200 && s < 300))
    ..interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      seen.add(o);
      final (status, body) = answer(o);
      final r = Response(requestOptions: o, statusCode: status, data: body);
      status >= 200 && status < 300 ? h.resolve(r) : h.reject(DioException(requestOptions: o, response: r, type: DioExceptionType.badResponse));
    }));
  return (api: Event360Api(const AppConfig(app: Event360App.organizer, apiBaseUrl: 'https://api.example'), MemoryTokenStore(), dio: dio), seen: seen);
}

Map<String, dynamic> saleJson({String status = 'CONFIRMED', Map<String, dynamic>? extra}) => {
      'orderId': 'ord1',
      'status': status,
      'buyer': {'name': 'Ko Aung Trading', 'phone': '0979•••123'},
      'seats': [
        {'seatKey': 'B:T1:1', 'label': 'Ballroom · Table T1 · Seat 1', 'labelMy': null},
        {'seatKey': 'B:T1:2', 'label': 'Ballroom · Table T1 · Seat 2', 'labelMy': 'ဘောလ်ရူမ်'},
      ],
      'places': 2,
      'tables': 1,
      'amountMmk': 450000,
      'amountTyped': true,
      'method': 'BANK_TRANSFER',
      'note': 'INV-7',
      'listedPriceMmk': 500000,
      'feeBp': 300,
      'feeMmk': 15000,
      'recordedBy': {'id': 'u1', 'name': 'Daw Mya'},
      'createdAt': '2026-12-02T04:00:00.000Z',
      'cancelledAt': null,
      'cancelOutcome': null,
      ...?extra,
    };

void main() {
  test('DirectSalePreview and DirectSale parse the API shapes; unknown keys and missing optionals are fine', () {
    final p = DirectSalePreview.fromJson({'dryRun': true, 'reReviewRequired': false, 'places': 10, 'tables': 1, 'listedPriceMmk': 500000, 'feeBp': 300, 'feeMmk': 15000, 'future': 1});
    expect((p.places, p.tables, p.listedPriceMmk, p.feeBp, p.feeMmk), (10, 1, 500000, 300, 15000));
    final s = DirectSale.fromJson(saleJson());
    expect(s.orderId, 'ord1');
    expect(s.buyerName, 'Ko Aung Trading');
    expect(s.buyerPhone, '0979•••123');
    expect(s.seats.map((x) => x.seatKey), ['B:T1:1', 'B:T1:2']);
    expect(s.seats[1].labelMy, 'ဘောလ်ရူမ်');
    expect(s.recordedBy, 'Daw Mya');
    expect(s.createdAt, DateTime.utc(2026, 12, 2, 4));
    expect(s.cancelledAt, isNull);
    expect(s.isCancelled, isFalse);
    final bare = DirectSale.fromJson({'orderId': 'x', 'status': 'CANCELLED', 'createdAt': '2026-12-02T04:00:00.000Z', 'cancelledAt': '2026-12-03T04:00:00.000Z', 'cancelOutcome': 'ON_HOLD'});
    expect(bare.isCancelled, isTrue);
    expect((bare.buyerName, bare.buyerPhone, bare.places, bare.amountMmk, bare.note, bare.recordedBy, bare.cancelOutcome), ('', '', 0, 0, null, null, 'ON_HOLD'));
  });

  test('SeatCounts reads tables of a TABLE type; absent means null', () {
    final c = SeatCounts.fromJson({'available': 20, 'held': 0, 'guest': 10, 'sold': 10, 'comp': 0, 'tables': {'available': 2, 'held': 0, 'guest': 1, 'sold': 1, 'comp': 0, 'total': 4}});
    expect(c.tables, isNotNull);
    expect((c.tables!.available, c.tables!.sold, c.tables!.total), (2, 1, 4));
    expect(SeatCounts.fromJson({'available': 1, 'held': 0, 'guest': 0, 'sold': 0, 'comp': 0}).tables, isNull);
  });

  test('sales and dashboard carry directSales and table units only when the API sends them', () {
    final base = {'ticketTypes': <Object>[], 'paidOrders': 0, 'grossMmk': 0, 'commissionMmk': 0, 'netMmk': 0, 'refundedOrders': 0, 'refundedMmk': 0};
    expect(EventSales.fromJson(base).directSales, isNull);
    final d = EventSales.fromJson({...base, 'directSales': {'count': 2, 'places': 14, 'amountMmk': 900000}}).directSales!;
    expect((d.count, d.places, d.amountMmk), (2, 14, 900000));
    final sales = EventSales.fromJson({
      ...base,
      'ticketTypes': [
        {'id': 't', 'name': 'Table', 'unit': 'TABLE', 'priceMmk': 500000, 'basePriceMmk': 500000, 'quota': 12, 'sold': 3, 'revenueMmk': 0},
        {'id': 's', 'name': 'Seat', 'priceMmk': 1, 'basePriceMmk': 1, 'quota': 1, 'sold': 0, 'revenueMmk': 0},
      ],
    });
    expect(sales.types.map((t) => t.isTable), [true, false]);
    final dash = {
      'totals': {'views': 0, 'orders': 0, 'ticketsSold': 0, 'capacity': 0, 'revenueMmk': 0, 'discountMmk': 0, 'checkedIn': 0},
      'ticketTypes': [
        {'name': 'Table', 'unit': 'TABLE', 'sold': 3, 'quota': 12, 'priceMmk': 500000},
        {'name': 'Seat', 'sold': 1, 'quota': 5, 'priceMmk': 100},
      ],
      'checkinsByGate': <Object>[],
      'daily': <Object>[],
    };
    final e = EventDashboard.fromJson(dash);
    expect(e.directSales, isNull);
    expect(e.ticketTypes.map((t) => t.isTable), [true, false]);
    expect(EventDashboard.fromJson({...dash, 'directSales': {'count': 1, 'places': 2, 'amountMmk': 5}}).directSales!.places, 2);
  });

  test('PayoutSummary reads fees, payments received and direct sales; old answers still parse', () {
    final old = PayoutSummary.fromJson({'earnedMmk': 10, 'paidOutMmk': 0, 'owedMmk': 10, 'reconciled': true, 'events': <Object>[], 'payouts': <Object>[]});
    expect((old.directSaleFeesMmk, old.receivedMmk), (0, 0));
    expect(old.directSales, isNull);
    final s = PayoutSummary.fromJson({
      'earnedMmk': 10, 'paidOutMmk': 0, 'owedMmk': -5, 'reconciled': true, 'events': <Object>[], 'payouts': <Object>[],
      'directSaleFeesMmk': 15, 'receivedMmk': 0,
      'directSales': {'count': 1, 'amountMmk': 450000, 'listedPriceMmk': 500000, 'feesMmk': 15},
    });
    expect((s.directSaleFeesMmk, s.receivedMmk), (15, 0));
    expect((s.directSales!.count, s.directSales!.feesMmk), (1, 15));
  });

  test('GuestTicket reads tableKey for a table place', () {
    final g = GuestTicket.fromJson({'id': 'g', 'tableKey': 'B:T1', 'guestName': 'x', 'phone': '', 'seatKey': 'B:T1:1', 'status': 'VALID', 'checkedIn': false});
    expect(g.tableKey, 'B:T1');
    expect(GuestTicket.fromJson({'id': 'g', 'status': 'VALID'}).tableKey, isNull);
  });

  test('previewDirectSale posts with dryRun=1 and the typed fields; no expectedFeeMmk', () async {
    final s = stubApi((_) => (200, {'dryRun': true, 'places': 2, 'tables': 0, 'listedPriceMmk': 100, 'feeBp': 100, 'feeMmk': 1}));
    final p = await s.api.previewDirectSale('o1', 'e1', seats: ['A:1:1', 'A:1:2'], phone: '0979', buyerName: 'U Hla', amountMmk: 50, method: 'CASH', note: '');
    expect(p.feeMmk, 1);
    final r = s.seen.single;
    expect(r.method, 'POST');
    expect(r.path, '/organizations/o1/events/e1/seating/direct-sales');
    expect(r.queryParameters, {'dryRun': '1'});
    expect(r.data, {'seats': ['A:1:1', 'A:1:2'], 'phone': '0979', 'buyerName': 'U Hla', 'amountMmk': 50, 'method': 'CASH'});
  });

  test('recordDirectSale sends expectedFeeMmk and returns the sale', () async {
    final s = stubApi((_) => (201, saleJson()));
    final sale = await s.api.recordDirectSale('o1', 'e1', seats: ['B:T1:1'], phone: '0979', buyerName: 'K', amountMmk: 450000, method: 'BANK_TRANSFER', note: 'INV-7', expectedFeeMmk: 15000);
    expect(sale.feeMmk, 15000);
    final r = s.seen.single;
    expect(r.queryParameters, isEmpty);
    expect(r.data, containsPair('expectedFeeMmk', 15000));
    expect(r.data, containsPair('note', 'INV-7'));
  });

  test('a 409 FEE_CHANGED becomes FeeChanged with the new fee; without the numbers it still says so', () async {
    final s = stubApi((_) => (409, {'message': 'The fee changed', 'reasonCode': 'FEE_CHANGED', 'places': 2, 'tables': 0, 'listedPriceMmk': 200, 'feeBp': 500, 'feeMmk': 10}));
    await expectLater(
      s.api.recordDirectSale('o', 'e', seats: ['A:1:1'], phone: 'p', buyerName: 'n', amountMmk: 0, method: 'OTHER', expectedFeeMmk: 1),
      throwsA(isA<FeeChanged>().having((e) => e.preview?.feeMmk, 'fee', 10).having((e) => e.preview?.feeBp, 'bp', 500)),
    );
    final bare = stubApi((_) => (409, {'message': 'x', 'reasonCode': 'FEE_CHANGED'}));
    await expectLater(
      bare.api.recordDirectSale('o', 'e', seats: ['A:1:1'], phone: 'p', buyerName: 'n', amountMmk: 0, method: 'OTHER', expectedFeeMmk: 1),
      throwsA(isA<FeeChanged>().having((e) => e.preview, 'preview', isNull)),
    );
    // Other refusals stay ApiExceptions with their code
    final whole = stubApi((_) => (409, {'message': 'x', 'reasonCode': 'WHOLE_TABLE', 'tables': ['B:T1']}));
    await expectLater(
      whole.api.recordDirectSale('o', 'e', seats: ['A:1:1'], phone: 'p', buyerName: 'n', amountMmk: 0, method: 'OTHER', expectedFeeMmk: 1),
      throwsA(isA<ApiException>().having((e) => e.reasonCode, 'code', 'WHOLE_TABLE').having((e) => e.tables, 'tables', ['B:T1'])),
    );
  });

  test('directSales lists, cancelDirectSale posts the outcome and parses the sale', () async {
    final list = stubApi((_) => (200, [saleJson(), saleJson(status: 'CANCELLED', extra: {'cancelledAt': '2026-12-03T00:00:00.000Z', 'cancelOutcome': 'ON_SALE'})]));
    final rows = await list.api.directSales('o1', 'e1');
    expect(rows.map((r) => r.status), ['CONFIRMED', 'CANCELLED']);
    expect(list.seen.single.method, 'GET');
    expect(list.seen.single.path, '/organizations/o1/events/e1/seating/direct-sales');
    final c = stubApi((_) => (200, saleJson(status: 'CANCELLED', extra: {'cancelOutcome': 'ON_HOLD', 'cancelledAt': '2026-12-03T00:00:00.000Z'})));
    final out = await c.api.cancelDirectSale('o1', 'e1', 'ord1', 'ON_HOLD');
    expect(out.cancelOutcome, 'ON_HOLD');
    expect(c.seen.single.path, '/organizations/o1/events/e1/seating/direct-sales/ord1/cancel');
    expect(c.seen.single.data, {'outcome': 'ON_HOLD'});
  });

  test('revokeGuestTicket sends wholeTable only when asked, so today\'s body is unchanged', () async {
    final a = stubApi((_) => (200, {}));
    await a.api.revokeGuestTicket('o', 'e', 'g1');
    expect(a.seen.single.data, isNull);
    final b = stubApi((_) => (200, {}));
    await b.api.revokeGuestTicket('o', 'e', 'g1', wholeTable: true);
    expect(b.seen.single.data, {'wholeTable': true});
  });
}
