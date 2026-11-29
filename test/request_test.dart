import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:newsdataapi/newsdataapi.dart';
import 'package:test/test.dart';

http.Response jsonResponse(int status, String body,
        {Map<String, String>? headers}) =>
    http.Response(body, status, headers: headers ?? const {});

const rateLimitBody = '{"status":"error","results":'
    '{"message":"Too many requests","code":"RateLimitExceeded"}}';

void main() {
  group('the API key never leaks', () {
    const key = 'secret-key-123';

    test('from a network error, its cause or the log', () async {
      final logs = <String>[];
      final mock = MockClient((req) async =>
          throw http.ClientException('Connection refused', req.url));
      final client = NewsDataApiClient(
        apiKey: key,
        httpClient: mock,
        maxRetries: 2,
        retryBackoff: Duration.zero,
        logger: (level, message) => logs.add(message),
      );

      final error = await client
          .latest(q: 'x')
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<NewsdataNetworkException>());
      final e = error as NewsdataNetworkException;
      for (final text in [e.message, e.toString(), '${e.cause}', ...logs]) {
        expect(text, isNot(contains(key)), reason: text);
      }
      expect(e.toString(), contains('apikey=REDACTED'),
          reason: 'the URL is still reported, without the key');
    });

    test('redactApiKey cleans every key in free text and keeps the rest', () {
      expect(
        redactApiKey("Connection to 'wss://ws.example/?apikey=abc' failed, "
            'uri=https://api.example/1/latest?q=1&apikey=def&page=2'),
        "Connection to 'wss://ws.example/?apikey=REDACTED' failed, "
        'uri=https://api.example/1/latest?q=1&apikey=REDACTED&page=2',
      );
    });
  });

  group('429 with Retry-After', () {
    test('longer than retryBackoffMax: thrown at once with retryAfter',
        () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        return jsonResponse(429, rateLimitBody,
            headers: const {'retry-after': '615'});
      });
      // retryBackoffMax keeps its default of 60 s.
      final client =
          NewsDataApiClient(apiKey: 'key', httpClient: mock, maxRetries: 3);

      await expectLater(
        client.latest(q: 'x').timeout(const Duration(seconds: 3)),
        throwsA(isA<NewsdataRateLimitException>()
            .having((e) => e.retryAfter, 'retryAfter', 615)),
      );
      expect(calls, 1);
    });

    test('within retryBackoffMax: waits Retry-After plus one second', () async {
      var calls = 0;
      final mock = MockClient((_) async {
        calls++;
        if (calls == 1) {
          return jsonResponse(429, rateLimitBody,
              headers: const {'retry-after': '0'});
        }
        return jsonResponse(200, '{"status":"success","results":[]}');
      });
      final client = NewsDataApiClient(
        apiKey: 'key',
        httpClient: mock,
        maxRetries: 2,
        retryBackoff: Duration.zero,
      );

      final watch = Stopwatch()..start();
      await client.latest(q: 'x');

      expect(calls, 2);
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(990));
    });
  });

  test('the timeout also covers reading the body', () async {
    final neverEnds = StreamController<List<int>>();
    addTearDown(neverEnds.close);
    final mock = MockClient.streaming(
        (request, body) async => http.StreamedResponse(neverEnds.stream, 200));
    final client = NewsDataApiClient(
      apiKey: 'key',
      httpClient: mock,
      timeout: const Duration(milliseconds: 100),
      maxRetries: 1,
    );

    await expectLater(
      client.latest(q: 'x').timeout(const Duration(seconds: 3)),
      throwsA(isA<NewsdataNetworkException>()),
    );
  });

  test('a JSON body without a charset is decoded as UTF-8', () async {
    const title = 'हिन्दी समाचार — Ünïcödé';
    final body = utf8.encode('{"status":"success","totalResults":1,'
        '"results":[{"article_id":"1","title":"$title"}]}');
    final mock = MockClient((_) async => http.Response.bytes(body, 200,
        headers: const {'content-type': 'application/json'}));

    final resp =
        await NewsDataApiClient(apiKey: 'key', httpClient: mock).latest(q: 'x');

    expect(resp.articles.single.title, title);
  });
}
