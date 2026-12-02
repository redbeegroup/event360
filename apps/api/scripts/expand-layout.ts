/**
 * Prints expandSeats and expandTables of a layout file as JSON ({ seats, tables }); the shared reference for the
 * portal and Dart copies.
 *
 *   npx ts-node --transpile-only scripts/expand-layout.ts src/modules/seating/__fixtures__/ballroom.json
 */
import { readFileSync } from 'fs';
import { expandSeats, expandTables, validateLayout } from '../src/modules/seating/layout';

const file = process.argv[2];
if (!file) {
  console.error('usage: expand-layout.ts <layout.json>');
  process.exit(1);
}
const r = validateLayout(JSON.parse(readFileSync(file, 'utf8')));
if (!r.ok) {
  console.error(r.problems.join('\n'));
  process.exit(1);
}
console.log(JSON.stringify({ seats: expandSeats(r.layout), tables: expandTables(r.layout) }, null, 1));
