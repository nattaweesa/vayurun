import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'config.dart';

class VisionResult {
  final double? distanceKm;
  final String? originalValue;
  final String? error;

  const VisionResult({this.distanceKm, this.originalValue, this.error});

  bool get success => error == null && distanceKm != null;
}

class MinimaxVisionService {
  static String get activeProvider {
    final openAIApiKey = AppConfig.openAIApiKey.trim();
    return openAIApiKey.isNotEmpty ? 'OpenAI' : 'MiniMax';
  }

  /// Sends [imageFile] to MiniMax vision API and attempts to extract
  /// a running distance from the screenshot.
  static Future<VisionResult> extractDistance(File imageFile) async {
    final openAIApiKey = AppConfig.openAIApiKey.trim();
    if (openAIApiKey.isNotEmpty) {
      return _extractDistanceWithOpenAI(imageFile, openAIApiKey);
    }

    return _extractDistanceWithMiniMax(imageFile);
  }

  static Future<VisionResult> _extractDistanceWithOpenAI(
    File imageFile,
    String apiKey,
  ) async {
    final bytes = await imageFile.readAsBytes();
    final base64Image = base64Encode(bytes);

    final ext = imageFile.path.split('.').last.toLowerCase();
    final mime = (ext == 'png') ? 'image/png' : 'image/jpeg';

    final requestBody = {
      'model': AppConfig.openAIVisionModel,
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'text',
              'text': _distanceExtractionPrompt,
            },
            {
              'type': 'image_url',
              'image_url': {'url': 'data:$mime;base64,$base64Image'},
            },
          ],
        }
      ],
      'max_tokens': 150,
      'response_format': {'type': 'json_object'},
    };

    late http.Response response;
    try {
      response = await http
          .post(
            Uri.parse(AppConfig.openAIBaseUrl),
            headers: {
              'Authorization': 'Bearer $apiKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(seconds: 30));
    } on SocketException {
      return const VisionResult(error: 'ไม่มีอินเทอร์เน็ต');
    } catch (e) {
      return VisionResult(error: 'Network error: $e');
    }

    if (response.statusCode == 401) {
      return const VisionResult(
        error: 'OpenAI auth failed (401). Please verify openAIApiKey in lib/config.dart.',
      );
    }

    if (response.statusCode != 200) {
      return VisionResult(
        error: 'OpenAI API error ${response.statusCode}: ${response.body}',
      );
    }

    try {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final content = decoded['choices'][0]['message']['content'] as String? ?? '';
      return _parseContent(content);
    } catch (e) {
      return VisionResult(error: 'Parse error: $e\nRaw: ${response.body}');
    }
  }

  static Future<VisionResult> _extractDistanceWithMiniMax(File imageFile) async {
    final apiKey = AppConfig.minimaxApiKey.trim();
    if (apiKey.isEmpty) {
      return const VisionResult(
        error: 'MiniMax API key is missing in lib/config.dart',
      );
    }

    final bytes = await imageFile.readAsBytes();
    final base64Image = base64Encode(bytes);

    // Detect MIME type from file extension (jpeg / png)
    final ext = imageFile.path.split('.').last.toLowerCase();
    final mime = (ext == 'png') ? 'image/png' : 'image/jpeg';

    final requestBody = {
      'model': AppConfig.minimaxVisionModel,
      'messages': [
        {
          'role': 'user',
          'content': [
            {
              'type': 'image_url',
              'image_url': {'url': 'data:$mime;base64,$base64Image'},
            },
            {
              'type': 'text',
              'text': _distanceExtractionPrompt,
            },
          ],
        }
      ],
      'max_tokens': 150,
    };

    late http.Response response;
    try {
      response = await _postWithAuth(
        authHeader: 'Bearer $apiKey',
        requestBody: requestBody,
      );

      // MiniMax accounts/endpoints can expect different Authorization formats.
      // If Bearer is rejected with 401, retry once with raw key.
      if (response.statusCode == 401 && _looksLikeAuthHeaderIssue(response.body)) {
        response = await _postWithAuth(
          authHeader: apiKey,
          requestBody: requestBody,
        );
      }
    } on SocketException {
      return const VisionResult(error: 'ไม่มีอินเทอร์เน็ต');
    } catch (e) {
      return VisionResult(error: 'Network error: $e');
    }

    if (response.statusCode == 401) {
      return const VisionResult(
        error:
            'MiniMax auth failed (401). Please verify API Secret Key in lib/config.dart and ensure the key is active for this endpoint/model.',
      );
    }

    if (response.statusCode != 200) {
      return VisionResult(
        error: 'API error ${response.statusCode}: ${response.body}',
      );
    }

    try {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final content =
          decoded['choices'][0]['message']['content'] as String? ?? '';
      return _parseContent(content);
    } catch (e) {
      return VisionResult(error: 'Parse error: $e\nRaw: ${response.body}');
    }
  }

  static Future<http.Response> _postWithAuth({
    required String authHeader,
    required Map<String, dynamic> requestBody,
  }) {
    final groupId = AppConfig.minimaxGroupId.trim();
    final uri = _buildUri(groupId);

    final headers = <String, String>{
      'Authorization': authHeader,
      'Content-Type': 'application/json',
    };
    if (groupId.isNotEmpty) {
      headers['MM-Group-Id'] = groupId;
    }

    return http
        .post(
          uri,
          headers: headers,
          body: jsonEncode(requestBody),
        )
        .timeout(const Duration(seconds: 30));
  }

  static Uri _buildUri(String groupId) {
    final baseUri = Uri.parse(AppConfig.minimaxBaseUrl);
    if (groupId.isEmpty) return baseUri;

    final params = Map<String, String>.from(baseUri.queryParameters);
    // Support both common naming styles used by MiniMax docs/accounts.
    params.putIfAbsent('GroupId', () => groupId);
    params.putIfAbsent('group_id', () => groupId);
    return baseUri.replace(queryParameters: params);
  }

  static bool _looksLikeAuthHeaderIssue(String body) {
    final lower = body.toLowerCase();
    return lower.contains('authorization') ||
        lower.contains('api secret key') ||
        lower.contains('1004');
  }

  static const String _distanceExtractionPrompt =
      'Analyze this fitness or running app screenshot and extract '
      'the total running distance.\n\n'
      'Return ONLY a valid JSON object with this schema:\n'
      '{"distance_km": 5.42, "original_value": "5.42 km"}\n\n'
      'Rules:\n'
      '- If distance is in miles, convert to km (1 mile = 1.60934 km)\n'
      '- Round distance_km to 2 decimal places\n'
      '- If no running distance is visible, return '
      '{"distance_km": null, "original_value": null}';

  static VisionResult _parseContent(String content) {
    // Strip possible markdown code fences
    final clean = content
        .replaceAll('```json', '')
        .replaceAll('```', '')
        .trim();

    // Find the first { … } block
    final start = clean.indexOf('{');
    final end = clean.lastIndexOf('}');
    if (start == -1 || end == -1) {
      return VisionResult(error: 'Unexpected response:\n$content');
    }

    final jsonStr = clean.substring(start, end + 1);
    final Map<String, dynamic> json =
        jsonDecode(jsonStr) as Map<String, dynamic>;

    final rawKm = json['distance_km'];
    if (rawKm == null) {
      return const VisionResult(error: 'ไม่พบข้อมูลระยะทางในภาพ');
    }

    final km = (rawKm as num).toDouble();
    final original = json['original_value'] as String? ?? '$km km';
    return VisionResult(distanceKm: km, originalValue: original);
  }
}
