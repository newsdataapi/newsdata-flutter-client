// Two flavours of pagination: scrollAll (merged) and paginate (Stream).

import 'dart:io';

import 'package:newsdataapi/newsdataapi.dart';

Future<void> main() async {
  final apiKey = Platform.environment['NEWSDATA_API_KEY'];
  if (apiKey == null || apiKey.isEmpty) {
    stderr.writeln('set NEWSDATA_API_KEY in your env');
    exit(1);
  }

  final client = NewsDataApiClient(apiKey: apiKey);

  try {
    // 1. scrollAll: follow next_page and return one merged response.
    final merged = await client.scrollAll(
      endpoint: Endpoint.newsV2,
      params: {'q': 'news'},
      maxResults: 200,
    );
    print('merged total: ${merged.articlesV2.length}');

    // 2. paginate: idiomatic Stream<NewsdataResponse>, one page at a time.
    var page = 0;
    await for (final r in client.paginate(
      endpoint: Endpoint.newsV2,
      params: {'q': 'news'},
      maxPages: 5,
    )) {
      page += 1;
      print('page $page: ${r.articlesV2.length} articles');
    }
  } on NewsdataException catch (e) {
    print('Request failed: $e');
    exitCode = 1;
  } finally {
    client.close();
  }
}
