'use client';

import { useState } from 'react';

/** "Close changes to shared places": off, or a number of hours before the start. Off is sent as nothing ticked. */
export function PlaceCutoffField({ hours, labels }: { hours: number | null; labels: { on: string; hours: string; hint: string } }) {
  const [on, setOn] = useState(hours !== null);
  return (
    <div className="field">
      <label className="check">
        <input type="checkbox" name="placeChangesClose" checked={on} onChange={(ev) => setOn(ev.target.checked)} /> {labels.on}
      </label>
      <label htmlFor="placeChangesCloseHours" className="muted">{labels.hours}</label>
      <input
        id="placeChangesCloseHours"
        name="placeChangesCloseHours"
        type="number"
        min={0}
        max={168}
        step={1}
        required={on}
        disabled={!on}
        defaultValue={hours ?? 24}
        style={{ maxWidth: 120 }}
      />
      <small className="muted" style={{ display: "block" }}>{labels.hint}</small>
    </div>
  );
}
