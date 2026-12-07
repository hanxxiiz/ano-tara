import { test } from 'node:test';
import assert from 'node:assert/strict';
import { preprocessResearch } from './research.mjs';

test('deduplicates URLs, discards empty and unsafe results, and caps content', () => {
  const result = preprocessResearch([{ results: [
    { url: 'https://example.com/a#one', title: 'Place', content: '  a   long description ' },
    { url: 'https://example.com/a#two', content: 'duplicate' },
    { url: 'javascript:alert(1)', content: 'unsafe' },
    { url: 'https://example.com/empty', content: '  ' },
  ] }], { maxContent: 6 });
  assert.deepEqual(result, [{ title: 'Place', url: 'https://example.com/a', content: 'a long' }]);
});

test('bounds total retained text and result count', () => {
  const input = [{ results: Array.from({ length: 10 }, (_, i) => ({
    url: `https://example.com/${i}`, title: 'x', content: 'a'.repeat(100),
  })) }];
  const result = preprocessResearch(input, { maxResults: 2, maxCharacters: 60 });
  assert.ok(result.length <= 2);
  assert.ok(result.reduce((n, row) => n + row.title.length + row.url.length + row.content.length, 0) <= 60);
});
