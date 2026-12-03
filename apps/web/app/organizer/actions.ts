'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import type { FormState } from '../actions';
import { api, ApiError } from '../lib/api';
import { cmFail, isHttpUrl, isUuid } from '../lib/community';
import { fmtMmk, fromLocalInput, t } from '../lib/i18n';

const err = (e: unknown): FormState => (e instanceof ApiError ? { error: e.message, problems: e.problems } : { error: (e as Error).message });
/** A textarea reaches the server with CRLF line endings; stored text has LF. Every text is sent with LF so the API's no-op detection holds. */
const nl = (s: string) => s.replace(/\r\n?/g, '\n');
const str = (fd: FormData, k: string) => {
  const v = fd.get(k);
  return typeof v === 'string' && v.trim() !== '' ? nl(v).trim() : undefined;
};

/** `?dryRun=1` in the form: ask the API whether this save would send the event to review, and write nothing. */
const isDry = (fd: FormData) => fd.get('dryRun') === '1';
const dryQ = (fd: FormData) => (isDry(fd) ? '?dryRun=1' : '');
/** A reply counts as a dry-run answer only when it says `dryRun: true`; without it the save really happened and is finished as one. */
const dryAnswer = (reReviewRequired: boolean): FormState => ({ ok: reReviewRequired ? 'wouldReview' : 'noReview' });
const hasNewFile = (fd: FormData) => [...fd.entries()].some(([k, v]) => k !== 'dryRun' && v instanceof File && v.size > 0);

async function uploadCover(fd: FormData): Promise<string | undefined> {
  const file = fd.get('cover');
  if (!(file instanceof File) || file.size === 0) return undefined;
  const body = new FormData();
  body.set('file', file, file.name);
  const r = await api<{ key: string }>('/media/images', { method: 'POST', body });
  return r.key;
}

const PRACTICAL = [
  'dressCode', 'dressCodeMy', 'languages', 'languagesMy', 'parking', 'parkingMy', 'accessibility', 'accessibilityMy',
  'whatToBring', 'whatToBringMy', 'terms', 'termsMy', 'refundPolicy', 'refundPolicyMy',
] as const;

function eventPayload(fd: FormData, coverImageKey?: string) {
  const venueName = str(fd, 'venueName');
  const age = str(fd, 'ageMin');
  const lat = str(fd, 'latitude');
  const lng = str(fd, 'longitude');
  return {
    categoryId: str(fd, 'categoryId'),
    title: str(fd, 'title'),
    titleMy: str(fd, 'titleMy'),
    summary: str(fd, 'summary'),
    summaryMy: str(fd, 'summaryMy'),
    description: str(fd, 'description'),
    descriptionMy: str(fd, 'descriptionMy'),
    format: str(fd, 'format'),
    visibility: str(fd, 'visibility'),
    startsAt: str(fd, 'startsAt') ? fromLocalInput(str(fd, 'startsAt')!) : undefined,
    endsAt: str(fd, 'endsAt') ? fromLocalInput(str(fd, 'endsAt')!) : undefined,
    ...(coverImageKey ? { coverImageKey } : {}),
    // Empty practical fields are sent as null-ish (omitted) so they can be cleared by saving blanks.
    ...Object.fromEntries(PRACTICAL.map((k) => [k, str(fd, k) ?? ''])),
    ...(age ? { ageMin: Number(age) } : {}),
    ...(fd.has('transferSettings')
      ? { transfersEnabled: fd.get('transfersEnabled') === 'on', transferCutoffHours: Number(str(fd, 'transferCutoffHours') ?? 2),
          placeChangesCloseHours: fd.get('placeChangesClose') === 'on' ? Number(str(fd, 'placeChangesCloseHours') ?? 24) : null }
      : {}),
    ...(venueName
      ? {
          venue: {
            name: venueName,
            nameMy: str(fd, 'venueNameMy'),
            address: str(fd, 'address'),
            city: str(fd, 'city') ?? 'Yangon',
            mapUrl: str(fd, 'mapUrl'),
            directions: str(fd, 'directions'),
            directionsMy: str(fd, 'directionsMy'),
            ...(lat && lng ? { latitude: Number(lat), longitude: Number(lng) } : {}),
          },
        }
      : {}),
  };
}

export async function createEventAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  let id: string;
  try {
    const cover = await uploadCover(fd);
    const e = await api<{ id: string }>(`/organizations/${orgId}/events`, { method: 'POST', json: eventPayload(fd, cover) });
    id = e.id;
  } catch (e) {
    return err(e);
  }
  redirect(`/organizer/${orgId}/events/${id}`);
}

/**
 * The details save sends only what the organizer changed: the API counts a reviewed field that is merely SENT as a change,
 * so an untouched form must not name them. Compared with the stored event, "" and nothing entered are the same.
 */
async function changedPayload(orgId: string, id: string, fd: FormData, coverImageKey?: string) {
  const stored = (await api<Record<string, unknown>>(`/organizations/${orgId}/events/${id}`)) as Record<string, unknown> & {
    category?: { id: string }; venue?: Record<string, unknown> | null; startsAt: string; endsAt: string;
  };
  const full = eventPayload(fd, coverImageKey) as Record<string, unknown> & { venue?: Record<string, unknown>; startsAt?: string; endsAt?: string };
  const blank = (v: unknown) => (v === null || v === undefined ? '' : nl(String(v)).trim());
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(full)) {
    if (v === undefined) continue;
    if (k === 'categoryId') { if (v !== stored.category?.id) out[k] = v; continue; }
    if (k === 'startsAt' || k === 'endsAt') {
      const before = new Date(String(stored[k])).getTime();
      const after = new Date(String(v)).getTime();
      // the form shows whole minutes: a stored time with seconds is not "changed" by saving it as shown
      if (Math.floor(before / 60000) !== Math.floor(after / 60000)) out[k] = v;
      continue;
    }
    if (k === 'venue') {
      const sv = stored.venue ?? {};
      const nv = v as Record<string, unknown>;
      if (!stored.venue || Object.keys(nv).some((f) => blank(nv[f]) !== blank(sv[f]))) out[k] = v;
      continue;
    }
    if (k === 'coverImageKey') { out[k] = v; continue; }
    if (k === 'transfersEnabled' || k === 'transferCutoffHours' || k === 'format' || k === 'visibility') {
      if (v !== stored[k]) out[k] = v;
      continue;
    }
    // off is null; an event that never had it has no key, so unticked and never set is not a change
    if (k === 'placeChangesCloseHours') { if (v !== (stored[k] ?? null)) out[k] = v; continue; }
    if (typeof v === 'number') { if (v !== stored[k]) out[k] = v; continue; }
    if (blank(v) !== blank(stored[k])) out[k] = v;
  }
  return out;
}

export async function updateEventAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    // A dry run never uploads: a new cover is a reviewed change by itself
    if (isDry(fd) && hasNewFile(fd)) return dryAnswer(true);
    const cover = isDry(fd) ? undefined : await uploadCover(fd);
    const r = await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(`/organizations/${orgId}/events/${id}${dryQ(fd)}`, {
      method: 'PATCH',
      json: await changedPayload(orgId, id, fd, cover),
    });
    if (isDry(fd) && r.dryRun === true) return dryAnswer(!!r.reReviewRequired);
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: r.reReviewRequired ? 'rereview' : 'saved' };
  } catch (e) {
    return err(e);
  }
}

export async function addTicketTypeAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    await api(`/organizations/${orgId}/events/${id}/ticket-types`, {
      method: 'POST',
      json: {
        name: str(fd, 'name'),
        nameMy: str(fd, 'nameMy'),
        priceMmk: Number(fd.get('priceMmk') ?? 0),
        quota: Number(fd.get('quota') ?? 0),
        maxPerOrder: Number(fd.get('maxPerOrder') ?? 10),
        ...(fd.get('perTable') === 'on' ? { unit: 'TABLE' } : {}),
      },
    });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

/** Switches a ticket type between "price per table" and the usual per-place price; the API refuses (UNIT_LOCKED) once it is in use. */
export async function setTicketTypeUnitAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    await api(`/organizations/${orgId}/events/${id}/ticket-types/${fd.get('ticketTypeId')}`, {
      method: 'PATCH',
      json: { unit: fd.get('perTable') === 'on' ? 'TABLE' : 'SEAT' },
    });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    if (e instanceof ApiError && e.body?.reasonCode === 'UNIT_LOCKED') return { error: 'unitLocked' };
    return err(e);
  }
}

export async function deleteTicketTypeAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    await api(`/organizations/${orgId}/events/${id}/ticket-types/${fd.get('ticketTypeId')}`, { method: 'DELETE' });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return {};
  } catch (e) {
    return err(e);
  }
}

export async function submitEventAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    await api(`/organizations/${orgId}/events/${id}/submit`, { method: 'POST' });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

export async function cancelEventAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    await api(`/organizations/${orgId}/events/${id}/cancel`, { method: 'POST' });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

export async function inviteTeamAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  try {
    const r = await api<{ inviteUrl: string }>(`/organizations/${orgId}/invitations`, {
      method: 'POST',
      json: { email: fd.get('email'), role: fd.get('role') },
    });
    revalidatePath(`/organizer/${orgId}`);
    return { data: { inviteUrl: r.inviteUrl } };
  } catch (e) {
    return err(e);
  }
}

const SESSION_EXTRAS = ['kind', 'kindMy', 'dressCode', 'dressCodeMy', 'doorsAt', 'note', 'noteMy'] as const;
const ids = (v: unknown): string[] => (typeof v === 'string' ? v.split(',').map((x) => x.trim()).filter(Boolean) : []);

/** Saves one of the replace-all lists: sessions | performers | media | faqs. Uploads any attached images first. */
export async function saveListAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  const kind = String(fd.get('kind'));
  if (!['sessions', 'performers', 'media', 'faqs'].includes(kind)) return { error: 'bad kind' };
  try {
    // A dry run never uploads: a new image changes the line-up or gallery, which is reviewed
    if (isDry(fd) && hasNewFile(fd)) return dryAnswer(true);
    const rows = JSON.parse(String(fd.get('items') ?? '[]')) as Record<string, string>[];
    const items: Record<string, unknown>[] = [];
    for (const [i, row] of rows.entries()) {
      const item: Record<string, unknown> = {};
      for (const [k, v] of Object.entries(row)) if (typeof v === 'string' && v.trim() !== '') item[k] = nl(v).trim();
      // Image fields: a newly chosen file replaces the stored key
      for (const field of ['photoKey', 'key']) {
        const file = fd.get(`file_${i}_${field}`);
        if (file instanceof File && file.size > 0 && !isDry(fd)) {
          const body = new FormData();
          body.set('file', file, file.name);
          item[field] = (await api<{ key: string }>('/media/images', { method: 'POST', body })).key;
        }
      }
      if (kind === 'sessions') {
        if (!item.title || !item.startsAt || !item.endsAt) continue;
        item.startsAt = fromLocalInput(String(item.startsAt));
        item.endsAt = fromLocalInput(String(item.endsAt));
        if (fd.get('guide') === '1') {
          // Conference guide extras. A missing key means "keep" in the API, so an emptied field is sent as null.
          for (const k of SESSION_EXTRAS) {
            const v = typeof row[k] === 'string' ? nl(row[k]).trim() : '';
            item[k] = v === '' ? null : k === 'doorsAt' ? fromLocalInput(v) : v;
          }
          item.groupIds = ids(row.groupIds);
          item.performerIds = ids(row.performerIds);
        }
      }
      if (kind === 'performers' && !item.name) continue;
      if (kind === 'media' && !item.key) continue;
      if (kind === 'faqs' && (!item.question || !item.answer)) continue;
      items.push(item);
    }
    const r = await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(`/organizations/${orgId}/events/${id}/${kind}${dryQ(fd)}`, { method: 'PUT', json: { items } });
    if (isDry(fd) && r.dryRun === true) return dryAnswer(!!r.reReviewRequired);
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: r.reReviewRequired ? 'rereview' : 'saved' };
  } catch (e) {
    return err(e);
  }
}

// ───────────── Conference guide ─────────────

const guideUrl = (fd: FormData, path: string) => `/organizations/${String(fd.get('orgId'))}/events/${String(fd.get('eventId'))}/${path}`;
const guideDone = (fd: FormData, r: { reReviewRequired?: boolean; dryRun?: boolean }): FormState => {
  if (isDry(fd) && r.dryRun === true) return dryAnswer(!!r.reReviewRequired);
  revalidatePath(`/organizer/${String(fd.get('orgId'))}/events/${String(fd.get('eventId'))}`);
  return { ok: r.reReviewRequired ? 'rereview' : 'saved' };
};
const text = (v: unknown) => (typeof v === 'string' ? nl(v).trim() : '');
const parseItems = (fd: FormData) => JSON.parse(String(fd.get('items') ?? '[]')) as Record<string, unknown>[];

export async function setConferenceGuideAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    return guideDone(fd, await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(guideUrl(fd, 'conference-guide'), { method: 'PUT', json: { enabled: fd.get('enabled') === 'true' } }));
  } catch (e) {
    return err(e);
  }
}

export async function saveGroupsAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    const items = parseItems(fd)
      .filter((g) => text(g.name) !== '')
      .map((g) => ({
        ...(text(g.id) ? { id: text(g.id) } : {}),
        name: text(g.name),
        ...(text(g.nameMy) ? { nameMy: text(g.nameMy) } : {}),
        ...(text(g.color) ? { color: text(g.color) } : {}),
        ticketTypeIds: Array.isArray(g.ticketTypeIds) ? g.ticketTypeIds : [],
      }));
    return guideDone(fd, await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(guideUrl(fd, 'groups') + dryQ(fd), { method: 'PUT', json: { items } }));
  } catch (e) {
    return err(e);
  }
}

/** One introduction per event day; a day left without text has no introduction. */
export async function saveDayNotesAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    const days = JSON.parse(String(fd.get('days') ?? '[]')) as string[];
    const outside = JSON.parse(String(fd.get('outside') ?? '[]')) as string[];
    if (outside.length && fd.get('removeOutside') !== 'on') return { error: 'outsideNotConfirmed' };
    for (const day of days) {
      if (!text(fd.get(`body_${day}`)) && (text(fd.get(`title_${day}`)) || text(fd.get(`titleMy_${day}`)) || text(fd.get(`bodyMy_${day}`)))) return { error: 'needsText' };
    }
    const items = days.flatMap((day) => {
      const body = text(fd.get(`body_${day}`));
      if (!body) return [];
      const title = text(fd.get(`title_${day}`));
      const titleMy = text(fd.get(`titleMy_${day}`));
      const bodyMy = text(fd.get(`bodyMy_${day}`));
      return [{ day, body, ...(title ? { title } : {}), ...(titleMy ? { titleMy } : {}), ...(bodyMy ? { bodyMy } : {}) }];
    });
    return guideDone(fd, await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(guideUrl(fd, 'day-notes') + dryQ(fd), { method: 'PUT', json: { items } }));
  } catch (e) {
    return err(e);
  }
}

export async function saveInfoCardsAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    const rows = parseItems(fd).filter((c) => text(c.title) !== '');
    for (const c of rows) {
      for (const p of Array.isArray(c.phones) ? (c.phones as Record<string, unknown>[]) : []) {
        if (text(p.number) !== '' && text(p.label) === '') return { error: 'phoneNeedsLabel' };
      }
    }
    const items = rows
      .map((c) => {
        const kind = c.kind === 'EMERGENCY' || c.kind === 'CONTACT' ? c.kind : 'CARD';
        const phones = (Array.isArray(c.phones) ? (c.phones as Record<string, unknown>[]) : [])
          .filter((p) => text(p.number) !== '' || text(p.label) !== '')
          .map((p) => ({ label: text(p.label), ...(text(p.labelMy) ? { labelMy: text(p.labelMy) } : {}), number: text(p.number) }));
        return {
          ...(text(c.id) ? { id: text(c.id) } : {}),
          kind,
          icon: text(c.icon) || 'info',
          title: text(c.title),
          ...(text(c.titleMy) ? { titleMy: text(c.titleMy) } : {}),
          ...(text(c.body) ? { body: text(c.body) } : {}),
          ...(text(c.bodyMy) ? { bodyMy: text(c.bodyMy) } : {}),
          phones,
          isPublic: kind !== 'CONTACT' && c.isPublic === true,
        };
      });
    return guideDone(fd, await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(guideUrl(fd, 'info-cards') + dryQ(fd), { method: 'PUT', json: { items } }));
  } catch (e) {
    return err(e);
  }
}

// ───────────── Event community ─────────────

/** Both ids must be UUIDs before they go into any URL; anything else is "not found". */
const eventIds = (fd: FormData): [string, string] => {
  const o = fd.get('orgId');
  const e = fd.get('eventId');
  if (!isUuid(o) || !isUuid(e)) throw new ApiError(404, null);
  return [o, e];
};
const eventPath = (fd: FormData) => `/organizer/${eventIds(fd)[0]}/events/${eventIds(fd)[1]}`;
const communityUrl = (fd: FormData, path: string) => `/organizations/${eventIds(fd)[0]}/events/${eventIds(fd)[1]}/${path}`;

/**
 * One call for every community setting: the switch, the attendee-list mode, needs and leads, and whether companies are
 * public. Only what the form carries is sent, so each small form changes only its own setting.
 */
export async function setCommunityAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    const tr = await t();
    const body: Record<string, unknown> = {};
    const enabled = fd.get('enabled');
    if (enabled === 'true' || enabled === 'false') body.enabled = enabled === 'true';
    const mode = fd.get('attendeeListMode');
    if (mode === 'OPT_IN' || mode === 'DEFAULT_LISTED') {
      // Listing by default needs the organizer's tick unless the STORED setting already is "on and listed by default".
      // The stored setting is read here, not taken from the form: a stale tab must not skip the warning.
      if (mode === 'DEFAULT_LISTED' && fd.get('understood') !== 'on') {
        const stored = await api<{ community?: boolean; attendeeListMode?: string }>(`/organizations/${eventIds(fd)[0]}/events/${eventIds(fd)[1]}`);
        if (!(stored.community && stored.attendeeListMode === 'DEFAULT_LISTED')) return { error: tr.cmWarnTickNeeded };
      }
      body.attendeeListMode = mode;
    }
    // Switching on always names the mode, so a mode left over from before never comes back unasked
    if (body.enabled === true && body.attendeeListMode === undefined) body.attendeeListMode = 'OPT_IN';
    if (fd.has('needsLeadsSet')) body.needsLeads = fd.get('needsLeads') === 'on';
    if (fd.has('companiesPublicSet')) body.companiesPublic = fd.get('companiesPublic') === 'on';
    if (Object.keys(body).length === 0) return { error: tr.cmErrInvalid };
    const r = await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(communityUrl(fd, 'community'), { method: 'PUT', json: body });
    revalidatePath(eventPath(fd));
    return { ok: r.reReviewRequired ? 'rereview' : 'saved' };
  } catch (e) {
    return cmFail(e);
  }
}

const COMPANY_TEXT = ['name', 'nameMy', 'label', 'labelMy', 'website', 'description', 'descriptionMy'] as const;
const COMPANY_MAX: Record<string, number> = { name: 120, nameMy: 120, label: 40, labelMy: 40, website: 200, description: 2000, descriptionMy: 2000 };

/**
 * Saves the whole company list. Fields are checked here first, in the portal's language. A field the organizer emptied is
 * sent as null, because a missing key would keep the old value. A newly chosen logo replaces the stored key.
 */
export async function saveCompaniesAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    const tr = await t();
    eventIds(fd);
    const rows = parseItems(fd);
    const problems: string[] = [];
    const items: Record<string, unknown>[] = [];
    for (const [i, row] of rows.entries()) {
      const file = fd.get(`file_${i}_logoKey`);
      const hasFile = file instanceof File && file.size > 0;
      // An untouched blank row is skipped; a row that already has an id never is (skipping it would delete the company)
      if (!isUuid(text(row.id)) && !COMPANY_TEXT.some((k) => text(row[k]) !== '') && !hasFile && text(row.logoKey) === '') continue;
      const who = text(row.name) || `#${i + 1}`;
      if (text(row.name) === '') {
        problems.push(tr.cmCoNeedsName(who));
        continue;
      }
      if (COMPANY_TEXT.some((k) => text(row[k]).length > COMPANY_MAX[k])) problems.push(tr.cmCoTooLong(who));
      if (text(row.website) !== '' && !isHttpUrl(text(row.website))) problems.push(tr.cmCoWebsiteBad(who));
      const groupIds = ids(row.groupIds);
      if (groupIds.length > 20) problems.push(tr.cmCoTooManyGroups(who));
      if (groupIds.some((g) => !isUuid(g))) problems.push(tr.cmErrInvalid);
      items.push({
        ...(isUuid(text(row.id)) ? { id: text(row.id) } : {}),
        name: text(row.name),
        ...Object.fromEntries(COMPANY_TEXT.filter((k) => k !== 'name').map((k) => [k, text(row[k]) === '' ? null : text(row[k])])),
        logoKey: text(row.logoKey) === '' ? null : text(row.logoKey),
        groupIds,
        _file: hasFile ? i : undefined,
      });
    }
    if (problems.length) return { problems };
    if (items.length > 200) return { error: tr.cmCompaniesFull };
    if (isDry(fd) && hasNewFile(fd)) {
      // No upload for a question: a new logo changes the public companies exactly when they are public
      const stored = await api<{ companiesPublic?: boolean }>(`/organizations/${eventIds(fd)[0]}/events/${eventIds(fd)[1]}`);
      return dryAnswer(!!stored.companiesPublic);
    }
    for (const item of items) {
      const at = item._file;
      delete item._file;
      if (typeof at === 'number') {
        const body = new FormData();
        const file = fd.get(`file_${at}_logoKey`) as File;
        body.set('file', file, file.name);
        item.logoKey = (await api<{ key: string }>('/media/images', { method: 'POST', body })).key;
      }
    }
    const r = await api<{ reReviewRequired?: boolean; dryRun?: boolean }>(communityUrl(fd, 'companies') + dryQ(fd), { method: 'PUT', json: { items } });
    if (isDry(fd) && r.dryRun === true) return dryAnswer(!!r.reReviewRequired);
    revalidatePath(eventPath(fd));
    return { ok: r.reReviewRequired ? 'rereview' : 'saved' };
  } catch (e) {
    return cmFail(e);
  }
}

/** Remove / Restore answer with only { userId, state, source }: the page is re-fetched, never patched from the answer. */
async function moderate(fd: FormData, op: 'remove' | 'restore'): Promise<FormState> {
  let done = false;
  try {
    const userId = fd.get('userId');
    if (!isUuid(userId)) return await cmFail(new ApiError(404, null));
    await api(communityUrl(fd, `community/attendees/${userId}/${op}`), { method: 'POST' });
    revalidatePath(eventPath(fd));
    // A restored person is not on the list any more (they are hidden until they join), so the panel they were opened in
    // goes away: show the result on the page instead of in the form.
    if (op === 'restore') done = true;
    else return { ok: 'saved' };
  } catch (e) {
    if (op === 'remove' && e instanceof ApiError && e.status === 404) {
      revalidatePath(eventPath(fd)); // the person left the list meanwhile: show the page as it is now
      return { error: (await t()).cmErrGone };
    }
    return cmFail(e);
  }
  if (done) redirect(`${eventPath(fd)}?community=people&done=restored#community-view`);
  return { ok: 'saved' };
}

/**
 * One page of the attendee list for the search box. The typed name or company travels only in this action call, never in
 * the page's URL. `cursor` is the opaque one the API gave for the page before.
 */
export async function searchPeopleAction(orgId: string, eventId: string, q: string, state: string, cursor: string | null): Promise<
  { items: import('../lib/types').StaffPersonDto[]; nextCursor: string | null } | { error: string }
> {
  try {
    if (!isUuid(orgId) || !isUuid(eventId)) throw new ApiError(404, null);
    const sp = new URLSearchParams();
    if (q.trim()) sp.set('q', q.trim().slice(0, 60));
    if (state === 'LISTED' || state === 'REMOVED') sp.set('state', state);
    if (cursor) sp.set('cursor', cursor.slice(0, 400));
    return await api(`/organizations/${orgId}/events/${eventId}/community/attendees${sp.size ? `?${sp}` : ''}`);
  } catch (e) {
    return { error: (await cmFail(e)).error ?? '' };
  }
}

export async function removeAttendeeAction(_: FormState, fd: FormData): Promise<FormState> {
  return moderate(fd, 'remove');
}

export async function restoreAttendeeAction(_: FormState, fd: FormData): Promise<FormState> {
  return moderate(fd, 'restore');
}

export async function removePostAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    const postId = fd.get('postId');
    if (!isUuid(postId)) return await cmFail(new ApiError(404, null));
    await api(communityUrl(fd, `community/posts/${postId}/remove`), { method: 'POST' });
    revalidatePath(eventPath(fd));
  } catch (e) {
    return cmFail(e);
  }
  // The removed post's panel goes away with the re-fetch, so the result is shown on the page
  redirect(`${eventPath(fd)}?community=posts&done=post-removed#community-view`);
}

export async function setTicketGroupsAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    const groupIds = fd.getAll('groupIds').map(String);
    await api(guideUrl(fd, `tickets/${String(fd.get('ticketId'))}/groups`), { method: 'PUT', json: { groupIds } });
    revalidatePath(`/organizer/${String(fd.get('orgId'))}/events/${String(fd.get('eventId'))}`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

export async function resetTicketGroupsAction(_: FormState, fd: FormData): Promise<FormState> {
  try {
    await api(guideUrl(fd, `tickets/${String(fd.get('ticketId'))}/groups`), { method: 'DELETE' });
    revalidatePath(`/organizer/${String(fd.get('orgId'))}/events/${String(fd.get('eventId'))}`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

export async function saveProfileAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  try {
    let logoKey: string | undefined;
    const file = fd.get('logo');
    if (file instanceof File && file.size > 0) {
      const body = new FormData();
      body.set('file', file, file.name);
      logoKey = (await api<{ key: string }>('/media/images', { method: 'POST', body })).key;
    }
    await api(`/organizations/${orgId}/profile`, {
      method: 'PATCH',
      json: {
        description: str(fd, 'description') ?? '',
        descriptionMy: str(fd, 'descriptionMy') ?? '',
        website: str(fd, 'website'),
        facebookUrl: str(fd, 'facebookUrl'),
        contactEmail: str(fd, 'contactEmail') ?? '',
        contactPhone: str(fd, 'contactPhone') ?? '',
        showContact: fd.get('showContact') === 'on',
        ...(logoKey ? { logoKey } : {}),
      },
    });
    revalidatePath(`/organizer/${orgId}/profile`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

// ───────────── Check-in (crew) ─────────────

export interface AttendanceStats {
  registered: number;
  checkedIn: number;
  byTicketType: { id: string; name: string; nameMy: string | null; registered: number; checkedIn: number }[];
  byGate: { gate: string | null; checkedIn: number }[];
  recent: {
    id: string;
    at: string;
    gate: string | null;
    method: 'QR' | 'MANUAL';
    offline: boolean;
    duplicate: boolean;
    undone: boolean;
    by: string | null;
    ticket: { code: string; holderName: string; ticketType: { name: string; nameMy: string | null } };
  }[];
}

/** Polled by the live attendance panel. */
export async function attendanceAction(orgId: string, eventId: string): Promise<AttendanceStats | null> {
  try {
    return await api<AttendanceStats>(`/organizations/${orgId}/events/${eventId}/attendance`);
  } catch {
    return null;
  }
}

export async function createCrewCodeAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    const gate = String(fd.get('gate') ?? '').trim();
    const r = await api<{ code: string; label: string; gate: string | null; expiresAt: string; redeemUri: string }>(
      `/organizations/${orgId}/events/${id}/crew-codes`,
      { method: 'POST', json: { label: String(fd.get('label') ?? '').trim(), ...(gate ? { gate } : {}) } },
    );
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { data: { code: r.code, label: r.label, gate: r.gate ?? '', expiresAt: r.expiresAt, redeemUri: r.redeemUri } };
  } catch (e) {
    return err(e);
  }
}

export async function revokeCrewCodeAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    await api(`/organizations/${orgId}/events/${id}/crew-codes/${fd.get('codeId')}`, { method: 'DELETE' });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'revoked' };
  } catch (e) {
    return err(e);
  }
}

// ───────────── Live & recordings ─────────────

export interface StreamingOverview {
  maxLiveChannels: number;
  pipelineReady: boolean;
  sessions: {
    id: string;
    title: string;
    titleMy: string | null;
    startsAt: string;
    endsAt: string;
    channel: null | {
      id: string;
      status: 'IDLE' | 'LIVE' | 'ENDED';
      recordingEnabled: boolean;
      startedAt: string | null;
      endedAt: string | null;
      viewers: number;
      peakViewers: number;
      obsServer: string;
      obsStreamKey: string;
      srtUrl: string | null;
    };
  }[];
  recordings: {
    id: string;
    title: string;
    titleMy: string | null;
    sessionId: string | null;
    source: 'LIVE' | 'UPLOAD';
    status: 'UPLOADING' | 'PROCESSING' | 'READY' | 'FAILED';
    error: string | null;
    durationSec: number | null;
    published: boolean;
    availableUntil: string | null;
    createdAt: string;
  }[];
}

export type StreamKeys = { obsServer: string; obsStreamKey: string; srtUrl: string | null };
type Res<T> = { ok: true; data: T } | { ok: false; error: string };
const wrap = async <T>(f: () => Promise<T>): Promise<Res<T>> => {
  try {
    return { ok: true, data: await f() };
  } catch (e) {
    return { ok: false, error: (e as Error).message };
  }
};
const base = (orgId: string, eventId: string) => `/organizations/${orgId}/events/${eventId}/streaming`;

export async function streamingOverviewAction(orgId: string, eventId: string) {
  return wrap(() => api<StreamingOverview>(base(orgId, eventId)));
}
export async function createChannelAction(orgId: string, eventId: string, sessionId: string) {
  return wrap(() => api<StreamKeys>(`${base(orgId, eventId)}/sessions/${sessionId}/channel`, { method: 'POST' }));
}
export async function rotateKeyAction(orgId: string, eventId: string, channelId: string) {
  return wrap(() => api<StreamKeys>(`${base(orgId, eventId)}/channels/${channelId}/rotate-key`, { method: 'POST' }));
}
export async function setRecordingAction(orgId: string, eventId: string, channelId: string, recordingEnabled: boolean) {
  return wrap(() => api(`${base(orgId, eventId)}/channels/${channelId}`, { method: 'PATCH', json: { recordingEnabled } }));
}
export async function stopChannelAction(orgId: string, eventId: string, channelId: string) {
  return wrap(() => api(`${base(orgId, eventId)}/channels/${channelId}/stop`, { method: 'POST' }));
}
export async function deleteChannelAction(orgId: string, eventId: string, channelId: string) {
  return wrap(() => api(`${base(orgId, eventId)}/channels/${channelId}`, { method: 'DELETE' }));
}
export async function updateRecordingAction(
  orgId: string,
  eventId: string,
  assetId: string,
  data: { published?: boolean; availableUntil?: string | null; title?: string; titleMy?: string },
) {
  return wrap(() => api(`${base(orgId, eventId)}/recordings/${assetId}`, { method: 'PATCH', json: data }));
}
export async function deleteRecordingAction(orgId: string, eventId: string, assetId: string) {
  return wrap(() => api(`${base(orgId, eventId)}/recordings/${assetId}`, { method: 'DELETE' }));
}
export async function createUploadAction(
  orgId: string,
  eventId: string,
  data: { title: string; titleMy?: string; sessionId?: string; fileName: string; size: number; contentType: string },
) {
  return wrap(() => api<{ assetId: string; partSize: number; parts: { partNumber: number; url: string }[] }>(`${base(orgId, eventId)}/uploads`, { method: 'POST', json: data }));
}
export async function completeUploadAction(orgId: string, eventId: string, assetId: string, parts: { partNumber: number; etag: string }[]) {
  return wrap(() => api(`${base(orgId, eventId)}/uploads/${assetId}/complete`, { method: 'POST', json: { parts } }));
}
/** Organizer preview: staff are entitled to watch their own streams. */
export async function previewTokenAction(kind: 'live' | 'vod', id: string) {
  return wrap(() => api<{ url: string; sessionId: string; watermark: string }>(`/watch/${kind}/${id}/token`, { method: 'POST' }));
}

export async function sendAnnouncementAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  const s = (k: string) => String(fd.get(k) ?? '').trim();
  try {
    const r = await api<{ recipients: number }>(`/organizations/${orgId}/events/${id}/announcements`, {
      method: 'POST',
      json: { title: s('title'), body: s('body'), ...(s('titleMy') ? { titleMy: s('titleMy') } : {}), ...(s('bodyMy') ? { bodyMy: s('bodyMy') } : {}) },
    });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'announced', data: { recipients: String(r.recipients) } };
  } catch (e) {
    return err(e);
  }
}

export async function createPromoAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  const s = (k: string) => String(fd.get(k) ?? '').trim();
  try {
    const types = fd.getAll('ticketTypeIds').map(String).filter(Boolean);
    await api(`/organizations/${orgId}/events/${id}/promo-codes`, {
      method: 'POST',
      json: {
        code: s('code'),
        kind: s('kind'),
        value: Number(s('value')),
        ...(s('maxUses') ? { maxUses: Number(s('maxUses')) } : {}),
        ...(s('startsAt') ? { startsAt: fromLocalInput(s('startsAt')) } : {}),
        ...(s('endsAt') ? { endsAt: fromLocalInput(s('endsAt')) } : {}),
        ...(types.length ? { ticketTypeIds: types } : {}),
      },
    });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

export async function togglePromoAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    const promoId = String(fd.get('promoId'));
    if (fd.get('op') === 'delete') await api(`/organizations/${orgId}/events/${id}/promo-codes/${promoId}`, { method: 'DELETE' });
    else await api(`/organizations/${orgId}/events/${id}/promo-codes/${promoId}`, { method: 'PATCH', json: { isActive: fd.get('op') === 'on' } });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    return err(e);
  }
}

/** Timed prices of one ticket type. The API replaces the whole list, so steps already in effect are sent back as stored. */
export async function setPriceStepsAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  const ttId = String(fd.get('ticketTypeId'));
  try {
    const rows = JSON.parse(String(fd.get('items') ?? '[]')) as Record<string, string>[];
    const ev = await api<{ ticketTypes: { id: string; priceSteps?: { startsAt: string; priceMmk: number }[] }[] }>(`/organizations/${orgId}/events/${id}`);
    const now = Date.now();
    const keep = (ev.ticketTypes.find((x) => x.id === ttId)?.priceSteps ?? []).filter((x) => new Date(x.startsAt).getTime() <= now);
    const steps = keep.map((x) => ({ startsAt: x.startsAt, priceMmk: x.priceMmk }));
    for (const r of rows) {
      const at = String(r.startsAt ?? '').trim();
      const price = String(r.priceMmk ?? '').trim();
      if (!at && !price) continue;
      if (!at || !price || !Number.isInteger(Number(price)) || Number(price) <= 0) return { error: 'badStep' };
      let iso: string;
      try {
        iso = fromLocalInput(at);
      } catch {
        return { error: 'badStep' }; // not a valid date
      }
      const inEffect = steps.some((x) => new Date(x.startsAt).getTime() === new Date(iso).getTime());
      if (!inEffect && new Date(iso).getTime() <= now) return { error: 'badStep' }; // steps can only start in the future
      if (steps.some((x) => new Date(x.startsAt).getTime() === new Date(iso).getTime())) continue; // came into effect while editing
      steps.push({ startsAt: iso, priceMmk: Number(price) });
    }
    await api(`/organizations/${orgId}/events/${id}/ticket-types/${ttId}/price-steps`, { method: 'PUT', json: { steps } });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    if (e instanceof ApiError && e.status === 409) return { error: 'conflict' };
    // The API's English text never reaches the user: a rejected step list reads as the bilingual "bad step" message
    if (e instanceof ApiError && e.status === 400) return { error: 'badStep' };
    return err(e);
  }
}

/** Group discount tiers of an event (replaces all tiers). Percent is entered as a number, sent as basis points. */
export async function setGroupDiscountsAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const id = String(fd.get('eventId'));
  try {
    const rows = JSON.parse(String(fd.get('items') ?? '[]')) as Record<string, string>[];
    const tiers: { minQuantity: number; percentBp: number }[] = [];
    for (const r of rows) {
      const q = String(r.minQuantity ?? '').trim();
      const p = String(r.percent ?? '').trim();
      if (!q && !p) continue;
      const minQuantity = Number(q);
      const percentBp = Math.round(Number(p) * 100);
      if (!q || !p || !Number.isInteger(minQuantity) || minQuantity < 2 || minQuantity > 100 || !(percentBp >= 100 && percentBp <= 9000)) return { error: 'badTier' };
      tiers.push({ minQuantity, percentBp });
    }
    await api(`/organizations/${orgId}/events/${id}/group-discounts`, { method: 'PUT', json: { tiers } });
    revalidatePath(`/organizer/${orgId}/events/${id}`);
    return { ok: 'saved' };
  } catch (e) {
    if (e instanceof ApiError && e.status === 400) return { error: 'badTier' }; // never the API's English text
    return err(e);
  }
}

// ───────────── Seats: map, assignments, guest holds and comps ─────────────

export interface SeatRule {
  sectionKey: string;
  rowLabel?: string;
  ticketTypeId: string;
}
/** A failed seat call carries the API's `reasonCode` (and any table keys or fee figures) so the screen can word it itself. */
export type SeatRes<T = null> = { ok: true; data: T } | { ok: false; error: string; code?: string; status?: number; tables?: string[]; extra?: Record<string, unknown> };
const seatWrap = async <T>(orgId: string, eventId: string, f: () => Promise<T>): Promise<SeatRes<T>> => {
  try {
    const data = await f();
    revalidatePath(`/organizer/${orgId}/events/${eventId}/seats`);
    revalidatePath(`/organizer/${orgId}/events/${eventId}`);
    return { ok: true, data };
  } catch (e) {
    // api() redirects to /login on 401; let that through
    if ((e as { digest?: string })?.digest?.startsWith('NEXT_REDIRECT')) throw e;
    if (e instanceof ApiError) {
      const b = (e.body ?? {}) as { reasonCode?: string; tables?: string[] } & Record<string, unknown>;
      return { ok: false, error: e.message, status: e.status, ...(b.reasonCode ? { code: b.reasonCode } : {}), ...(Array.isArray(b.tables) ? { tables: b.tables } : {}), extra: b };
    }
    return { ok: false, error: (e as Error).message };
  }
};
const seating = (orgId: string, eventId: string) => `/organizations/${orgId}/events/${eventId}/seating`;

/** Event page: pick a published venue map, or go back to "venue address only" when the version id is empty. */
export async function pickSeatMapAction(_: FormState, fd: FormData): Promise<FormState> {
  const orgId = String(fd.get('orgId'));
  const eventId = String(fd.get('eventId'));
  const versionId = str(fd, 'seatMapVersionId');
  try {
    const r = versionId
      ? await api<{ reReviewRequired: boolean }>(`${seating(orgId, eventId)}/map`, { method: 'PUT', json: { seatMapVersionId: versionId } })
      : await api<{ reReviewRequired: boolean }>(`${seating(orgId, eventId)}/map`, { method: 'DELETE' });
    revalidatePath(`/organizer/${orgId}/events/${eventId}`);
    return { ok: r.reReviewRequired ? 'rereview' : versionId ? 'mapSaved' : 'mapCleared' };
  } catch (e) {
    return err(e);
  }
}

/** Sends the whole rule set; the API replaces all of the event's assignments. */
export async function saveAssignmentsAction(orgId: string, eventId: string, rules: SeatRule[]) {
  return seatWrap(orgId, eventId, () => api(`${seating(orgId, eventId)}/assignments`, { method: 'PUT', json: { rules } }).then(() => null));
}

export async function holdSeatsAction(orgId: string, eventId: string, seats: string[], label: string) {
  return seatWrap(orgId, eventId, () => api<{ held: number }>(`${seating(orgId, eventId)}/hold`, { method: 'POST', json: { seats, label } }));
}

export async function releaseSeatsAction(orgId: string, eventId: string, seats: string[]) {
  return seatWrap(orgId, eventId, () => api<{ released: number }>(`${seating(orgId, eventId)}/release`, { method: 'POST', json: { seats } }));
}

export async function issueCompsAction(orgId: string, eventId: string, body: { seats: string[]; guestName: string; phone: string; label?: string }) {
  return seatWrap(orgId, eventId, () => api<{ tickets: unknown[] }>(`${seating(orgId, eventId)}/comps`, { method: 'POST', json: body }));
}

/** `wholeTable` revokes every guest ticket of that table at once (a table sold whole cannot lose one place). */
export async function revokeCompAction(orgId: string, eventId: string, ticketId: string, wholeTable = false) {
  return seatWrap(orgId, eventId, () => api(`${seating(orgId, eventId)}/comps/${ticketId}/revoke`, { method: 'POST', ...(wholeTable ? { json: { wholeTable: true } } : {}) }).then(() => null));
}

// ───────────── Direct sales (seats or whole tables sold outside Event 360) ─────────────

export interface DirectSaleBody {
  seats: string[];
  phone: string;
  /** A person or a company. */
  buyerName: string;
  /** What the buyer paid outside Event 360: typed by the organizer, never revenue and never the base of the fee. */
  amountMmk: number;
  method: 'BANK_TRANSFER' | 'CASH' | 'OTHER';
  note?: string;
  /** The fee the check showed; the save is refused (FEE_CHANGED) when it is not the fee now. */
  expectedFeeMmk?: number;
}
export interface DirectSalePreview {
  places: number;
  tables: number;
  listedPriceMmk: number;
  feeBp: number;
  feeMmk: number;
  /** The same figures worded on the server, so the form and the list show the same digits and currency word. */
  text?: { listed: string; rate: string; fee: string };
}
const feeText = async (p: { listedPriceMmk: number; feeBp: number; feeMmk: number }) => {
  const lang = (await t()).lang;
  return {
    listed: fmtMmk(p.listedPriceMmk, lang),
    rate: `${new Intl.NumberFormat(lang === 'my' ? 'my-MM' : 'en-US', { maximumFractionDigits: 2 }).format(p.feeBp / 100)}%`,
    fee: fmtMmk(p.feeMmk, lang),
  };
};
export interface DirectSaleRow {
  orderId: string;
  status: 'CONFIRMED' | 'CANCELLED';
  buyer: { name: string; phone: string };
  seats: { seatKey: string; label: string; labelMy: string | null }[];
  places: number;
  tables: number;
  amountMmk: number;
  amountTyped: true;
  method: DirectSaleBody['method'];
  note: string | null;
  listedPriceMmk: number;
  feeBp: number;
  feeMmk: number;
  recordedBy: { id: string; name: string | null };
  createdAt: string;
  cancelledAt: string | null;
  cancelOutcome: 'ON_SALE' | 'ON_HOLD' | null;
}
const directSales = (orgId: string, eventId: string) => `${seating(orgId, eventId)}/direct-sales`;

/** The check step: nothing is saved; the answer is the listed price, the rate and the fee to show before Save. */
export async function previewDirectSaleAction(orgId: string, eventId: string, body: Omit<DirectSaleBody, 'expectedFeeMmk'>) {
  return seatWrap(orgId, eventId, async () => {
    const p = await api<DirectSalePreview & { dryRun?: boolean }>(`${directSales(orgId, eventId)}?dryRun=1`, { method: 'POST', json: body });
    return { ...p, text: await feeText(p) };
  });
}

export async function recordDirectSaleAction(orgId: string, eventId: string, body: DirectSaleBody) {
  const r = await seatWrap(orgId, eventId, () => api<DirectSaleRow>(directSales(orgId, eventId), { method: 'POST', json: body }));
  // A fee that moved since the check comes back with its new figures, worded like the check's
  if (!r.ok && r.code === 'FEE_CHANGED' && r.extra && typeof r.extra.feeMmk === 'number' && typeof r.extra.listedPriceMmk === 'number' && typeof r.extra.feeBp === 'number') {
    r.extra = { ...r.extra, text: await feeText({ listedPriceMmk: r.extra.listedPriceMmk, feeBp: r.extra.feeBp, feeMmk: r.extra.feeMmk }) };
  }
  return r;
}

export async function cancelDirectSaleAction(orgId: string, eventId: string, orderId: string, outcome: 'ON_SALE' | 'ON_HOLD') {
  return seatWrap(orgId, eventId, () => api<DirectSaleRow>(`${directSales(orgId, eventId)}/${orderId}/cancel`, { method: 'POST', json: { outcome } }));
}
