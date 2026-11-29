import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class AgyClientException implements Exception {
  const AgyClientException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  bool get isBusy => statusCode == 409;

  @override
  String toString() => message;
}

class AgyClient {
  AgyClient({required this.baseUrl, http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  Uri _uri(String path, [Map<String, String>? query]) => Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Future<Map<String, Object?>> _request(
    String method,
    String path, {
    Map<String, Object?>? body,
    Set<int> expected = const {200},
  }) async {
    final request = http.Request(method, _uri(path));
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final streamed = await _http.send(request).timeout(const Duration(seconds: 20));
    final response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(response.body);
    final json = Map<String, Object?>.from(decoded as Map);
    if (!expected.contains(response.statusCode)) {
      throw AgyClientException(response.statusCode, json['message'] as String? ?? 'Bridge request failed (${response.statusCode})');
    }
    return json;
  }

  Future<AgyHealth> checkHealth() async => AgyHealth.fromJson(await _request('GET', '/agy-go/v1/health'));

  Future<List<AgySession>> listSessions() async {
    final json = await _request('GET', '/agy-go/v1/sessions');
    return (json['sessions'] as List? ?? const [])
        .map((session) => AgySession.fromJson(Map<String, Object?>.from(session as Map)))
        .toList();
  }

  Future<AgySession> createSession({String title = ''}) async {
    final json = await _request('POST', '/agy-go/v1/sessions', body: {'title': title}, expected: {201});
    return AgySession.fromJson(Map<String, Object?>.from(json['session'] as Map));
  }

  Future<AgySessionSnapshot> sessionSnapshot(String id, {int after = 0, int limit = 1000}) =>
      sessionPage(id, after: after, limit: limit);

  Future<AgySessionSnapshot> sessionPage(String id, {int after = 0, int limit = 1000}) async {
    final request = http.Request('GET', _uri('/agy-go/v1/sessions/$id', {'after': '$after', 'limit': '$limit'}));
    final streamed = await _http.send(request).timeout(const Duration(seconds: 20));
    final response = await http.Response.fromStream(streamed);
    final json = Map<String, Object?>.from(jsonDecode(response.body) as Map);
    if (response.statusCode != 200) {
      throw AgyClientException(response.statusCode, json['message'] as String? ?? 'Unable to load session');
    }
    return AgySessionSnapshot.fromJson(json);
  }

  Future<AgyPromptAccepted> sendPrompt(String id, String text, {String clientRequestId = ''}) async {
    final json = await _request(
      'POST',
      '/agy-go/v1/sessions/$id/prompts',
      body: {'text': text, 'clientRequestId': clientRequestId},
      expected: {200, 202},
    );
    return AgyPromptAccepted.fromJson(json);
  }

  Future<void> cancelTurn(String id) => _request('POST', '/agy-go/v1/sessions/$id/cancel', body: const {});

  Stream<AgyBridgeEvent> followSession(String id, {int after = 0}) =>
      _follow('/agy-go/v1/sessions/$id/events', {'after': '$after'});

  Future<void> startLoginTerminal() => _request('POST', '/agy-go/v1/login-terminal/start', body: const {});

  Future<void> sendLoginInput(String data) => _request('POST', '/agy-go/v1/login-terminal/input', body: {'data': data});

  Future<void> stopLoginTerminal() => _request('POST', '/agy-go/v1/login-terminal/stop', body: const {});

  Stream<AgyBridgeEvent> followLoginTerminal() => _follow('/agy-go/v1/login-terminal/events');

  Stream<AgyBridgeEvent> _follow(String path, [Map<String, String>? query]) async* {
    final request = http.Request('GET', _uri(path, query));
    final response = await _http.send(request).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      final body = await response.stream.bytesToString();
      throw AgyClientException(response.statusCode, body);
    }
    var name = 'message';
    var data = '';
    await for (final line in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (data.isNotEmpty) {
          yield AgyBridgeEvent(name: name, data: Map<String, Object?>.from(jsonDecode(data) as Map));
        }
        name = 'message';
        data = '';
      } else if (line.startsWith('event:')) {
        name = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        data = data.isEmpty ? line.substring(5).trimLeft() : '$data\n${line.substring(5).trimLeft()}';
      }
    }
  }

  Future<Map<String, Object?>> reviewArtifact({
    required String artifactId,
    required ReviewDecision decision,
    String? comment,
  }) =>
      _request(
        'POST',
        '/agy-go/v1/artifacts/$artifactId/review',
        body: {
          'decision': decision.name,
          if (comment != null && comment.isNotEmpty) 'comment': comment,
        },
      );

  void close() => _http.close();
}
