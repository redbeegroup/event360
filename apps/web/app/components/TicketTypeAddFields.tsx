'use client';

import { useState } from 'react';

/**
 * The fields of "Add ticket type". A type priced per table gets its number of tables from the tables assigned to it on
 * the Seats page, so its quota is not typed (a placeholder 1 is sent; the API replaces it). The checkbox is offered
 * only when the event's map has tables.
 */
export function TicketTypeAddFields({
  canPerTable,
  labels: L,
}: {
  canPerTable: boolean;
  labels: { nameEn: string; nameMy: string; price: string; quota: string; maxPerOrder: string; perTable: string; perTableHint: string; quotaFromTables: string };
}) {
  const [perTable, setPerTable] = useState(false);
  const table = canPerTable && perTable;
  return (
    <>
      <div className="grid">
        <div className="field"><label>{L.nameEn}</label><input name="name" required /></div>
        <div className="field"><label>{L.nameMy}</label><input name="nameMy" lang="my" /></div>
        <div className="field"><label>{L.price}</label><input name="priceMmk" type="number" min={0} step={100} defaultValue={0} required /></div>
        <div className="field">
          <label htmlFor="tt-quota">{L.quota}</label>
          {table ? (
            <>
              <input id="tt-quota" type="hidden" name="quota" value={1} />
              <p className="muted small" style={{ margin: 0 }} data-testid="quota-from-tables">{L.quotaFromTables}</p>
            </>
          ) : (
            <input id="tt-quota" name="quota" type="number" min={1} defaultValue={100} required />
          )}
        </div>
        <div className="field"><label>{L.maxPerOrder}</label><input name="maxPerOrder" type="number" min={1} max={50} defaultValue={4} required /></div>
      </div>
      {canPerTable && (
        <>
          <label className="check" htmlFor="pt-new"><input id="pt-new" type="checkbox" name="perTable" checked={perTable} onChange={(e) => setPerTable(e.target.checked)} /> {L.perTable}</label>
          <p className="muted small" style={{ marginTop: 0 }}>{L.perTableHint}</p>
        </>
      )}
    </>
  );
}
