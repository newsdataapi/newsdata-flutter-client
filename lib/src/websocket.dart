// Real-time WebSocket support for NewsData.io.
//
// Uses `web_socket_channel`, which works on native and web targets alike
// (`dart:io`'s WebSocket is native-only).

import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/status.dart' as ws_status;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'client.dart';
import 'constants.dart';
import 'errors.dart';
import 'response.dart';

/// NewsData.io real-time WebSocket service.
///
/// The real-time service is part of API v2, so registrations take the v2
/// filter names and responses carry the v2 envelope and article layout.
///
/// Registers, lists, and deletes the account's real-time queries and streams
/// the responses for a registered query. The management calls delegate to the
/// wrapped [NewsDataApiClient]. [websocketRegisterNews] registers a news
/// query and [websocketRegisterMarket] a financial-market one:
///
/// ```dart
/// final client = NewsDataApiClient(apiKey: 'YOUR_API_KEY');
/// final ws = NewsDataApiWebSocket(client);
///
/// final registered = await ws.websocketRegisterNews(q: 'bitcoin');
/// final id = registered.aggregate!['registration_id'] as String;
///
/// await for (final response in ws.stream(id)) {
///   for (final article in response.articlesV2) {
///     print('${article.title} - ${article.url} (${article.source.name})');
///   }
/// }
/// ```
///
/// Transient drops (network errors, server restarts, abnormal closes) are
/// reconnected automatically with a capped exponential backoff; pass
/// `reconnect: false` to stop on the first disconnect instead, which throws
/// [NewsdataWebSocketException] for any close other than a normal one (1000,
/// 1001). A permanent rejection (close code 1008) always throws
/// [NewsdataWebSocketAuthException] and is never retried. The error response
/// the server sends with a refusal is never emitted as news: it becomes the
/// exception's [NewsdataWebSocketException.message],
/// [NewsdataWebSocketException.code] and
/// [NewsdataWebSocketException.responseBody].
///
/// Break out of the `await for` loop, cancel the subscription, or call
/// [close] to stop; the connection is closed at once either way. Each [stream]
/// call has its own connection, and [close] ends all of them.
///
/// To send keepalive pings on native platforms (not the web), pass a connector
/// that sets them; a peer that stops answering is then closed and, with
/// `reconnect` on, reconnected:
///
/// ```dart
/// import 'package:web_socket_channel/io.dart';
///
/// final ws = NewsDataApiWebSocket(
///   client,
///   connect: (uri) => IOWebSocketChannel.connect(
///     uri,
///     pingInterval: const Duration(seconds: 30),
///   ),
/// );
/// ```
class NewsDataApiWebSocket {
  NewsDataApiWebSocket(
    this._client, {
    String baseUrl = wsBaseUrl,
    bool reconnect = true,
    Duration reconnectDelay = wsReconnectDelay,
    Duration reconnectDelayMax = wsReconnectDelayMax,
    Duration handshakeTimeout = wsHandshakeTimeout,
    WebSocketChannel Function(Uri uri)? connect,
  })  : _baseUrl = baseUrl,
        _reconnect = reconnect,
        _reconnectDelay = reconnectDelay,
        _reconnectDelayMax = reconnectDelayMax,
        _handshakeTimeout = handshakeTimeout,
        _connect = connect ?? WebSocketChannel.connect;

  final NewsDataApiClient _client;
  final String _baseUrl;
  final bool _reconnect;
  final Duration _reconnectDelay;
  final Duration _reconnectDelayMax;
  final Duration _handshakeTimeout;

  /// Opens a connection; defaults to [WebSocketChannel.connect]. Pass your
  /// own to configure the connection, for example to send pings (see the
  /// class docs).
  final WebSocketChannel Function(Uri uri) _connect;

  /// The running [stream] calls.
  final Set<_Session> _sessions = {};

  // ---- query management -------------------------------------------------

  /// Register a real-time news query. See
  /// [NewsDataApiClient.websocketRegisterNews].
  Future<NewsdataResponse> websocketRegisterNews({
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
  }) {
    return _client.websocketRegisterNews(
      q: q,
      qInTitle: qInTitle,
      qInMeta: qInMeta,
      country: country,
      excludeCountry: excludeCountry,
      category: category,
      excludeCategory: excludeCategory,
      language: language,
      excludeLanguage: excludeLanguage,
      sourceUrl: sourceUrl,
      excludeSourceUrl: excludeSourceUrl,
      sourcePriority: sourcePriority,
      timezone: timezone,
      content: content,
      image: image,
      video: video,
      removeDuplicate: removeDuplicate,
      tag: tag,
      sentiment: sentiment,
      sentimentScore: sentimentScore,
      region: region,
      organization: organization,
      creator: creator,
      dataType: dataType,
      excludeField: excludeField,
      rawQuery: rawQuery,
    );
  }

  /// Register a real-time financial-market news query. See
  /// [NewsDataApiClient.websocketRegisterMarket].
  Future<NewsdataResponse> websocketRegisterMarket({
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
  }) {
    return _client.websocketRegisterMarket(
      q: q,
      qInTitle: qInTitle,
      qInMeta: qInMeta,
      country: country,
      excludeCountry: excludeCountry,
      language: language,
      excludeLanguage: excludeLanguage,
      sourceUrl: sourceUrl,
      excludeSourceUrl: excludeSourceUrl,
      sourcePriority: sourcePriority,
      timezone: timezone,
      content: content,
      image: image,
      video: video,
      removeDuplicate: removeDuplicate,
      tag: tag,
      sentiment: sentiment,
      sentimentScore: sentimentScore,
      organization: organization,
      marketId: marketId,
      creator: creator,
      dataType: dataType,
      excludeField: excludeField,
      rawQuery: rawQuery,
    );
  }

  /// Deprecated: use [websocketRegisterNews] (or [websocketRegisterMarket]
  /// for market news) instead. This method will be removed in a future
  /// release.
  ///
  /// Registers a news query exactly as [websocketRegisterNews] does, with the
  /// same parameters.
  @Deprecated('Use websocketRegisterNews instead, or websocketRegisterMarket '
      'for market news. websocketRegister will be removed in a future release.')
  Future<NewsdataResponse> websocketRegister({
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
  }) {
    return _client.websocketRegisterNews(
      q: q,
      qInTitle: qInTitle,
      qInMeta: qInMeta,
      country: country,
      excludeCountry: excludeCountry,
      category: category,
      excludeCategory: excludeCategory,
      language: language,
      excludeLanguage: excludeLanguage,
      sourceUrl: sourceUrl,
      excludeSourceUrl: excludeSourceUrl,
      sourcePriority: sourcePriority,
      timezone: timezone,
      content: content,
      image: image,
      video: video,
      removeDuplicate: removeDuplicate,
      tag: tag,
      sentiment: sentiment,
      sentimentScore: sentimentScore,
      region: region,
      organization: organization,
      creator: creator,
      dataType: dataType,
      excludeField: excludeField,
      rawQuery: rawQuery,
    );
  }

  /// List registered queries. See [NewsDataApiClient.websocketFetch].
  Future<NewsdataResponse> websocketFetch() => _client.websocketFetch();

  /// Delete a registered query. See [NewsDataApiClient.websocketDelete].
  Future<NewsdataResponse> websocketDelete(String registrationId) =>
      _client.websocketDelete(registrationId);

  // ---- streaming --------------------------------------------------------

  Uri _uri(String registrationId) => Uri.parse(_baseUrl).replace(
        queryParameters: <String, String>{
          'apikey': _client.apiKeyForWebSocket,
          'registration_id': registrationId,
        },
      );

  Duration _nextDelay(Duration delay) {
    final doubled = delay * 2;
    return doubled > _reconnectDelayMax ? _reconnectDelayMax : doubled;
  }

  /// Connect and emit each response for [registrationId] as it arrives.
  /// Responses carry `status`, `total_results` and `results` — read through
  /// [NewsdataResponse.status], [NewsdataResponse.totalResults] and
  /// [NewsdataResponse.rawResults] — and their articles use the v2 layout, so
  /// decode them with [NewsdataResponse.articlesV2]. A market registration's
  /// articles use the market layout: they carry `marketId` and `ticker`, and
  /// no `category` or `ai.region`.
  ///
  /// The connection opens when the stream is listened to. Responses that
  /// arrive while the subscription is paused are buffered.
  Stream<NewsdataResponse> stream(String registrationId) {
    if (registrationId.isEmpty) {
      return Stream.error(NewsdataValidationException(
        'registrationId must be a non-empty string',
        param: 'registration_id',
      ));
    }

    final uri = _uri(registrationId);
    final controller = StreamController<NewsdataResponse>();
    _Session? session;
    controller
      ..onListen = () {
        final started = _Session(this, uri, controller);
        session = started;
        _sessions.add(started);
        unawaited(started.run().whenComplete(() => _sessions.remove(started)));
      }
      ..onCancel = () => session?.stop();
    return controller.stream;
  }

  /// Close every active [stream]; each one ends without an error.
  void close() {
    for (final session in _sessions.toList()) {
      session.stop();
    }
  }
}

/// One [NewsDataApiWebSocket.stream] call: its connection, its reconnect
/// wait, and whether it has been stopped.
class _Session {
  _Session(this._ws, this._uri, this._out)
      : _logUrl = redactApiKey(_uri.toString());

  final NewsDataApiWebSocket _ws;
  final Uri _uri;
  final String _logUrl;
  final StreamController<NewsdataResponse> _out;

  bool _stopped = false;
  WebSocketChannel? _channel;

  /// Completes on [stop], cutting short whatever [run] is waiting for.
  final Completer<void> _stopSignal = Completer<void>();

  /// Stop at once: close the connection and end any reconnect wait.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _stopSignal.complete();
    _closeChannel();
  }

  void _closeChannel() {
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      unawaited(
        channel.sink.close(ws_status.normalClosure).catchError((Object _) {}),
      );
    }
  }

  /// Wait for [future], or for [stop], whichever comes first.
  Future<void> _untilStopped(Future<void> future) =>
      Future.any([future, _stopSignal.future]);

  void _log(String level, String message) =>
      _ws._client.logFromWebSocket(level, message);

  Future<void> run() async {
    var delay = _ws._reconnectDelay;
    try {
      while (!_stopped) {
        final channel = _ws._connect(_uri);
        _channel = channel;

        final delayBefore = delay;
        var opened = false;
        Object? failure;
        _Refusal? refusal;
        StreamSubscription<Object?>? subscription;

        try {
          // `ready` completes when the handshake succeeds, and throws on a
          // rejected or failed one.
          await _untilStopped(channel.ready.timeout(_ws._handshakeTimeout));
          if (_stopped) return;
          opened = true;
          _log('info', 'connected to $_logUrl');
          delay = _ws._reconnectDelay; // reset after a successful connect

          final ended = Completer<void>();
          subscription = channel.stream.listen(
            (message) {
              final json = _decode(message);
              if (json == null) return; // skip malformed frames
              if (json['status'] == 'error') {
                // Sent right before the server closes a refused connection:
                // thrown with that close, and the backoff keeps growing.
                refusal = _Refusal.from(json);
                delay = delayBefore;
                return;
              }
              final response = _parse(json);
              if (response != null && !_stopped) _out.add(response);
            },
            onError: (Object e) {
              failure = e;
              if (!ended.isCompleted) ended.complete();
            },
            onDone: () {
              if (!ended.isCompleted) ended.complete();
            },
            cancelOnError: true,
          );
          await _untilStopped(ended.future);
        } catch (e) {
          failure = e;
        }

        // Closes this connection whatever happened, a handshake that timed
        // out included, so no socket is left behind.
        _closeChannel();
        if (subscription != null) unawaited(subscription.cancel());
        if (_stopped) return;

        final closeCode = channel.closeCode;
        final closeReason = channel.closeReason ?? '';
        final failed = failure;

        // Close code 1008 is a permanent rejection, whether it arrived as a
        // clean close or as an error.
        if (closeCode == wsPolicyViolation) {
          throw _rejected(closeReason, refusal, failed);
        }

        if (failed != null) {
          final auth = _permanentAuthError(failed, opened);
          if (auth != null) throw auth;
          final safe = _redactFailure(failed);
          if (!_ws._reconnect) throw _transientError(safe, refusal);
          _log('warn',
              'connection to $_logUrl failed ($safe); reconnecting in $delay');
        } else if (closeCode == ws_status.normalClosure ||
            closeCode == ws_status.goingAway) {
          if (!_ws._reconnect) return;
          _log('info', 'connection to $_logUrl closed; reconnecting in $delay');
        } else {
          final error = _closedError(closeCode, closeReason, refusal);
          if (!_ws._reconnect) throw error;
          _log('warn',
              'connection to $_logUrl ${error.message}; reconnecting in $delay');
        }

        await _sleep(delay);
        delay = _ws._nextDelay(delay);
      }
    } catch (e, st) {
      if (!_stopped) _out.addError(e, st);
    } finally {
      _closeChannel();
      unawaited(_out.close());
    }
  }

  /// Sleep for [duration], or until [stop].
  Future<void> _sleep(Duration duration) {
    final elapsed = Completer<void>();
    final timer = Timer(duration, elapsed.complete);
    return _untilStopped(elapsed.future).whenComplete(timer.cancel);
  }

  /// Decode one frame, returning null when it isn't a JSON object.
  static Map<String, dynamic>? _decode(Object? message) {
    if (message is! String) return null;
    try {
      final decoded = jsonDecode(message);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// The response in [json], or null when its fields have the wrong types.
  static NewsdataResponse? _parse(Map<String, dynamic> json) {
    try {
      return NewsdataResponse.fromJson(json);
    } catch (_) {
      return null; // skip malformed frames, as for undecodable ones
    }
  }

  /// The auth error to throw if a failed handshake was a refusal, else null.
  ///
  /// The server itself never refuses the handshake (it accepts it, then
  /// closes with 1008, handled by the caller); this covers a proxy in front of
  /// it answering 401 or 403. Only the platform's own status report counts,
  /// so digits in the URL (the key, the registration_id) cannot be mistaken
  /// for one.
  NewsdataWebSocketAuthException? _permanentAuthError(
    Object failure,
    bool opened,
  ) {
    if (opened) return null; // the handshake succeeded; this drop is transient
    final status = _handshakeStatus(failure);
    if (status == 401 || status == 403) {
      return NewsdataWebSocketAuthException(
        'connection rejected',
        cause: _redactFailure(failure),
      );
    }
    return null;
  }

  /// The HTTP status a failed handshake was answered with, when the platform
  /// reports it: newer Dart VMs end the error with `HTTP status code: NNN`
  /// when it comes straight from `dart:io` (as with `IOWebSocketChannel`).
  /// Browsers never report it.
  static int? _handshakeStatus(Object failure) {
    final match = _statusPattern.firstMatch(failure.toString());
    return match == null ? null : int.parse(match[1]!);
  }

  static final _statusPattern = RegExp(r'HTTP status code: (\d{3})$');

  /// The exception for a 1008 close.
  static NewsdataWebSocketAuthException _rejected(
    String closeReason,
    _Refusal? refusal,
    Object? failure,
  ) {
    // The close reason is the server's bare error code.
    final reason = closeReason.isEmpty ? null : closeReason;
    return NewsdataWebSocketAuthException(
      refusal?.message ?? reason ?? 'connection rejected',
      cause: failure == null ? null : _redactFailure(failure),
      code: refusal?.code ?? reason,
      responseBody: refusal?.body,
    );
  }

  /// The exception for a close other than 1000, 1001 or 1008.
  static NewsdataWebSocketException _closedError(
    int? closeCode,
    String closeReason,
    _Refusal? refusal,
  ) {
    final reason = closeReason.isEmpty ? null : closeReason;
    final described = closeCode == null
        ? 'closed without a close code'
        : 'closed with code $closeCode${reason == null ? '' : ' ($reason)'}';
    return NewsdataWebSocketException(
      refusal?.message ?? described,
      code: refusal?.code ?? reason,
      responseBody: refusal?.body,
    );
  }

  /// Wrap a transient failure; used only when reconnect is disabled.
  static NewsdataWebSocketException _transientError(
    Object failure,
    _Refusal? refusal,
  ) =>
      NewsdataWebSocketException(
        refusal?.message ?? 'connection error: $failure',
        cause: failure,
        code: refusal?.code,
        responseBody: refusal?.body,
      );

  /// [failure] without the API key, which the platform's error text carries
  /// in the connection URL.
  static Object _redactFailure(Object failure) {
    if (failure is WebSocketChannelException) {
      final message = failure.message;
      if (message == null) return failure;
      final redacted = redactApiKey(message);
      return redacted == message
          ? failure
          : WebSocketChannelException(redacted);
    }
    return redactError(failure);
  }
}

/// The error response the server sends right before it closes a refused
/// connection: `{"status":"error","results":{"message":…,"code":…}}`.
class _Refusal {
  _Refusal(this.message, this.code, this.body);

  factory _Refusal.from(Map<String, dynamic> body) {
    final results = body['results'];
    String? message;
    String? code;
    if (results is String && results.isNotEmpty) {
      message = results;
    } else if (results is Map) {
      final m = results['message'];
      final c = results['code'];
      if (m is String && m.isNotEmpty) message = m;
      if (c is String && c.isNotEmpty) code = c;
    }
    return _Refusal(message, code, body);
  }

  final String? message;
  final String? code;
  final Map<String, dynamic> body;
}
