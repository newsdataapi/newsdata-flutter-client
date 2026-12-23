// Typed shapes for API responses.

import 'dart:convert';

import 'article_v2.dart';

/// Top-level envelope returned by every endpoint.
///
/// `rawResults` holds the JSON for `results` because its shape varies by
/// endpoint:
///   - news endpoints (newsV2, marketV2, cryptoV2; v1 latest, archive,
///     crypto, market) return a `List`;
///   - the v2 count endpoints return a `List` of per-interval counts, each
///     with `date_time` and `count`, and the overall count in [totalResults];
///   - the v1 count endpoints return one aggregate `Map` when called without
///     an interval, and a `List` of per-interval counts with one.
///
/// Use [articlesV2] / [articles] / [aggregate] to decode it into a typed
/// shape. [articlesV2] decodes the v2 article layout — the v2 endpoints and
/// the real-time stream — and [articles] the v1 one.
class NewsdataResponse {
  NewsdataResponse({
    this.status,
    this.totalResults = 0,
    this.rawResults,
    this.nextPage,
    this.headers,
  });

  /// Decode a raw JSON map (as parsed by `jsonDecode`) into a response.
  ///
  /// v2 and v1 spell the envelope's total and cursor differently
  /// (`total_results`/`next_page` vs `totalResults`/`nextPage`); either is
  /// accepted, so [totalResults] and [nextPage] are populated whichever
  /// version answered.
  factory NewsdataResponse.fromJson(Map<String, dynamic> json) {
    return NewsdataResponse(
      status: json['status'] as String?,
      totalResults: (json['total_results'] as int?) ??
          (json['totalResults'] as int?) ??
          0,
      rawResults: json['results'],
      nextPage: (json['next_page'] as String?) ?? (json['nextPage'] as String?),
    );
  }

  final String? status;
  final int totalResults;
  final dynamic rawResults;
  final String? nextPage;

  /// Set when the client was configured with `includeHeaders: true`.
  final Map<String, String>? headers;

  /// `rawResults` decoded as a list of v1 articles — the layout of the v1
  /// endpoints. Returns an empty list when `rawResults` is null, empty, or
  /// not a list (e.g. a v1 count called without an interval). A count
  /// response's per-interval list is not articles: read it through
  /// [rawResults]; decoding it here yields one empty article per interval.
  ///
  /// Use [articlesV2] instead for the v2 endpoints and the real-time stream,
  /// whose articles spell the same data differently (`url`, `published_at`,
  /// `id`).
  List<Article> get articles {
    final raw = rawResults;
    if (raw is! List) return const <Article>[];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(Article.fromJson)
        .toList(growable: false);
  }

  /// `rawResults` decoded as a list of v2 articles — the layout of the v2
  /// endpoints and of the real-time stream. Returns an empty list when
  /// `rawResults` is null, empty, or not a list (e.g. a v1 count called
  /// without an interval). A count response's per-interval list is not
  /// articles: read it through [rawResults]; decoding it here yields one
  /// empty article per interval.
  ///
  /// Use [articles] instead for the v1 endpoints, whose articles spell the
  /// same data differently (`link`, `pubDate`, `article_id`).
  List<ArticleV2> get articlesV2 {
    final raw = rawResults;
    if (raw is! List) return const <ArticleV2>[];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(ArticleV2.fromJson)
        .toList(growable: false);
  }

  /// `rawResults` decoded as a map — the shape a v1 count returns when called
  /// without an interval, and the shape of the `websocketRegisterNews` /
  /// `websocketRegisterMarket` response.
  /// Returns null when `rawResults` is not a map, as on every v2 count
  /// response; read those through [totalResults] and [rawResults].
  Map<String, dynamic>? get aggregate {
    final raw = rawResults;
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.cast<String, dynamic>();
    }
    return null;
  }

  /// Re-serialize a custom-built response. Internal helper for pagination.
  Map<String, dynamic> toJson() => {
        if (status != null) 'status': status,
        'totalResults': totalResults,
        if (rawResults != null) 'results': rawResults,
        if (nextPage != null) 'nextPage': nextPage,
      };

  @override
  String toString() {
    final r = jsonEncode(toJson());
    return r.length > 120 ? '${r.substring(0, 120)}…' : r;
  }
}

/// One news article from API v1. Field names use camelCase; JSON tags use the
/// API's snake_case.
///
/// The crypto endpoint fills [coin]; the market endpoint fills [symbol] and
/// [marketId].
///
/// v2 renamed and regrouped these fields; see [ArticleV2].
class Article {
  Article({
    required this.articleId,
    this.title,
    this.link,
    this.description,
    this.content,
    this.keywords = const [],
    this.creator = const [],
    this.videoUrl,
    this.imageUrl,
    this.pubDate,
    this.pubDateTZ,
    this.sourceId,
    this.sourcePriority,
    this.sourceUrl,
    this.sourceIcon,
    this.sourceName,
    this.language,
    this.country = const [],
    this.category = const [],
    this.aiTag = const [],
    this.aiRegion = const [],
    this.aiOrg = const [],
    this.sentiment,
    this.sentimentStats,
    this.dataType,
    this.symbol = const [],
    this.marketId = const [],
    this.fetchedAt,
    this.aiSummary,
    this.duplicate,
    this.coin = const [],
  });

  factory Article.fromJson(Map<String, dynamic> json) => Article(
        articleId: (json['article_id'] as String?) ?? '',
        title: json['title'] as String?,
        link: json['link'] as String?,
        description: json['description'] as String?,
        content: json['content'] as String?,
        keywords: _stringList(json['keywords']),
        creator: _stringList(json['creator']),
        videoUrl: json['video_url'] as String?,
        imageUrl: json['image_url'] as String?,
        pubDate: json['pubDate'] as String?,
        pubDateTZ: json['pubDateTZ'] as String?,
        sourceId: json['source_id'] as String?,
        sourcePriority: _toInt(json['source_priority']),
        sourceUrl: json['source_url'] as String?,
        sourceIcon: json['source_icon'] as String?,
        sourceName: json['source_name'] as String?,
        language: json['language'] as String?,
        country: _stringList(json['country']),
        category: _stringList(json['category']),
        aiTag: _stringList(json['ai_tag']),
        aiRegion: _stringList(json['ai_region']),
        aiOrg: _stringList(json['ai_org']),
        sentiment: json['sentiment'] as String?,
        sentimentStats: json['sentiment_stats'] is Map
            ? Map<String, dynamic>.from(json['sentiment_stats'] as Map)
            : null,
        dataType: json['datatype'] as String?,
        symbol: _stringList(json['symbol']),
        marketId: _stringList(json['market_id']),
        fetchedAt: json['fetched_at'] as String?,
        aiSummary: json['ai_summary'] as String?,
        duplicate: json['duplicate'] as bool?,
        coin: _stringList(json['coin']),
      );

  final String articleId;
  final String? title;
  final String? link;
  final String? description;
  final String? content;
  final List<String> keywords;
  final List<String> creator;
  final String? videoUrl;
  final String? imageUrl;
  final String? pubDate;
  final String? pubDateTZ;
  final String? sourceId;
  final int? sourcePriority;
  final String? sourceUrl;
  final String? sourceIcon;
  final String? sourceName;
  final String? language;
  final List<String> country;
  final List<String> category;
  final List<String> aiTag;
  final List<String> aiRegion;
  final List<String> aiOrg;
  final String? sentiment;
  final Map<String, dynamic>? sentimentStats;
  final String? dataType;
  final List<String> symbol;
  final List<String> marketId;

  /// When the platform fetched the article.
  final String? fetchedAt;

  /// A short AI-written summary of the article.
  final String? aiSummary;

  /// Whether the platform considers the article a duplicate.
  final bool? duplicate;

  /// Cryptocurrencies the article mentions (crypto endpoint).
  final List<String> coin;

  @override
  String toString() => 'Article(id: $articleId, title: $title)';
}

List<String> _stringList(dynamic value) {
  if (value is List) {
    return value
        .map((e) => e is String ? e : e?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }
  if (value is String && value.isNotEmpty) return [value];
  return const [];
}

int? _toInt(dynamic value) {
  if (value is int) return value;
  if (value is String) return int.tryParse(value);
  if (value is num) return value.toInt();
  return null;
}
