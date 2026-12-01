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
  labels,
  okText,
}: {
  action: (state: FormState, fd: FormData) => Promise<FormState>;
  orgId: string;
  eventId: string;
  current: 'OPT_IN' | 'DEFAULT_LISTED';
  labels: CommunityModeLabels;
  okText: Record<string, string>;
}) {
  const [mode, setMode] = useState(current);
  const toDefault = mode === 'DEFAULT_LISTED' && current !== 'DEFAULT_LISTED';
  const toOptIn = mode === 'OPT_IN' && current === 'DEFAULT_LISTED';
  return (
    <ActionForm action={action} submitLabel={labels.save} variant="secondary" confirm={toDefault ? labels.confirmDefault : toOptIn ? labels.confirmOptIn : undefined} okText={okText}>
      <input type="hidden" name="orgId" value={orgId} />
      <input type="hidden" name="eventId" value={eventId} />
      <input type="hidden" name="currentMode" value={current} />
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
