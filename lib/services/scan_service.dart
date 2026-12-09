import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import 'api_client.dart';
import 'gemini_service.dart';

class ScannedTask {
  final String title;
  final int durationMinutes;
  const ScannedTask(this.title, this.durationMinutes);
}

class ScanResult {
  final List<ScannedTask> tasks;
  final String? startTime;
  const ScanResult(this.tasks, this.startTime);
}

/// Reads a photo or PDF of a schedule and returns the tasks found in it.
class ScanService {
  static const maxBytes = 7 * 1024 * 1024;
  static const _mimeTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'pdf': 'application/pdf',
  };
  static const extensions = ['jpg', 'jpeg', 'png', 'webp', 'pdf'];

  final GeminiTransport _transport;
  ScanService({GeminiTransport? transport})
    : _transport = transport ?? _post;

  static Future<GeminiHttpResponse> _post(
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    final response = await ApiClient.shared.postRaw(uri, headers, body);
    return GeminiHttpResponse(response.statusCode, response.body);
  }

  static String? mimeTypeFor(String fileName) =>
      _mimeTypes[fileName.split('.').last.toLowerCase()];

  Future<ScanResult> scan(Uint8List bytes, String mimeType) async {
    if (!_mimeTypes.containsValue(mimeType)) {
      throw const GeminiException('Choose a JPG, PNG, WebP or PDF.');
    }
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const GeminiException('Choose a file under 7 MB.');
    }
    try {
      final response = await _transport(
        AppConfig.apiBase.resolve('extract'),
        {'Content-Type': 'application/json'},
        jsonEncode({'mime_type': mimeType, 'data': base64Encode(bytes)}),
      ).timeout(const Duration(seconds: 55));
      if (response.statusCode != 200) {
        String? message;
        try {
          final body = jsonDecode(response.body);
          if (body is Map && body['error'] is String) {
            message = body['error'] as String;
          }
        } catch (_) {}
        throw GeminiException(switch (response.statusCode) {
          401 || 403 => 'Sign in again to scan.',
          429 => 'Too many scans. Wait a moment.',
          _ => message ?? 'Could not read that file. Try again.',
        });
      }
      return parse(response.body);
    } on GeminiException {
      rethrow;
    } on TimeoutException {
      throw const GeminiException('Scanning took too long. Try again.');
    } on http.ClientException {
      throw const GeminiException('Cannot reach the server.');
    } catch (_) {
      throw const GeminiException('Could not read that file. Try again.');
    }
  }

  static ScanResult parse(String body) {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final tasks = <ScannedTask>[];
    for (final row in data['tasks'] as List) {
      final title = (row['title'] as String).trim();
      final duration = row['duration_minutes'] as int;
      if (title.isEmpty || title.length > 200) continue;
      tasks.add(ScannedTask(title, duration.clamp(0, 480)));
    }
    if (tasks.isEmpty) {
      throw const GeminiException('No tasks found. Try a clearer photo.');
    }
    final start = data['start_time'];
    return ScanResult(tasks, start is String && start.isNotEmpty ? start : null);
  }
}
