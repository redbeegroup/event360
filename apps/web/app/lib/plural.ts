// "1 table" / "5 tables", "1 place" / "10 places": the label map holds a singular and a plural sentence (Myanmar has one form for both).
type Labels = Record<string, string>;
const fillN = (s: string, n: number) => s.replaceAll('{n}', String(n));
export const nTables = (n: number, L: Labels) => fillN(n === 1 ? L.tbNTable : L.tbNTables, n);
export const nPlaces = (n: number, L: Labels) => fillN(n === 1 ? L.tbNPlace : L.tbNPlaces, n);
