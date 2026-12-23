import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:newsdataapi/newsdataapi.dart';
import 'package:newsdataapi/src/constants.dart' show endpointPaths, filters;
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

http.Response jsonResponse(int status, String body) =>
    http.Response(body, status, headers: const {});

String articleFrame(String id, String title) =>
    '{"status":"success","total_results":1,'
    '"results":[{"id":"$id","title":"$title"}]}';

/// A scriptable stand-in for a live [WebSocketChannel]. [script] runs with the
/// fake once the stream is subscribed, and drives what the client sees.
class FakeChannel implements WebSocketChannel {
  FakeChannel(this.script, this.connectionNumber);

  final void Function(FakeChannel channel) script;
  final int connectionNumber;

  final _controller = StreamController<Object?>();
  final _readyCompleter = Completer<void>();

  @override
  int? closeCode;
  @override
  String? closeReason;

  /// Whether the client closed this connection itself.
  bool closedByClient = false;

  /// Drive the script as soon as the fake exists — the client awaits `ready`
  /// before it subscribes, so waiting for `.stream` would deadlock. Events
  /// sent before the subscription are buffered by the controller.
  void start() => scheduleMicrotask(() => script(this));

  @override
  Stream<Object?> get stream => _controller.stream;

  @override
  Future<void> get ready => _readyCompleter.future;

  /// Complete the handshake successfully.
  void open() {
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
  }

  /// Fail the handshake with [error].
  void rejectHandshake(Object error) {
    if (!_readyCompleter.isCompleted) _readyCompleter.completeError(error);
    _controller.close();
  }

  /// Deliver one frame; ignored once the connection is closed.
  void send(String payload) {
    if (!_controller.isClosed) _controller.add(payload);
  }

  /// Drop the connection with a close code.
  void drop(int code, [String reason = '']) {
    closeCode = code;
    closeReason = reason;
    _controller.close();
  }

  @override
  WebSocketSink get sink => _FakeSink(this);

  @override
  String? get protocol => null;

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this.channel);
  final FakeChannel channel;

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    channel.closedByClient = true;
    if (!channel._controller.isClosed) await channel._controller.close();
  }

  @override
  void add(Object? data) {}
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<Object?> stream) async {}
  @override
  Future<void> get done => channel._controller.done;
}

/// Builds a connect function that hands out scripted fakes, recording each.
({
  WebSocketChannel Function(Uri) connect,
  List<FakeChannel> channels,
  List<Uri> uris,
}) fakeConnector(void Function(FakeChannel channel) script) {
  final channels = <FakeChannel>[];
  final uris = <Uri>[];
  WebSocketChannel connect(Uri uri) {
    uris.add(uri);
    final channel = FakeChannel(script, channels.length + 1);
    channels.add(channel);
    channel.start();
    return channel;
  }

  return (connect: connect, channels: channels, uris: uris);
}

NewsDataApiClient clientWith([http.Client? httpClient]) => NewsDataApiClient(
      apiKey: 'key',
      httpClient: httpClient ??
          MockClient((_) async => jsonResponse(200, '{"status":"success"}')),
    );

/// The parameter list of a news registration method.
typedef NewsRegister = Future<NewsdataResponse> Function({
  String? q,
  String? qInTitle,
  String? qInMeta,
  List<String>? country,
  List<String>? excludeCountry,
  List<String>? category,
  List<String>? excludeCategory,
  List<String>? language,
  List<String>? excludeLanguage,
  List<String>? sourceUrl,
  List<String>? excludeSourceUrl,
  String? sourcePriority,
  String? timezone,
  bool? content,
  bool? image,
  bool? video,
  bool? removeDuplicate,
  List<String>? tag,
  String? sentiment,
  double? sentimentScore,
  List<String>? region,
  List<String>? organization,
  List<String>? creator,
  List<String>? dataType,
  List<String>? excludeField,
  String? rawQuery,
});

/// The parameter list of a market registration method.
typedef MarketRegister = Future<NewsdataResponse> Function({
  String? q,
  String? qInTitle,
  String? qInMeta,
  List<String>? country,
  List<String>? excludeCountry,
  List<String>? language,
  List<String>? excludeLanguage,
  List<String>? sourceUrl,
  List<String>? excludeSourceUrl,
  String? sourcePriority,
  String? timezone,
  bool? content,
  bool? image,
  bool? video,
  bool? removeDuplicate,
  List<String>? tag,
  String? sentiment,
  double? sentimentScore,
  List<String>? organization,
  List<String>? marketId,
  List<String>? creator,
  List<String>? dataType,
  List<String>? excludeField,
  String? rawQuery,
});

/// The request paths of the two registration endpoints.
const String newsRegisterPath = '/api/2/websocket/register/news';
const String marketRegisterPath = '/api/2/websocket/register/market';

/// A client that records the query of every request it sends. A request to
/// any path other than [path] gets a 404, so the call fails.
NewsDataApiClient recordingClient(
  List<Map<String, String>> queries, {
  String path = newsRegisterPath,
}) =>
    NewsDataApiClient(
      apiKey: 'key',
      httpClient: MockClient((req) async {
        if (req.url.path != path) {
          return jsonResponse(
            404,
            '{"status":"error","results":'
            '{"message":"unexpected path ${req.url.path}"}}',
          );
        }
        queries.add(req.url.queryParameters);
        return jsonResponse(
          200,
          '{"status":"success","results":{"registration_id":"reg-1"}}',
        );
      }),
    );

/// Calls the news method [pick] returns with every one of its parameters,
/// spread over calls that pass validation, and returns the queries sent.
Future<List<Map<String, String>>> newsParamQueries(
    NewsRegister Function(NewsDataApiClient client) pick) async {
  final queries = <Map<String, String>>[];
  final register = pick(recordingClient(queries));
  await register(
    q: 'bitcoin',
    country: ['us'],
    category: ['business'],
    language: ['en'],
    sourceUrl: ['a.com'],
    sourcePriority: 'top',
    timezone: 'UTC',
    content: true,
    image: false,
    video: true,
    removeDuplicate: true,
    tag: ['economy'],
    sentiment: 'positive',
    sentimentScore: 0.5,
    region: ['london'],
    organization: ['acme'],
    creator: ['jane'],
    dataType: ['news'],
    excludeField: ['content'],
  );
  await register(
    qInTitle: 'pizza',
    excludeCountry: ['gb'],
    excludeCategory: ['sports'],
    excludeLanguage: ['fr'],
    excludeSourceUrl: ['b.com'],
  );
  await register(qInMeta: 'crypto');
  await register(rawQuery: 'q=raw&language=de');
  return queries;
}

/// Calls the market method [pick] returns with every one of its parameters,
/// spread over calls that pass validation, and returns the queries sent.
Future<List<Map<String, String>>> marketParamQueries(
    MarketRegister Function(NewsDataApiClient client) pick) async {
  final queries = <Map<String, String>>[];
  final register = pick(recordingClient(queries, path: marketRegisterPath));
  await register(
    q: 'earnings',
    country: ['us'],
    language: ['en'],
    sourceUrl: ['a.com'],
    sourcePriority: 'top',
    timezone: 'UTC',
    content: true,
    image: false,
    video: true,
    removeDuplicate: true,
    tag: ['economy'],
    sentiment: 'positive',
    sentimentScore: 0.5,
    organization: ['apple'],
    marketId: ['aapl-us-vy', 'msft-us-vy'],
    creator: ['jane'],
    dataType: ['news'],
    excludeField: ['content'],
  );
  await register(
    qInTitle: 'apple',
    excludeCountry: ['gb'],
    excludeLanguage: ['fr'],
    excludeSourceUrl: ['b.com'],
  );
  await register(qInMeta: 'shares');
  await register(rawQuery: 'q=raw&market_id=aapl-us-vy');
  return queries;
}

void main() {
  group('NewsDataApiWebSocket.stream', () {
    test('yields each response as it arrives', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send(articleFrame('a1', 'one'));
        c.send(articleFrame('a2', 'two'));
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      final titles = <String>[];
      await for (final response in ws.stream('reg-1')) {
        titles.add(response.articlesV2.first.title!);
        if (titles.length == 2) break;
      }

      expect(titles, ['one', 'two']);
    });

    test('sends apikey and registration_id in the query', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send(articleFrame('a1', 'one'));
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      await for (final _ in ws.stream('reg-42')) {
        break;
      }

      expect(f.uris.first.queryParameters['apikey'], 'key');
      expect(f.uris.first.queryParameters['registration_id'], 'reg-42');
    });

    test('skips malformed frames', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send('not json at all');
        c.send(articleFrame('a1', 'one'));
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      final seen = <String>[];
      await for (final response in ws.stream('reg-1')) {
        seen.add(response.articlesV2.first.title!);
        break;
      }

      expect(seen, ['one'], reason: 'malformed frame should be skipped');
    });

    test('decodes a market registration article', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send('{"status":"success","total_results":1,"results":[{'
            '"id":"m1","title":"Apple shares rise",'
            '"market_id":["aapl-us-vy"],"ticker":["AAPL"],'
            '"ai":{"summary":"up","organization":["apple"]}}]}');
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      final articles = <ArticleV2>[];
      await for (final response in ws.stream('reg-m')) {
        articles.addAll(response.articlesV2);
        break;
      }

      final a = articles.single;
      expect(a.id, 'm1');
      expect(a.marketId, ['aapl-us-vy']);
      expect(a.ticker, ['AAPL']);
      expect(a.category, isEmpty);
      expect(a.ai.region, isEmpty);
    });

    test('close code 1008 is a permanent rejection and is not retried',
        () async {
      final f = fakeConnector((c) {
        c.open();
        c.drop(1008, 'quota exhausted');
      });
      // reconnect stays ON to prove a permanent rejection is not retried.
      final ws = NewsDataApiWebSocket(
        clientWith(),
        connect: f.connect,
        reconnectDelay: const Duration(milliseconds: 1),
      );

      await expectLater(
        ws.stream('reg-1').toList(),
        throwsA(
          isA<NewsdataWebSocketAuthException>().having(
            (e) => e.message,
            'message',
            contains('quota exhausted'),
          ),
        ),
      );
      expect(f.channels, hasLength(1),
          reason: 'a permanent rejection must not retry');
    });

    test('a handshake rejected with 401 is permanent', () async {
      final f = fakeConnector((c) {
        // What the Dart VM reports when the upgrade is answered with 401.
        c.rejectHandshake(WebSocketChannelException(
          "WebSocketException: Connection to 'https://ws.newsdata.io/"
          "?apikey=key&registration_id=reg-1#' was not upgraded to "
          'websocket, HTTP status code: 401',
        ));
      });
      final ws = NewsDataApiWebSocket(
        clientWith(),
        connect: f.connect,
        reconnectDelay: const Duration(milliseconds: 1),
      );

      await expectLater(
        ws.stream('reg-1').toList(),
        throwsA(isA<NewsdataWebSocketAuthException>()),
      );
      expect(f.channels, hasLength(1));
    });

    test(
        'a transient failure stops with a websocket error when reconnect '
        'is disabled', () async {
      final f = fakeConnector((c) {
        c.rejectHandshake(WebSocketChannelException('connection refused'));
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      await expectLater(
        ws.stream('reg-1').toList(),
        throwsA(
          allOf(
            isA<NewsdataWebSocketException>(),
            isNot(isA<NewsdataWebSocketAuthException>()),
          ),
        ),
      );
    });

    test('reconnects after a transient drop', () async {
      final f = fakeConnector((c) {
        if (c.connectionNumber == 1) {
          c.open();
          c.drop(1011, 'server restart'); // transient
          return;
        }
        c.open();
        c.send(articleFrame('a1', 'after-reconnect'));
      });
      final ws = NewsDataApiWebSocket(
        clientWith(),
        connect: f.connect,
        reconnectDelay: const Duration(milliseconds: 1),
        reconnectDelayMax: const Duration(milliseconds: 5),
      );

      final titles = <String>[];
      await for (final response in ws.stream('reg-1')) {
        titles.add(response.articlesV2.first.title!);
        break;
      }

      expect(titles, ['after-reconnect']);
      expect(f.channels.length, greaterThanOrEqualTo(2));
    });

    test('rejects an empty registration id', () async {
      final ws = NewsDataApiWebSocket(clientWith());
      await expectLater(
        ws.stream('').toList(),
        throwsA(isA<NewsdataValidationException>()),
      );
    });
  });

  group('query management', () {
    test('websocketRegisterNews POSTs to the news endpoint without news_type',
        () async {
      http.Request? captured;
      final mock = MockClient((req) async {
        captured = req;
        return jsonResponse(
          200,
          '{"status":"success","results":{"registration_id":"reg-9"}}',
        );
      });
      final client = clientWith(mock);

      final resp = await client.websocketRegisterNews(q: 'bitcoin');

      expect(captured!.method, 'POST');
      expect(captured!.url.path, newsRegisterPath);
      expect(captured!.url.queryParameters['q'], 'bitcoin');
      expect(captured!.url.queryParameters, isNot(contains('news_type')));
      expect(resp.aggregate!['registration_id'], 'reg-9');
    });

    test(
        'websocketRegisterMarket POSTs to the market endpoint without '
        'news_type', () async {
      http.Request? captured;
      final mock = MockClient((req) async {
        captured = req;
        return jsonResponse(
          200,
          '{"status":"success","results":{"registration_id":"reg-10"}}',
        );
      });
      final client = clientWith(mock);

      final resp = await client.websocketRegisterMarket(
        marketId: ['aapl-us-vy', 'msft-us-vy'],
      );

      expect(captured!.method, 'POST');
      expect(captured!.url.path, marketRegisterPath);
      expect(
        captured!.url.queryParameters['market_id'],
        'aapl-us-vy,msft-us-vy',
      );
      expect(captured!.url.queryParameters, isNot(contains('news_type')));
      expect(resp.aggregate!['registration_id'], 'reg-10');
    });

    test('the news method maps every parameter to its API name', () async {
      final queries = await newsParamQueries((c) => c.websocketRegisterNews);

      expect(queries, [
        {
          'q': 'bitcoin',
          'country': 'us',
          'category': 'business',
          'language': 'en',
          'source_url': 'a.com',
          'source_priority': 'top',
          'timezone': 'UTC',
          'content': '1',
          'image': '0',
          'video': '1',
          'remove_duplicate': '1',
          'tag': 'economy',
          'sentiment': 'positive',
          'sentiment_score': '0.5',
          'region': 'london',
          'organization': 'acme',
          'creator': 'jane',
          'datatype': 'news',
          'exclude_field': 'content',
          'apikey': 'key',
        },
        {
          'q_in_title': 'pizza',
          'exclude_country': 'gb',
          'exclude_category': 'sports',
          'exclude_language': 'fr',
          'exclude_source_url': 'b.com',
          'apikey': 'key',
        },
        {'q_in_meta': 'crypto', 'apikey': 'key'},
        {'q': 'raw', 'language': 'de', 'apikey': 'key'},
      ]);
    });

    test('the market method maps every parameter to its API name', () async {
      MarketRegister pick(NewsDataApiClient c) => c.websocketRegisterMarket;
      final queries = await marketParamQueries(pick);

      expect(queries, [
        {
          'q': 'earnings',
          'country': 'us',
          'language': 'en',
          'source_url': 'a.com',
          'source_priority': 'top',
          'timezone': 'UTC',
          'content': '1',
          'image': '0',
          'video': '1',
          'remove_duplicate': '1',
          'tag': 'economy',
          'sentiment': 'positive',
          'sentiment_score': '0.5',
          'organization': 'apple',
          'market_id': 'aapl-us-vy,msft-us-vy',
          'creator': 'jane',
          'datatype': 'news',
          'exclude_field': 'content',
          'apikey': 'key',
        },
        {
          'q_in_title': 'apple',
          'exclude_country': 'gb',
          'exclude_language': 'fr',
          'exclude_source_url': 'b.com',
          'apikey': 'key',
        },
        {'q_in_meta': 'shares', 'apikey': 'key'},
        {'q': 'raw', 'market_id': 'aapl-us-vy', 'apikey': 'key'},
      ]);
    });

    test('the WebSocket class forwards every news parameter', () async {
      NewsRegister viaWs(NewsDataApiClient c) =>
          NewsDataApiWebSocket(c).websocketRegisterNews;

      expect(
        await newsParamQueries(viaWs),
        await newsParamQueries((c) => c.websocketRegisterNews),
      );
    });

    test('the WebSocket class forwards every market parameter', () async {
      MarketRegister viaWs(NewsDataApiClient c) =>
          NewsDataApiWebSocket(c).websocketRegisterMarket;

      expect(
        await marketParamQueries(viaWs),
        await marketParamQueries((c) => c.websocketRegisterMarket),
      );
    });

    test('websocketFetch uses GET', () async {
      http.Request? captured;
      final mock = MockClient((req) async {
        captured = req;
        return jsonResponse(
          200,
          '{"status":"success","total_results":0,"results":[]}',
        );
      });

      await clientWith(mock).websocketFetch();

      expect(captured!.method, 'GET');
      expect(captured!.url.path, contains('websocket/fetch'));
    });

    test('websocketDelete uses DELETE and carries registration_id', () async {
      http.Request? captured;
      final mock = MockClient((req) async {
        captured = req;
        return jsonResponse(
          200,
          '{"status":"success","results":{"deleted":true}}',
        );
      });

      await clientWith(mock).websocketDelete('reg-9');

      expect(captured!.method, 'DELETE');
      expect(captured!.url.queryParameters['registration_id'], 'reg-9');
    });

    test('websocketDelete rejects an empty id', () {
      expect(
        () => clientWith().websocketDelete(''),
        throwsA(isA<NewsdataValidationException>()),
      );
    });

    test('a resultless success envelope still succeeds', () async {
      final mock =
          MockClient((_) async => jsonResponse(200, '{"status":"success"}'));

      final resp = await clientWith(mock).websocketDelete('reg-9');
      expect(resp.status, 'success');
    });
  });

  // The real-time service moved to API version 2: the management endpoints sit
  // under /2/, news and market queries register at their own endpoints, and a
  // registration takes the v2 filter vocabulary only.
  group('API version 2', () {
    test('the management endpoints are under API version 2', () {
      expect(
        endpointPaths[Endpoint.websocketRegisterNews],
        '2/websocket/register/news',
      );
      expect(
        endpointPaths[Endpoint.websocketRegisterMarket],
        '2/websocket/register/market',
      );
      expect(endpointPaths[Endpoint.websocketFetch], '2/websocket/fetch');
      expect(endpointPaths[Endpoint.websocketDelete], '2/websocket/delete');
    });

    test('the deprecated register identifier names the news endpoint', () {
      // ignore: deprecated_member_use_from_same_package
      expect(Endpoint.websocketRegister, Endpoint.websocketRegisterNews);
    });

    test('websocketRegisterNews sends the v2 filter names', () async {
      http.Request? captured;
      final mock = MockClient((req) async {
        captured = req;
        return jsonResponse(
          200,
          '{"status":"success","results":{"registration_id":"reg-1"}}',
        );
      });

      await clientWith(mock).websocketRegisterNews(
        qInMeta: 'crypto',
        excludeCountry: ['us'],
        sourceUrl: ['bbc.com'],
        sourcePriority: 'top',
        content: true,
        removeDuplicate: true,
        excludeField: ['description'],
      );

      final q = captured!.url.queryParameters;
      expect(q['q_in_meta'], 'crypto');
      expect(q['exclude_country'], 'us');
      expect(q['source_url'], 'bbc.com');
      expect(q['source_priority'], 'top');
      expect(q['content'], '1');
      expect(q['remove_duplicate'], '1');
      expect(q['exclude_field'], 'description');
    });

    test('the register filter set drops the v1 names', () {
      final registerFilters = filters[Endpoint.websocketRegisterNews]!;
      for (final name in [
        'qintitle',
        'qinmeta',
        'excludecountry',
        'excludecategory',
        'excludelanguage',
        'domain',
        'domainurl',
        'excludedomain',
        'excludedomainurl',
        'prioritydomain',
        'full_content',
        'removeduplicate',
        'excludefield',
      ]) {
        expect(registerFilters, isNot(contains(name)), reason: name);
      }
      // Still no date or paging filters on a standing query.
      for (final name in ['from_date', 'to_date', 'page', 'size', 'sort']) {
        expect(registerFilters, isNot(contains(name)), reason: name);
      }
    });

    test('the market filter set is the news set without the news-only names',
        () {
      final news = filters[Endpoint.websocketRegisterNews]!;
      final market = filters[Endpoint.websocketRegisterMarket]!;

      expect(market, hasLength(23));
      expect(market.difference(news), {'market_id'});
      expect(
        news.difference(market),
        {'category', 'exclude_category', 'region'},
      );
    });

    test('websocketRegisterNews rejects a v1 name passed through rawQuery', () {
      expect(
        () => clientWith().websocketRegisterNews(rawQuery: 'qInTitle=pizza'),
        throwsA(isA<NewsdataValidationException>()),
      );
    });

    test('websocketRegisterNews keeps the v2 source_url mutex group', () {
      expect(
        () => clientWith().websocketRegisterNews(
          sourceUrl: ['a.com'],
          excludeSourceUrl: ['b.com'],
        ),
        throwsA(isA<NewsdataValidationException>()),
      );
    });

    test('websocketRegisterMarket keeps the mutex and sentiment rules',
        () async {
      final queries = <Map<String, String>>[];
      final client = recordingClient(queries, path: marketRegisterPath);

      await expectLater(
        client.websocketRegisterMarket(
          sourceUrl: ['a.com'],
          excludeSourceUrl: ['b.com'],
        ),
        throwsA(isA<NewsdataValidationException>()),
      );
      await expectLater(
        client.websocketRegisterMarket(q: 'x', sentimentScore: 50),
        throwsA(isA<NewsdataValidationException>()
            .having((e) => e.param, 'param', 'sentiment_score')),
      );
      expect(queries, isEmpty);
    });

    test('websocketFetch returns one flat entry per registered query',
        () async {
      final mock = MockClient((_) async => jsonResponse(
            200,
            '{"status":"success","total_results":1,"results":[{'
            '"registration_id":"reg-9","active_clients":2,'
            '"last_used":"2026-11-20T10:15:00Z","stream_type":"news",'
            '"query":{"q":"pizza"}}]}',
          ));

      final resp = await clientWith(mock).websocketFetch();

      expect(resp.totalResults, 1);
      expect(resp.rawResults, isA<List<dynamic>>());
      final entry =
          (resp.rawResults as List<dynamic>).first as Map<String, dynamic>;
      expect(entry['registration_id'], 'reg-9');
      expect(entry['active_clients'], 2);
      expect(entry['last_used'], '2026-11-20T10:15:00Z');
    });

    test('websocketFetch passes the stream_type of each entry through',
        () async {
      final mock = MockClient((_) async => jsonResponse(
            200,
            '{"status":"success","total_results":2,"results":['
            '{"registration_id":"reg-1","stream_type":"news","query":{}},'
            '{"registration_id":"reg-2","stream_type":"market",'
            '"query":{"market_id":"aapl-us-vy"}}]}',
          ));

      final resp = await clientWith(mock).websocketFetch();

      final types = [
        for (final entry in resp.rawResults as List<dynamic>)
          (entry as Map<String, dynamic>)['stream_type'],
      ];
      expect(types, ['news', 'market']);
    });

    // RegistrationLimitExceeded means every registration slot the plan allows
    // is in use. It is never retried, but keeps the base exception: it is
    // about slots, not credits, so there is no dedicated subclass.
    test('RegistrationLimitExceeded keeps the base exception', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        return jsonResponse(
          429,
          '{"status":"error","results":{"message":"limit",'
          '"code":"RegistrationLimitExceeded"}}',
        );
      });
      final client = NewsDataApiClient(
        apiKey: 'key',
        httpClient: mock,
        maxRetries: 5,
        retryBackoff: Duration.zero,
      );

      await expectLater(
        client.websocketRegisterNews(q: 'x'),
        throwsA(
          allOf(
            isA<NewsdataRateLimitException>(),
            isNot(isA<NewsdataApiLimitExceededException>()),
            isNot(isA<NewsdataApiKeyLimitExceededException>()),
          ),
        ),
      );
      expect(calls, 1, reason: 'a full registration set must not retry');
    });
  });

  // websocketRegister is deprecated (an analyzer diagnostic at each call
  // site) but still registers news exactly as websocketRegisterNews does, at
  // the news endpoint (recordingClient fails a request to any other path).
  group('deprecated websocketRegister', () {
    test('the client method still registers news', () async {
      final queries = <Map<String, String>>[];
      final client = recordingClient(queries);

      // ignore: deprecated_member_use_from_same_package
      await client.websocketRegister(q: 'bitcoin');

      expect(queries.single, {'q': 'bitcoin', 'apikey': 'key'});
    });

    test('the WebSocket class method still registers news', () async {
      final queries = <Map<String, String>>[];
      final ws = NewsDataApiWebSocket(recordingClient(queries));

      // ignore: deprecated_member_use_from_same_package
      await ws.websocketRegister(q: 'bitcoin');

      expect(queries.single, {'q': 'bitcoin', 'apikey': 'key'});
    });

    test('the client method forwards every news parameter', () async {
      // ignore: deprecated_member_use_from_same_package
      NewsRegister deprecated(NewsDataApiClient c) => c.websocketRegister;

      expect(
        await newsParamQueries(deprecated),
        await newsParamQueries((c) => c.websocketRegisterNews),
      );
    });

    test('the WebSocket class method forwards every news parameter', () async {
      NewsRegister deprecated(NewsDataApiClient c) {
        final ws = NewsDataApiWebSocket(c);
        // ignore: deprecated_member_use_from_same_package
        return ws.websocketRegister;
      }

      expect(
        await newsParamQueries(deprecated),
        await newsParamQueries((c) => c.websocketRegisterNews),
      );
    });

    test('takes exactly the parameters of the news method', () {
      final client = clientWith();
      final ws = NewsDataApiWebSocket(client);

      expect(
        // ignore: deprecated_member_use_from_same_package
        client.websocketRegister.runtimeType,
        client.websocketRegisterNews.runtimeType,
      );
      expect(
        // ignore: deprecated_member_use_from_same_package
        ws.websocketRegister.runtimeType,
        ws.websocketRegisterNews.runtimeType,
      );
    });
  });
}
