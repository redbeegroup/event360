/**
 * A Myanmar mobile number no other test run uses: "097" and nine more digits, ten national digits in all (normalised
 * "+9597…", 14 characters). The users the suites created with random numbers have nine national digits, so these
 * never meet them; the digits are the process id, the time this module was loaded (tenths of a second) and a
 * counter, so suites running side by side and reruns get different numbers.
 */
const pid = String(process.pid % 1000).padStart(3, '0');
const start = Math.floor(Date.now() / 100);
let n = 0;

export function uniquePhone(): string {
  const tail = String((start + n++) % 1_000_000).padStart(6, '0');
  return `097${pid}${tail}`;
}
