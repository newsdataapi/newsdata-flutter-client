// Real-time news streaming. Set NEWSDATA_API_KEY in your env and run:
//
//   dart run example/websocket_example.dart
//
// Articles are matched by a registered query. If NEWSDATA_REGISTRATION_ID is
// set, that query is streamed directly; otherwise the example registers a demo
// query first and prints the resulting registration_id so you can reuse it on
// the next run. The demo query is a news query (q="pizza"); set
// NEWSDATA_WS_TYPE=market for a financial-market query instead (market_id
// aapl-us-vy and msft-us-vy, which needs market access on your plan). Market
// articles also carry the tickers they mention.
//
// The registration is kept when the example stops. To remove it, call
// `client.websocketDelete(registrationId)`.

import 'dart:async';
import 'dart:io';

import 'package:newsdataapi/newsdataapi.dart';

/// The Apple and Microsoft listings the market demo query follows.
const demoMarketIds = ['aapl-us-vy', 'msft-us-vy'];

Future<void> main() async {
  final apiKey = Platform.environment['NEWSDATA_API_KEY'];
  if (apiKey == null || apiKey.isEmpty) {
    stderr.writeln('set NEWSDATA_API_KEY in your env');
    exit(1);
  }

  final client = NewsDataApiClient(apiKey: apiKey);
  final ws = NewsDataApiWebSocket(client);
  StreamSubscription<ProcessSignal>? interrupt;

  try {
    final fromEnv = Platform.environment['NEWSDATA_REGISTRATION_ID'];
    final registrationId = fromEnv != null && fromEnv.isNotEmpty
        ? fromEnv
        : await registerDemoQuery(ws);

    // Stop cleanly on Ctrl-C: close() ends the stream without an error.
    interrupt = ProcessSignal.sigint.watch().listen((_) {
      print('\nstopping');
      ws.close();
    });

    print('streaming $registrationId — Ctrl-C to stop');
    await for (final response in ws.stream(registrationId)) {
      for (final article in response.articlesV2) {
        // market articles also list the tickers they mention
        final tickers =
            article.ticker.isEmpty ? '' : '[${article.ticker.join(', ')}] ';
        print('$tickers${article.title} - ${article.url}');
      }
    }
    print('stopped');
  } on NewsdataWebSocketAuthException catch (e) {
    // A refusal is never emitted as news: the server's explanation arrives
    // here with its code (Unauthorized, ApiLimitExceeded,
    // DeviceLimitExceeded, …), also when a market query's plan has no market
    // access.
    stderr.writeln('rejected (${e.code}): ${e.message}');
    exitCode = 1;
  } on NewsdataException catch (e) {
    stderr.writeln('Request failed: $e');
    exitCode = 1;
  } finally {
    await interrupt?.cancel();
    client.close();
  }
}

/// Registers the demo query — a market query when NEWSDATA_WS_TYPE=market,
/// otherwise q="pizza" — and returns its registration_id. Registering an
/// identical query again answers HTTP 409 with the existing id in the response
/// body: that id is reused instead of failing.
Future<String> registerDemoQuery(NewsDataApiWebSocket ws) async {
  final String query;
  final NewsdataResponse registered;
  try {
    if (Platform.environment['NEWSDATA_WS_TYPE'] == 'market') {
      query = 'market_id=${demoMarketIds.join(',')}';
      registered = await ws.websocketRegisterMarket(marketId: demoMarketIds);
    } else {
      query = 'q="pizza"';
      registered = await ws.websocketRegisterNews(q: 'pizza');
    }
  } on NewsdataApiException catch (e) {
    final results = e.responseBody?['results'];
    final existing = results is Map ? results['registration_id'] : null;
    if (e.statusCode == 409 && existing is String) {
      print('query already registered; reusing $existing');
      return existing;
    }
    rethrow;
  }

  final id = registered.aggregate?['registration_id'];
  if (id is! String || id.isEmpty) {
    throw NewsdataException('no registration_id in ${registered.rawResults}');
  }
  print('registered demo query $query -> $id');
  return id;
}
