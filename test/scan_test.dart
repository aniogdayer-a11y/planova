import 'dart:convert';
import 'dart:typed_data';
import 'package:auto_task_scheduler/models/task_model.dart';
import 'package:auto_task_scheduler/providers/planner_provider.dart';
import 'package:auto_task_scheduler/services/database_service.dart';
import 'package:auto_task_scheduler/services/gemini_service.dart';
import 'package:auto_task_scheduler/services/scan_service.dart';
import 'package:flutter_test/flutter_test.dart';

GeminiHttpResponse ok(Object body) =>
    GeminiHttpResponse(200, jsonEncode(body));

void main() {
  orderTests();
  test('scan sends the file and returns tasks with the start time', () async {
    late Uri sent;
    late Map<String, dynamic> payload;
    final service = ScanService(
      transport: (uri, headers, body) async {
        sent = uri;
        payload = jsonDecode(body) as Map<String, dynamic>;
        return ok({
          'start_time': '8:30 AM',
          'tasks': [
            {'title': 'Math', 'duration_minutes': 60},
            {'title': 'Lunch', 'duration_minutes': 0},
          ],
        });
      },
    );
    final result = await service.scan(
      Uint8List.fromList([1, 2, 3]),
      'application/pdf',
    );
    expect(sent.path, endsWith('extract'));
    expect(payload['mime_type'], 'application/pdf');
    expect(base64Decode(payload['data'] as String), [1, 2, 3]);
    expect(result.startTime, '8:30 AM');
    expect(result.tasks.map((t) => t.title), ['Math', 'Lunch']);
    expect(result.tasks.last.durationMinutes, 0);
  });

  test('scan rejects unsupported and oversized files before sending', () async {
    final service = ScanService(
      transport: (_, __, ___) async => fail('must not send'),
    );
    expect(
      () => service.scan(Uint8List(4), 'text/html'),
      throwsA(isA<GeminiException>()),
    );
    expect(
      () => service.scan(Uint8List(ScanService.maxBytes + 1), 'image/png'),
      throwsA(isA<GeminiException>()),
    );
  });

  test('scan reports the server message for failures', () async {
    final service = ScanService(
      transport: (_, __, ___) async =>
          GeminiHttpResponse(422, jsonEncode({'error': 'No tasks found.'})),
    );
    await expectLater(
      service.scan(Uint8List(4), 'image/png'),
      throwsA(
        isA<GeminiException>().having(
          (e) => e.message,
          'message',
          'No tasks found.',
        ),
      ),
    );
  });

  test('scanned tasks join the draft without duplicates', () async {
    final db = await DatabaseService.inMemory();
    final provider = PlannerProvider(database: db);
    await provider.ready;
    provider.preparePlanDraft();
    provider.addDraftTasks(['Math']);
    final added = provider.addScannedTasks(
      const ScanResult([
        ScannedTask('math', 30),
        ScannedTask('Physics', 45),
      ], '10:15 AM'),
    );
    expect(added, 1);
    expect(provider.draftTasks.map((TaskModel t) => t.title), [
      'Math',
      'Physics',
    ]);
    expect(provider.draftTasks.last.durationMinutes, 45);
    expect(provider.draftStartTime, '10:15 AM');
  });
}

void orderTests() {
  test('model output order never reshuffles the user\'s task order', () {
    final input = [
      TaskModel(title: 'A', durationMinutes: 0),
      TaskModel(title: 'B', durationMinutes: 0),
      TaskModel(title: 'C', durationMinutes: 0),
    ];
    final planned = GeminiService.parseTasks(
      jsonEncode({
        'tasks': [
          {'input_index': 2, 'duration_minutes': 20},
          {'input_index': 0, 'duration_minutes': 10},
          {'input_index': 1, 'duration_minutes': 15},
        ],
      }),
      input,
    );
    expect(planned.map((t) => t.title), ['A', 'B', 'C']);
    expect(planned.map((t) => t.durationMinutes), [10, 15, 20]);
  });
}
