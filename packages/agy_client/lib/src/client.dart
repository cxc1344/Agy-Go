import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models.dart';

class AgyClient {
  AgyClient({required this.baseUrl, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  Future<Map<String, Object?>> checkHealth() async {
    final res = await _http.get(Uri.parse('$baseUrl/agy-go/v1/health'));
    return jsonDecode(res.body) as Map<String, Object?>;
  }

  Future<Map<String, Object?>> reviewArtifact({
    required String artifactId,
    required ReviewDecision decision,
    String? comment,
  }) async {
    final res = await _http.post(
      Uri.parse('$baseUrl/agy-go/v1/artifacts/$artifactId/review'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'decision': decision.name,
        if (comment != null && comment.isNotEmpty) 'comment': comment,
      }),
    );
    return jsonDecode(res.body) as Map<String, Object?>;
  }
}
