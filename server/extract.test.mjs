import test from 'node:test';
import assert from 'node:assert/strict';
import { buildExtractRequest, parseExtracted } from './extract.mjs';

test('extraction keeps unique usable tasks and a valid start time', () => {
  const result = parseExtracted(JSON.stringify({
    start_time: '9:30 am',
    tasks: [
      {title: '  Math  class ', duration_minutes: 90},
      {title: 'math class', duration_minutes: 30},
      {title: '', duration_minutes: 10},
      {title: 'Lunch', duration_minutes: 9999},
    ],
  }));
  assert.equal(result.start_time, '9:30 AM');
  assert.deepEqual(result.tasks, [
    {title: 'Math class', duration_minutes: 90},
    {title: 'Lunch', duration_minutes: 0},
  ]);
});

test('extraction rejects invalid output and ignores a bad start time', () => {
  assert.throws(() => parseExtracted('{"nothing":true}'));
  assert.equal(parseExtracted('{"start_time":"25:99","tasks":[]}').start_time, '');
});

test('extract request accepts only supported files', () => {
  const request = buildExtractRequest({mime_type: 'application/pdf', data: 'AAAA'});
  assert.equal(request.contents[0].parts[0].inlineData.mimeType, 'application/pdf');
  assert.throws(() => buildExtractRequest({mime_type: 'text/html', data: 'AAAA'}));
  assert.throws(() => buildExtractRequest({mime_type: 'image/png', data: 'not base64!'}));
});
