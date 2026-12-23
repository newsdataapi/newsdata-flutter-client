import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:newsdataapi/newsdataapi.dart';
import 'package:test/test.dart';

http.Response jsonResponse(int status, String body) =>
    http.Response(body, status, headers: const {});

/// A client whose every request is recorded in [requests].
NewsDataApiClient recordingClient(
  List<Uri> requests, {
  String body = '{"status":"success","results":{"total":3}}',
}) =>
    NewsDataApiClient(
      apiKey: 'key',
      paginationDelay: Duration.zero,
      httpClient: MockClient((req) async {
        requests.add(req.url);
        return jsonResponse(200, body);
      }),
    );

void main() {
  group('websocketRegisterNews', () {
    test('accepts a rawQuery and sends it to the news endpoint', () async {
      final requests = <Uri>[];
      final client = recordingClient(requests,
          body: '{"status":"success","results":{"registration_id":"r1"}}');

      await client.websocketRegisterNews(rawQuery: 'q=bitcoin&language=en');

      expect(requests.single.path, '/api/2/websocket/register/news');
      expect(requests.single.queryParameters, {
        'q': 'bitcoin',
        'language': 'en',
        'apikey': 'key',
      });
    });

    test('rejects a news_type from the caller', () async {
      final requests = <Uri>[];
      await expectLater(
        recordingClient(requests)
            .websocketRegisterNews(rawQuery: 'q=x&news_type=crypto'),
        throwsA(isA<NewsdataValidationException>()
            .having((e) => e.param, 'param', 'news_type')),
      );
      expect(requests, isEmpty);
    });

    for (final (raw, param) in [
      ('q=earnings&market_id=aapl-us-vy', 'market_id'),
      ('news_type=market&q=earnings', 'news_type'),
    ]) {
      test('rejects $param in a rawQuery before any request', () async {
        final requests = <Uri>[];
        await expectLater(
          recordingClient(requests).websocketRegisterNews(rawQuery: raw),
          throwsA(isA<NewsdataValidationException>()
              .having((e) => e.param, 'param', param)),
        );
        expect(requests, isEmpty);
      });
    }
  });

  group('websocketRegisterMarket', () {
    test('accepts a rawQuery and sends it to the market endpoint', () async {
      final requests = <Uri>[];
      final client = recordingClient(requests,
          body: '{"status":"success","results":{"registration_id":"r2"}}');

      await client.websocketRegisterMarket(
          rawQuery: 'q=earnings&market_id=aapl-us-vy');

      expect(requests.single.path, '/api/2/websocket/register/market');
      expect(requests.single.queryParameters, {
        'q': 'earnings',
        'market_id': 'aapl-us-vy',
        'apikey': 'key',
      });
    });

    for (final (raw, param) in [
      ('q=earnings&category=business', 'category'),
      ('q=earnings&exclude_category=sports', 'exclude_category'),
      ('q=earnings&region=london', 'region'),
      ('news_type=news&q=earnings', 'news_type'),
    ]) {
      test('rejects $param in a rawQuery before any request', () async {
        final requests = <Uri>[];
        await expectLater(
          recordingClient(requests).websocketRegisterMarket(rawQuery: raw),
          throwsA(isA<NewsdataValidationException>()
              .having((e) => e.param, 'param', param)),
        );
        expect(requests, isEmpty);
      });
    }
  });

  group('websocketRegister (deprecated)', () {
    test('rejects a news_type in a rawQuery before any request', () async {
      final requests = <Uri>[];
      final client = recordingClient(requests);
      await expectLater(
        // ignore: deprecated_member_use_from_same_package
        client.websocketRegister(rawQuery: 'q=x&news_type=news'),
        throwsA(isA<NewsdataValidationException>()
            .having((e) => e.param, 'param', 'news_type')),
      );
      expect(requests, isEmpty);
    });
  });

  group('version 1 count methods', () {
    const raw = 'from_date=2026-11-01&to_date=2026-11-02&q=election';

    test('take the dates from a rawQuery', () async {
      final requests = <Uri>[];
      final client = recordingClient(requests);

      await client.count(rawQuery: raw);
      await client.cryptoCount(rawQuery: raw);
      await client.marketCount(rawQuery: raw);

      expect(requests, hasLength(3));
      for (final uri in requests) {
        expect(uri.queryParameters['from_date'], '2026-11-01');
        expect(uri.queryParameters['to_date'], '2026-11-02');
        expect(uri.queryParameters['q'], 'election');
      }
    });

    test('reject a rawQuery without both dates before any request', () async {
      final requests = <Uri>[];
      await expectLater(
        recordingClient(requests)
            .count(rawQuery: 'q=election&from_date=2026-11-01'),
        throwsA(isA<NewsdataValidationException>()
            .having((e) => e.param, 'param', 'to_date')),
      );
      expect(requests, isEmpty);
    });

    test('still require both dates without a rawQuery', () async {
      final requests = <Uri>[];
      await expectLater(
        recordingClient(requests).count(q: 'x', fromDate: '2026-11-01'),
        throwsA(isA<NewsdataValidationException>()
            .having((e) => e.param, 'param', 'to_date')),
      );
      expect(requests, isEmpty);
    });

    test('still reject dates passed next to a rawQuery', () async {
      await expectLater(
        recordingClient([]).count(fromDate: '2026-11-01', rawQuery: raw),
        throwsA(isA<NewsdataValidationException>()
            .having((e) => e.param, 'param', 'rawQuery')),
      );
    });
  });

  group('paging with a rawQuery', () {
    NewsDataApiClient twoPages(List<Uri> requests) => NewsDataApiClient(
          apiKey: 'key',
          paginationDelay: Duration.zero,
          httpClient: MockClient((req) async {
            requests.add(req.url);
            return jsonResponse(
              200,
              req.url.queryParameters['page'] == null
                  ? '{"status":"success","total_results":2,'
                      '"results":[{"id":"a1"}],"next_page":"p2"}'
                  : '{"status":"success","total_results":2,'
                      '"results":[{"id":"a2"}]}',
            );
          }),
        );

    void expectSecondPage(List<Uri> requests) {
      expect(requests, hasLength(2));
      expect(requests[1].queryParameters, {
        'q': 'bitcoin',
        'language': 'en',
        'page': 'p2',
        'apikey': 'key',
      });
    }

    test('scrollAll follows the cursor', () async {
      final requests = <Uri>[];

      final merged = await twoPages(requests).scrollAll(
          endpoint: Endpoint.newsV2, rawQuery: 'q=bitcoin&language=en');

      expectSecondPage(requests);
      expect(merged.rawResults, hasLength(2));
    });

    test('paginate follows the cursor', () async {
      final requests = <Uri>[];

      final pages = await twoPages(requests)
          .paginate(
              endpoint: Endpoint.newsV2, rawQuery: 'q=bitcoin&language=en')
          .toList();

      expectSecondPage(requests);
      expect(pages, hasLength(2));
    });

    test('a rawQuery next to other parameters is still rejected', () async {
      final requests = <Uri>[];
      await expectLater(
        twoPages(requests).scrollAll(
            endpoint: Endpoint.newsV2,
            params: const {'q': 'x'},
            rawQuery: 'language=en'),
        throwsA(isA<NewsdataValidationException>()),
      );
      expect(requests, isEmpty);
    });
  });
}
