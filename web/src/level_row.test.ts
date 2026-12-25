import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseLevelRow } from './level_row.ts';

const row = { level: 3, won: true, moves: 22, left: 5, attempt: 0, perks: false };

test('accepts what the game sends', () => {
  assert.deepEqual(parseLevelRow(row), row);
  assert.ok(parseLevelRow({ ...row, level: 31, won: false, left: 0, attempt: 4, perks: true }));
});

test('rejects anything else', () => {
  assert.equal(parseLevelRow(null), null);
  assert.equal(parseLevelRow([]), null);
  assert.equal(parseLevelRow({ ...row, id: 'x' }), null, 'extra key');
  const { perks: _, ...short } = row;
  assert.equal(parseLevelRow(short), null, 'missing key');
  assert.equal(parseLevelRow({ ...row, level: 0 }), null, 'no level 0');
  assert.equal(parseLevelRow({ ...row, level: 2.5 }), null, 'whole numbers');
  assert.equal(parseLevelRow({ ...row, left: 23 }), null, 'more left than given');
  assert.equal(parseLevelRow({ ...row, won: 1 }), null, 'won is a boolean');
});
