import { parseExtracted } from './extract.ts'

const assert = (condition: boolean, message: string) => { if (!condition) throw new Error(message) }

Deno.test('extraction keeps unique usable tasks and a valid start time', () => {
  const result = parseExtracted(JSON.stringify({
    start_time: '9:30 am',
    tasks: [
      { title: '  Math  class ', duration_minutes: 90 },
      { title: 'math class', duration_minutes: 30 },
      { title: '', duration_minutes: 10 },
      { title: 'Lunch', duration_minutes: 9999 },
    ],
  }))
  assert(result.start_time === '9:30 AM', 'start time')
  assert(result.tasks.length === 2, 'two tasks')
  assert(result.tasks[0].title === 'Math class' && result.tasks[0].duration_minutes === 90, 'first task')
  assert(result.tasks[1].duration_minutes === 0, 'out-of-range duration becomes automatic')
})

Deno.test('extraction rejects an invalid start time', () => {
  assert(parseExtracted('{"start_time":"25:99","tasks":[]}').start_time === '', 'invalid start time')
})
