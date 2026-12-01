'use client';

import { useState } from 'react';
import type { FormState } from '../actions';
import { ActionForm } from './ActionForm';

export interface CommunityModeLabels {
  optIn: string;
  optInHint: string;
  byDefault: string;
  byDefaultHint: string;
  warnTitle: string;
  warn: string[];
  tick: string;
  save: string;
  confirmDefault: string;
  confirmOptIn: string;
  /** Only when `enabling`. */
  turnOn?: string;
  confirmOn?: string;
}

/**
 * The attendee-list mode. Choosing "Listed by default" opens a plain-language warning with a tick that must be set,
 * and a final confirm when saving; going back to opt-in asks first too (it hides everyone who was listed automatically).
 */
export function CommunityModeForm({
  action,
  orgId,
  eventId,
  current,
  enabling,
  labels,
  okText,
}: {
  action: (state: FormState, fd: FormData) => Promise<FormState>;
  orgId: string;
  eventId: string;
  /** The stored mode while community is on; opt-in when it is being switched on (a mode left over from before is never offered as the default). */
  current: 'OPT_IN' | 'DEFAULT_LISTED';
  /** True when this form switches community on: it sends the chosen mode with `enabled`. */
  enabling?: boolean;
  labels: CommunityModeLabels;
  okText: Record<string, string>;
}) {
  const [mode, setMode] = useState(current);
  const toDefault = mode === 'DEFAULT_LISTED' && (enabling || current !== 'DEFAULT_LISTED');
  const toOptIn = !enabling && mode === 'OPT_IN' && current === 'DEFAULT_LISTED';
  return (
    <ActionForm action={action} submitLabel={enabling ? (labels.turnOn ?? labels.save) : labels.save} variant="secondary" confirm={toDefault ? labels.confirmDefault : toOptIn ? labels.confirmOptIn : enabling ? labels.confirmOn : undefined} okText={okText}>
      <input type="hidden" name="orgId" value={orgId} />
      <input type="hidden" name="eventId" value={eventId} />
      {enabling && <input type="hidden" name="enabled" value="true" />}
      <label className="check" style={{ alignItems: 'flex-start' }}>
        <input type="radio" name="attendeeListMode" value="OPT_IN" checked={mode === 'OPT_IN'} onChange={() => setMode('OPT_IN')} />
        <span><strong>{labels.optIn}</strong><br /><span className="muted small">{labels.optInHint}</span></span>
      </label>
      <label className="check" style={{ alignItems: 'flex-start' }}>
        <input type="radio" name="attendeeListMode" value="DEFAULT_LISTED" checked={mode === 'DEFAULT_LISTED'} onChange={() => setMode('DEFAULT_LISTED')} />
        <span><strong>{labels.byDefault}</strong><br /><span className="muted small">{labels.byDefaultHint}</span></span>
      </label>
      {toDefault && (
        <div className="notice-warn" role="alert" data-testid="listed-warning">
          <h4>{labels.warnTitle}</h4>
          <ul className="fine-list">
            {labels.warn.map((w) => <li key={w}>{w}</li>)}
          </ul>
          <label className="check"><input type="checkbox" name="understood" required /> {labels.tick}</label>
        </div>
      )}
    </ActionForm>
  );
}
