import 'dart:async';

import 'package:http/testing.dart';
import 'package:newsdataapi/newsdataapi.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'websocket_test.dart'
    show articleFrame, clientWith, fakeConnector, jsonResponse;

/// The response the server sends right before it closes a refused connection.
String errorFrame(String message, String code) =>
    '{"status":"error","results":{"message":"$message","code":"$code"}}';

const refusedMessage =
    'Your API key or registration_id is not valid for real-time access.';

/// The handshake failure the Dart VM reports when the server does not upgrade
/// the connection; newer SDKs append the HTTP status.
WebSocketChannelException handshakeFailure(String query, {int? status}) =>
    WebSocketChannelException(
      "WebSocketException: Connection to 'https://ws.newsdata.io/?$query#' "
      'was not upgraded to websocket'
      '${status == null ? '' : ', HTTP status code: $status'}',
    );

NewsDataApiClient loggingClient(List<String> logs, {String apiKey = 'key'}) =>
    NewsDataApiClient(
      apiKey: apiKey,
      httpClient:
          MockClient((_) async => jsonResponse(200, '{"status":"success"}')),
      logger: (level, message) => logs.add('$level $message'),
    );

/// Wait until [condition] holds, failing after about two seconds.
Future<void> until(bool Function() condition) async {
  for (var i = 0; i < 400 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(condition(), isTrue, reason: 'condition not reached in time');
}

void main() {
  group('a refused connection (error response, then close)', () {
    test(
        'close 1008: the error response is not emitted, and the auth error '
        'carries its message, code and body', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send(errorFrame(refusedMessage, 'Unauthorized'));
        c.drop(1008, 'Unauthorized');
      });
      // reconnect stays on: a refusal must still not be retried.
      final ws = NewsDataApiWebSocket(
        clientWith(),
        connect: f.connect,
        reconnectDelay: const Duration(milliseconds: 1),
      );

      final events = <NewsdataResponse>[];
      await expectLater(
        ws.stream('reg-1').forEach(events.add),
        throwsA(
          isA<NewsdataWebSocketAuthException>()
              .having((e) => e.message, 'message', refusedMessage)
              .having((e) => e.code, 'code', 'Unauthorized')
              .having(
                  (e) => e.responseBody?['status'], 'responseBody', 'error'),
        ),
      );
      expect(events, isEmpty, reason: 'the error response is not news');
      expect(f.channels, hasLength(1));
    });

    test(
        'close 1011 with reconnect off: a websocket error with the server '
        'message', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send(errorFrame('Internal server error', 'InternalError'));
        c.drop(1011, 'InternalError');
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      final events = <NewsdataResponse>[];
      await expectLater(
        ws.stream('reg-1').forEach(events.add),
        throwsA(
          allOf(
            isA<NewsdataWebSocketException>()
                .having((e) => e.message, 'message', 'Internal server error')
                .having((e) => e.code, 'code', 'InternalError'),
            isNot(isA<NewsdataWebSocketAuthException>()),
          ),
        ),
      );
      expect(events, isEmpty);
    });

    test('a normal close after an error response ends quietly', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send(errorFrame('Shutting down', 'ServiceStopping'));
        c.drop(1000);
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      final events = await ws.stream('reg-1').toList();

      expect(events, isEmpty);
    });
  });

  group('reconnect: false', () {
    for (final code in [1011, 1012, 1013]) {
      test('a close with code $code is an error, not a normal end', () async {
        final f = fakeConnector((c) {
          c.open();
          c.drop(code, 'closing');
        });
        final ws = NewsDataApiWebSocket(clientWith(),
            connect: f.connect, reconnect: false);

        await expectLater(
          ws.stream('reg-1').toList(),
          throwsA(
            allOf(
              isA<NewsdataWebSocketException>()
                  .having((e) => e.message, 'message', contains('$code')),
              isNot(isA<NewsdataWebSocketAuthException>()),
            ),
          ),
        );
      });
    }

    test('a normal close still ends the stream quietly', () async {
      final f = fakeConnector((c) {
        c.open();
        c.send(articleFrame('a1', 'one'));
        c.drop(1000);
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      final events = await ws.stream('reg-1').toList();

      expect(events, hasLength(1));
    });
  });

  test(
      'the reconnect delay keeps growing while the server refuses, and '
      'resets after a connection it accepts', () async {
    final connectedAt = <DateTime>[];
    final f = fakeConnector((c) {
      connectedAt.add(DateTime.now());
      c.open();
      if (c.connectionNumber <= 3) {
        c.send(errorFrame('Internal server error', 'InternalError'));
        c.drop(1011, 'InternalError');
      } else if (c.connectionNumber == 4) {
        c.drop(1011, 'InternalError'); // accepted, then dropped
      } else {
        c.send(articleFrame('a1', 'finally'));
      }
    });
    final logs = <String>[];
    final ws = NewsDataApiWebSocket(
      loggingClient(logs),
      connect: f.connect,
      reconnectDelay: const Duration(milliseconds: 20),
      reconnectDelayMax: const Duration(seconds: 1),
    );

    await for (final response in ws.stream('reg-1')) {
      if (response.status == 'error') continue; // not this test's concern
      break;
    }

    expect(connectedAt, hasLength(5));
    final gaps = [
      for (var i = 1; i < connectedAt.length; i++)
        connectedAt[i].difference(connectedAt[i - 1]).inMilliseconds,
    ];
    expect(gaps[1], greaterThanOrEqualTo(40), reason: 'gaps: $gaps');
    expect(gaps[2], greaterThanOrEqualTo(80), reason: 'gaps: $gaps');
    expect(gaps[3], lessThan(gaps[2]), reason: 'gaps: $gaps');

    final delays = [
      for (final line in logs)
        if (RegExp(r'reconnecting in (\S+)$').firstMatch(line) case final m?)
          m[1],
    ];
    expect(delays, [
      const Duration(milliseconds: 20).toString(),
      const Duration(milliseconds: 40).toString(),
      const Duration(milliseconds: 80).toString(),
      const Duration(milliseconds: 20).toString(),
    ]);
  });

  group('stopping', () {
    test('cancelling an idle stream completes at once and closes its socket',
        () async {
      final f = fakeConnector((c) => c.open()); // never sends anything
      final ws = NewsDataApiWebSocket(clientWith(), connect: f.connect);

      final subscription = ws.stream('reg-1').listen((_) {});
      await until(() => f.channels.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await subscription.cancel().timeout(const Duration(seconds: 1));
      expect(f.channels.single.closedByClient, isTrue);
    });

    test('cancelling during the reconnect wait stops at once', () async {
      final f = fakeConnector((c) {
        c.open();
        c.drop(1011, 'InternalError');
      });
      final ws = NewsDataApiWebSocket(
        clientWith(),
        connect: f.connect,
        reconnectDelay: const Duration(seconds: 5),
      );

      final subscription = ws.stream('reg-1').listen((_) {});
      await until(() => f.channels.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await subscription.cancel().timeout(const Duration(seconds: 1));
      expect(f.channels, hasLength(1), reason: 'no reconnect after a cancel');
    });

    test('two streams on one object do not close each other', () async {
      final f = fakeConnector((c) => c.open());
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      final first = ws.stream('reg-a').listen((_) {});
      await until(() => f.channels.length == 1);
      unawaited(first.cancel());

      final titles = <String>[];
      final second = ws
          .stream('reg-b')
          .listen((r) => titles.add(r.articlesV2.first.title!));
      await until(() => f.channels.length == 2);
      f.channels[1].send(articleFrame('b1', 'first'));
      await until(() => titles.length == 1);

      // A frame for the cancelled stream must not end the new one.
      f.channels[0].send(articleFrame('a1', 'late'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      f.channels[1].send(articleFrame('b2', 'second'));
      await until(() => titles.length == 2);

      expect(titles, ['first', 'second']);
      expect(f.channels[1].closedByClient, isFalse);
      await second.cancel();
    });

    test('close() ends every active stream', () async {
      final f = fakeConnector((c) => c.open());
      final ws = NewsDataApiWebSocket(clientWith(), connect: f.connect);

      final done = <String>[];
      ws.stream('reg-a').listen((_) {}, onDone: () => done.add('a'));
      ws.stream('reg-b').listen((_) {}, onDone: () => done.add('b'));
      await until(() => f.channels.length == 2);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      ws.close();

      await until(() => done.length == 2);
      expect(done, unorderedEquals(['a', 'b']));
      expect(f.channels.every((c) => c.closedByClient), isTrue);
    });
  });

  group('handshake failures', () {
    test('digits like 401 in the URL do not make a failure permanent',
        () async {
      final f = fakeConnector((c) {
        c.rejectHandshake(
            handshakeFailure('apikey=key401&registration_id=reg-403'));
      });
      final ws = NewsDataApiWebSocket(clientWith(),
          connect: f.connect, reconnect: false);

      await expectLater(
        ws.stream('reg-403').toList(),
        throwsA(
          allOf(
            isA<NewsdataWebSocketException>(),
            isNot(isA<NewsdataWebSocketAuthException>()),
          ),
        ),
      );
    });

    for (final status in [401, 403]) {
      test('a handshake answered with HTTP $status is permanent', () async {
        final f = fakeConnector((c) {
          c.rejectHandshake(handshakeFailure('apikey=key&registration_id=reg-1',
              status: status));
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
    }

    test('a handshake timeout closes that connection before reconnecting',
        () async {
      final f = fakeConnector((c) {
        if (c.connectionNumber == 1) return; // the handshake never completes
        c.open();
        c.send(articleFrame('a1', 'second try'));
      });
      final ws = NewsDataApiWebSocket(
        clientWith(),
        connect: f.connect,
        handshakeTimeout: const Duration(milliseconds: 30),
        reconnectDelay: const Duration(milliseconds: 1),
      );

      await for (final _ in ws.stream('reg-1')) {
        break;
      }

      expect(f.channels.first.closedByClient, isTrue,
          reason: 'the timed-out socket must not be left open');
    });
  });

  group('the API key never leaks from the stream', () {
    const key = 'secret-ws-key';

    test('in the error a failed handshake throws', () async {
      final f = fakeConnector((c) {
        c.rejectHandshake(
            handshakeFailure('apikey=$key&registration_id=reg-1'));
      });
      final logs = <String>[];
      final ws = NewsDataApiWebSocket(loggingClient(logs, apiKey: key),
          connect: f.connect, reconnect: false);

      final error = await ws
          .stream('reg-1')
          .toList()
          .then<Object?>((_) => null, onError: (Object e) => e);

      expect(error, isA<NewsdataWebSocketException>());
      final e = error as NewsdataWebSocketException;
      for (final text in [e.message, e.toString(), '${e.cause}', ...logs]) {
        expect(text, isNot(contains(key)), reason: text);
      }
    });

    test('in the log line of a reconnect', () async {
      final f = fakeConnector((c) {
        if (c.connectionNumber == 1) {
          c.rejectHandshake(
              handshakeFailure('apikey=$key&registration_id=reg-1'));
          return;
        }
        c.open();
        c.send(articleFrame('a1', 'one'));
      });
      final logs = <String>[];
      final ws = NewsDataApiWebSocket(
        loggingClient(logs, apiKey: key),
        connect: f.connect,
        reconnectDelay: const Duration(milliseconds: 1),
      );

      await for (final _ in ws.stream('reg-1')) {
        break;
      }

      expect(logs.where((l) => l.contains('reconnecting')), isNotEmpty);
      for (final line in logs) {
        expect(line, isNot(contains(key)), reason: line);
      }
    });
  });
}
