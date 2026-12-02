import { Fragment } from 'react';
import Link from 'next/link';
import { ActionForm } from '../../../../components/ActionForm';
import { SaveBar } from '../../../../components/SaveBar';
import { EventHeader } from '../../../../components/EventHeader';
import { StatTile } from '../../../../components/StatTile';
import { ApiError, api, getMe } from '../../../../lib/api';
import { isUuid } from '../../../../lib/community';
import { ListEditor, type FieldDef } from '../../../../components/ListEditor';
import { GroupsEditor } from '../../../../components/GroupsEditor';
import { CommunityModeForm } from '../../../../components/CommunityModeForm';
import { CommunityModeration } from '../../../../components/CommunityModeration';
import { InfoCardsEditor } from '../../../../components/InfoCardsEditor';
import { GroupFilter } from '../../../../components/GroupFilter';
import { TicketGroupsControl } from '../../../../components/TicketGroupsControl';
import { AttendanceLive, CrewCodeForm, type CrewLabels } from '../../../../components/CrewCheckin';
import { LiveStudio } from '../../../../components/LiveStudio';
import { TicketTypeAddFields } from '../../../../components/TicketTypeAddFields';
import { fmtDate, fmtMmk, pick, t, toLocalInput } from '../../../../lib/i18n';
import type { CategoryDto, EventDto } from '../../../../lib/types';
import {
  attendanceAction,
  pickSeatMapAction,
  createCrewCodeAction,
  revokeCrewCodeAction,
  type AttendanceStats,
  type StreamingOverview,
  addTicketTypeAction,
  setTicketTypeUnitAction,
  cancelEventAction,
  deleteTicketTypeAction,
  saveListAction,
  setConferenceGuideAction,
  setCommunityAction,
  saveCompaniesAction,
  saveGroupsAction,
  saveDayNotesAction,
  saveInfoCardsAction,
  setPriceStepsAction,
  setGroupDiscountsAction,
  createPromoAction,
  togglePromoAction,
  sendAnnouncementAction,
  submitEventAction,
  updateEventAction,
} from '../../../actions';
import { EventFields } from '../../../EventFields';

export const dynamic = 'force-dynamic';

/** Changes whenever the saved rows change, so an editor is rebuilt from the server's rows (with their ids) after a save. */
const rowsKey = (v: unknown) => {
  const str = JSON.stringify(v);
  let h = 5381;
  for (let i = 0; i < str.length; i++) h = ((h * 33) ^ str.charCodeAt(i)) >>> 0;
  return h.toString(36);
};

interface CrewCode {
  id: string;
  label: string;
  gate: string | null;
  expiresAt: string;
  devices: number;
  active: boolean;
}

interface SeatMapOption {
  id: string;
  venueName: string;
  venueNameMy: string | null;
  city: string;
  latestVersionId: string;
  seatCount: number;
}

interface Attendee {
  id: string;
  status: string;
  createdAt: string;
  seatLabel: string | null;
  seatLabelMy: string | null;
  isComplimentary: boolean;
  guestName: string | null;
  /** Sent places only: the name the host typed, and who the host is. */
  shareName?: string | null;
  guestOf?: string;
  ticketType: { name: string };
  holder: { displayName: string | null; phone: string | null; maskedPhone?: string | null };
  /** Conference guide only (switch on) */
  groups?: { id: string; name: string; nameMy: string | null; color: string | null }[];
  groupsOverridden?: boolean;
}

interface Promo {
  id: string;
  code: string;
  kind: 'PERCENT' | 'FIXED';
  value: number;
  maxUses: number | null;
  used: number;
  startsAt: string | null;
  endsAt: string | null;
  ticketTypeIds: string[];
  isActive: boolean;
  orders: number;
  discountGivenMmk: number;
}

interface Announcements {
  items: { id: string; title: string; titleMy: string | null; body: string; recipients: number; createdAt: string }[];
  ticketHolders: number;
  remainingToday: number;
}

interface WaitlistCounts {
  ticketTypes: { id: string; name: string; nameMy: string | null; waiting: number; waitingQuantity: number; offered: number; offeredQuantity: number }[];
  total: number;
}

interface Sales {
  ticketTypes: { id: string; name: string; priceMmk: number; quota: number; sold: number; held: number; offered?: number; revenueMmk: number; unit?: 'TABLE' }[];
  /** Sales recorded outside Event 360 by the organizer; present only when there are any. Never part of the figures above. */
  directSales?: { count: number; places: number; amountMmk: number };
  paidOrders: number;
  grossMmk: number;
  commissionMmk: number;
  netMmk: number;
  refundedOrders: number;
  refundedMmk: number;
  recent: { id: string; status: string; createdAt: string; totalMmk: number; quantity: number; buyer: string | null }[];
}

export default async function EventEditPage({ params, searchParams }: { params: Promise<{ orgId: string; id: string }>; searchParams: Promise<{ guest?: string; group?: string; community?: string; cursor?: string; person?: string; post?: string; done?: string }> }) {
  const { orgId, id } = await params;
  const { guest: editingGuest, group: groupParam, ...sp } = await searchParams;
  const wantedGroup = isUuid(groupParam) ? groupParam : null;
  const [tr, e, categories, attendees, attendance, codes, streaming, sales, ann, promos, seatMaps, waitlist, me] = await Promise.all([
    t(),
    api<EventDto>(`/organizations/${orgId}/events/${id}`),
    api<CategoryDto[]>('/categories', { auth: false }),
    api<Attendee[]>(`/organizations/${orgId}/events/${id}/attendees${wantedGroup ? `?group=${wantedGroup}` : ''}`).catch((err) => {
      // A group that is gone (400) or a guide that was switched off (409): show everyone instead of an error page
      if (wantedGroup && err instanceof ApiError && (err.status === 400 || err.status === 409)) return api<Attendee[]>(`/organizations/${orgId}/events/${id}/attendees`);
      throw err;
    }),
    api<AttendanceStats>(`/organizations/${orgId}/events/${id}/attendance`).catch(() => null),
    api<CrewCode[]>(`/organizations/${orgId}/events/${id}/crew-codes`).catch(() => null), // null = not an editor
    api<StreamingOverview>(`/organizations/${orgId}/events/${id}/streaming`).catch(() => null),
    api<Sales>(`/organizations/${orgId}/events/${id}/sales`).catch(() => null),
    api<Announcements>(`/organizations/${orgId}/events/${id}/announcements`).catch(() => null),
    api<Promo[]>(`/organizations/${orgId}/events/${id}/promo-codes`).catch(() => null),
    api<SeatMapOption[]>('/seat-maps').catch(() => null),
    api<WaitlistCounts>(`/organizations/${orgId}/events/${id}/waitlist`).catch((err) => {
      if (err instanceof ApiError) return null;
      throw err; // keep Next's redirect (401 -> /login) working
    }),
    getMe(),
  ]);
  // "Price per table" only makes sense when the event's map has tables, and never for a type already put on rows or a standing area
  const seatingOv = e.seating ? await api<{ layout: { sections: { key: string; kind: string }[] } | null; rules: { sectionKey: string; ticketTypeId: string }[] }>(`/organizations/${orgId}/events/${id}/seating`).catch(() => null) : null;
  const kindOf = new Map((seatingOv?.layout?.sections ?? []).map((x) => [x.key, x.kind]));
  const mapHasTables = [...kindOf.values()].includes('TABLES');
  const notTableTypes = new Set((seatingOv?.rules ?? []).filter((r) => kindOf.get(r.sectionKey) !== 'TABLES').map((r) => r.ticketTypeId));
  const nTbl = (n: number) => (n === 1 ? tr.tbNTable : tr.tbNTables).replace('{n}', String(n));
  // Same roles the API allows for PUT /group-discounts (ORG_EDITORS, or a platform admin)
  const myRole = me.organizations.find((o) => o.id === orgId)?.role;
  const canEditTiers = myRole === 'ORG_OWNER' || myRole === 'ORG_MANAGER' || me.platformRoles.includes('PLATFORM_ADMIN');
  const paidTypes = e.ticketTypes.filter((tt) => tt.priceMmk > 0);
  const hasPaid = e.ticketTypes.some((tt) => tt.priceMmk > 0);
  const crewAppUrl = process.env.CREW_APP_URL ?? '';
  const crewLabels: CrewLabels = {
    label: tr.crewCodeLabel, labelHint: tr.crewCodeLabelHint, gate: tr.crewGate, create: tr.crewCreate,
    codeTitle: tr.crewCodeTitle, codeHint: tr.crewCodeHint, openCrewApp: tr.openCrewApp, copy: tr.copy, expires: tr.expires,
    registered: tr.registeredLabel, checkedIn: tr.checkedIn, byGate: tr.byGate, noGate: tr.noGate, recent: tr.recentScans,
    noScans: tr.noScans, duplicate: tr.duplicateScan, undone: tr.undone, manual: tr.manualCheckin, offline: tr.offlineScan, updated: tr.updatedAt,
  };
  const loadAttendance = attendanceAction.bind(null, orgId, id);
  const hidden = (
    <>
      <input type="hidden" name="orgId" value={orgId} />
      <input type="hidden" name="eventId" value={id} />
    </>
  );
  const closed = ['CANCELLED', 'COMPLETED'].includes(e.status);
  // Only an unverified organizer's published event goes back to review on a save; the API's dry run says whether this one would
  const reviewConfirm = e.status === 'PUBLISHED' && me.organizations.find((o) => o.id === orgId)?.kycStatus !== 'APPROVED' ? tr.reviewConfirm : undefined;
  // One gold button per page: the in-card "Submit for review" while the event is a draft, otherwise the bar's "Save".
  const awaitingSubmit = ['DRAFT', 'REJECTED'].includes(e.status);
  const seatedList = attendees.some((a) => a.seatLabel);
  const guideOn = !!e.conferenceGuide;
  const groupFilter = guideOn && wantedGroup && (e.groups ?? []).some((g) => g.id === wantedGroup) ? wantedGroup : null;
  const groupOptions = (e.groups ?? []).map((g) => ({ value: g.id, label: pick(tr.lang, g.name, g.nameMy) }));
  const speakerOptions = (e.performers ?? []).map((p) => ({ value: p.id, label: pick(tr.lang, p.name, p.nameMy) }));
  const speakerSessions: Record<string, number> = {};
  for (const x of e.sessions ?? []) for (const pid of x.performerIds ?? []) speakerSessions[pid] = (speakerSessions[pid] ?? 0) + 1;
  const sessionExtras: FieldDef[] = guideOn
    ? [
        { name: 'kind', label: tr.cgSessionKind },
        { name: 'kindMy', label: tr.cgSessionKindMy, lang: 'my' },
        { name: 'groupIds', label: tr.cgSessionGroups, type: 'multi', options: groupOptions, hint: tr.cgEveryone },
        { name: 'performerIds', label: tr.cgSessionSpeakers, type: 'multi', options: speakerOptions, hint: tr.cgSpeakersHint },
        { name: 'dressCode', label: tr.cgDress },
        { name: 'dressCodeMy', label: tr.cgDressMy, lang: 'my' },
        { name: 'doorsAt', label: tr.cgDoors, type: 'datetime' },
        { name: 'note', label: tr.cgNote, type: 'textarea' },
        { name: 'noteMy', label: tr.cgNoteMy, type: 'textarea', lang: 'my' },
      ]
    : [];
  // One introduction per event day, in Yangon time (fixed +6:30)
  const eventDays: string[] = [];
  {
    const yangon = (iso: string) => new Date(new Date(iso).getTime() + 6.5 * 3600_000).toISOString().slice(0, 10);
    const last = yangon(e.endsAt);
    for (let d = yangon(e.startsAt); d <= last && eventDays.length < 60; d = new Date(Date.parse(`${d}T00:00:00Z`) + 86_400_000).toISOString().slice(0, 10)) eventDays.push(d);
  }
  const outsideNotes = (e.dayNotes ?? []).filter((n) => !eventDays.includes(n.day));
  const dayLabel = (d: string) => new Intl.DateTimeFormat(tr.lang === 'my' ? 'my-MM' : 'en-GB', { timeZone: 'UTC', dateStyle: 'full' }).format(new Date(`${d}T00:00:00Z`));
  const iconLabels: Record<string, string> = {
    wifi: tr.cgIconWifi, arrival: tr.cgIconArrival, hotel: tr.cgIconHotel, dress: tr.cgIconDress, info: tr.cgIconInfo, food: tr.cgIconFood,
    map: tr.cgIconMap, parking: tr.cgIconParking, schedule: tr.cgIconSchedule, star: tr.cgIconStar, emergency: tr.cgIconEmergency, team: tr.cgIconTeam,
  };
  const okText = { saved: tr.saved, rereview: tr.reReview, mapSaved: tr.stMapSaved, mapCleared: tr.stMapCleared };
  const communityOn = !!e.community;
  const listMode = e.attendeeListMode ?? 'OPT_IN';
  const modView = communityOn && canEditTiers && (sp.community === 'people' || sp.community === 'posts') ? sp.community : null;
  const companyFields: FieldDef[] = [
    { name: 'name', label: tr.cmCoName, required: true },
    { name: 'nameMy', label: tr.cmCoNameMy, lang: 'my' },
    { name: 'logoKey', label: tr.cmCoLogo, type: 'image' },
    { name: 'label', label: tr.cmCoLabel },
    { name: 'labelMy', label: tr.cmCoLabelMy, lang: 'my' },
    { name: 'website', label: tr.cmCoWebsite },
    { name: 'description', label: tr.cmCoDesc, type: 'textarea' },
    { name: 'descriptionMy', label: tr.cmCoDescMy, type: 'textarea', lang: 'my' },
    ...(guideOn && groupOptions.length ? [{ name: 'groupIds', label: tr.cmCoGroups, type: 'multi' as const, options: groupOptions, hint: tr.cgEveryone }] : []),
  ];
  const companyRows = (e.companies ?? []).map((c) => ({
    id: c.id, name: c.name, nameMy: c.nameMy ?? '', logoKey: c.logoKey ?? '', _url: c.logoUrl ?? '', label: c.label ?? '', labelMy: c.labelMy ?? '',
    website: c.website ?? '', description: c.description ?? '', descriptionMy: c.descriptionMy ?? '', groupIds: (c.groupIds ?? []).join(','),
  }));
  const modeLabels = (enabling: boolean) => ({
    optIn: tr.cmModeOptIn, optInHint: tr.cmModeOptInHint, byDefault: tr.cmModeDefault, byDefaultHint: tr.cmModeDefaultHint,
    warnTitle: tr.cmWarnTitle, warn: [tr.cmWarn1, tr.cmWarn2, tr.cmWarn3, tr.cmWarn4, tr.cmWarn5], tick: tr.cmWarnTick,
    save: tr.cmSaveMode, confirmDefault: tr.cmConfirmDefault, confirmOptIn: tr.cmConfirmOptIn,
    ...(enabling ? { turnOn: tr.cmTurnOn, confirmOn: e.status === 'PUBLISHED' ? tr.cmOnConfirm : undefined } : {}),
  });
  const communitySection = canEditTiers ? (
    <section id="community">
      <h2>{tr.cmTitle}</h2>
      <div className="card">
        <p className="muted">{tr.cmHint}</p>
        <p>{communityOn ? tr.cmIsOn : tr.cmIsOff}</p>
        {communityOn && <p className="muted small">{tr.cmOffNote}</p>}
        {!closed && communityOn && (
          <ActionForm action={setCommunityAction} submitLabel={tr.cmTurnOff} variant="secondary" okText={okText}>
            {hidden}
            <input type="hidden" name="enabled" value="false" />
          </ActionForm>
        )}
        {!closed && !communityOn && (
          // Switching on names the list mode, always starting at "only people who join"
          <CommunityModeForm action={setCommunityAction} orgId={orgId} eventId={id} current="OPT_IN" enabling okText={okText} labels={modeLabels(true)} />
        )}
      </div>
      {communityOn && (
        <>
          {!closed && (
            <>
              <h3>{tr.cmModeTitle}</h3>
              <div className="card">
                {listMode === 'DEFAULT_LISTED' && (
                  <p className="muted">{e.attendeeListDefaultSince ? tr.cmDefaultSince(fmtDate(e.attendeeListDefaultSince, tr.lang)) : tr.cmDefaultPending}</p>
                )}
                <CommunityModeForm
                  action={setCommunityAction}
                  orgId={orgId}
                  eventId={id}
                  current={listMode}
                  okText={okText}
                  labels={modeLabels(false)}
                />
              </div>
              <h3>{tr.cmNeedsTitle}</h3>
              <div className="card">
                <p className="muted">{tr.cmNeedsHint}</p>
                <ActionForm action={setCommunityAction} submitLabel={tr.save} variant="secondary" okText={okText}>
                  {hidden}
                  <input type="hidden" name="needsLeadsSet" value="1" />
                  <label className="check"><input type="checkbox" name="needsLeads" defaultChecked={!!e.needsLeads} /> {tr.cmNeedsOn}</label>
                </ActionForm>
              </div>
              <h3>{tr.cmCompaniesTitle}</h3>
              <div className="card">
                <p className="muted">{tr.cmCompaniesHint}</p>
                <ActionForm action={setCommunityAction} submitLabel={tr.save} variant="secondary" okText={okText}>
                  {hidden}
                  <input type="hidden" name="companiesPublicSet" value="1" />
                  <label className="check"><input type="checkbox" name="companiesPublic" defaultChecked={!!e.companiesPublic} /> {tr.cmCompaniesPublic}</label>
                  <p className="muted small">{tr.cmCompaniesPublicHint}</p>
                </ActionForm>
              </div>
              <div className="card">
                <ActionForm action={saveCompaniesAction} reviewConfirm={reviewConfirm} submitLabel={tr.cmSaveCompanies} okText={okText}>
                  {hidden}
                  <ListEditor
                    key={rowsKey(companyRows)}
                    fields={companyFields}
                    initial={companyRows.map((r) => ({ ...r }))}
                    max={200}
                    labels={{ add: tr.cmAddCompany, remove: tr.remove, up: tr.moveUp, empty: tr.nothingYet, full: tr.cmCompaniesFull }}
                  />
                </ActionForm>
              </div>
            </>
          )}
          <h3>{tr.cmModTitle}</h3>
          <div className="card">
            <p className="muted">{tr.cmModHint}</p>
            <div className="row">
              <Link className="btn btn-outline" href={`/organizer/${orgId}/events/${id}?community=people#community-view`}>{tr.cmOpenPeople}</Link>
              <Link className="btn btn-outline" href={`/organizer/${orgId}/events/${id}?community=posts#community-view`}>{tr.cmOpenPosts}</Link>
            </div>
            {modView && (
              <CommunityModeration
                orgId={orgId}
                eventId={id}
                query={{ view: modView, cursor: sp.cursor, person: sp.person, post: sp.post, done: sp.done }}
                tr={tr}
                canRemove
                okText={okText}
              />
            )}
          </div>
        </>
      )}
    </section>
  ) : null;
  return (
    <>
      <EventHeader orgId={orgId} event={e} active="edit" />
      {e.status === 'REJECTED' && e.rejectionReason && <div className="error">{tr.rejectionReason}: {e.rejectionReason}</div>}

      {['DRAFT', 'REJECTED'].includes(e.status) && (
        <div className="card">
          <p className="muted">{tr.submitHint}</p>
          <ActionForm action={submitEventAction} submitLabel={tr.submit} variant="gold" id="event-submit-form" scrollResult okText={okText}>{hidden}</ActionForm>
        </div>
      )}

      {!!(seatMaps?.length || e.seating) && (
        <>
          <h2>{tr.stSeatedVenue}</h2>
          <div className="card">
            <p className="muted">{tr.stSeatedHint}</p>
            {!closed && seatMaps && (
              <ActionForm action={pickSeatMapAction} submitLabel={tr.save} okText={okText}>
                {hidden}
                <div className="field">
                  <select name="seatMapVersionId" aria-label={tr.stSeatedVenue} defaultValue={e.seating?.seatMapVersionId ?? ''}>
                    <option value="">{tr.stNoSeatMap}</option>
                    {seatMaps.map((m) => (
                      <option key={m.latestVersionId} value={m.latestVersionId}>
                        {pick(tr.lang, m.venueName, m.venueNameMy)} · {m.city} · {m.seatCount} {tr.stSeatsWord}
                      </option>
                    ))}
                    {e.seating && !seatMaps.some((m) => m.latestVersionId === e.seating!.seatMapVersionId) && (
                      <option value={e.seating.seatMapVersionId}>{e.seating.venueName ?? e.seating.seatMapVersionId}</option>
                    )}
                  </select>
                </div>
              </ActionForm>
            )}
            {e.seating && (
              <p style={{ marginTop: 12 }}>
                <Link className="btn btn-outline" href={`/organizer/${orgId}/events/${id}/seats`}>{tr.stOpenSeats}</Link>
              </p>
            )}
          </div>
        </>
      )}

      <h2>{tr.ticketTypes}</h2>
      <div className="table-card">
        <table>
          <thead>
            <tr><th>{tr.name}</th><th>{tr.price}</th><th>{tr.sold}</th><th>{tr.quota}</th><th>{tr.maxPerOrder}</th><th /></tr>
          </thead>
          <tbody>
            {e.ticketTypes.map((tt) => (
              <tr key={tt.id}>
                <td>
                  {pick(tr.lang, tt.name, tt.nameMy)}
                  {tt.unit === 'TABLE' && <div className="muted small">{tr.tbPerTableShort}</div>}
                  {!closed && (tt.sold ?? 0) === 0 && (tt.unit === 'TABLE' || (mapHasTables && !notTableTypes.has(tt.id))) && (
                    <ActionForm action={setTicketTypeUnitAction} submitLabel={tr.save} variant="secondary" errorText={{ unitLocked: tr.tbErrUnitLocked }} okText={okText}>
                      {hidden}
                      <input type="hidden" name="ticketTypeId" value={tt.id} />
                      <label className="check small" htmlFor={`pt-${tt.id}`}><input id={`pt-${tt.id}`} type="checkbox" name="perTable" defaultChecked={tt.unit === 'TABLE'} /> {tr.tbPerTable}</label>
                    </ActionForm>
                  )}
                </td>
                <td>
                  {tt.priceMmk === 0 ? tr.free : fmtMmk(tt.priceMmk, tr.lang)}
                  {tt.nextPrice && <div className="muted small">{tr.risesTo(fmtMmk(tt.nextPrice.priceMmk, tr.lang), fmtDate(tt.nextPrice.startsAt, tr.lang))}</div>}
                </td>
                <td>{tt.unit === 'TABLE' ? nTbl(tt.sold ?? 0) : (tt.sold ?? 0)}</td>
                <td>
                  {tt.unit === 'TABLE' ? nTbl(tt.quota) : tt.quota}
                  {tt.unit === 'TABLE' && <div className="muted small">{tr.tbQuotaFromTables}</div>}
                </td>
                <td>{tt.maxPerOrder}</td>
                <td>
                  {!closed && (tt.sold ?? 0) === 0 && (
                    <ActionForm action={deleteTicketTypeAction} submitLabel={tr.delete} variant="secondary">
                      {hidden}
                      <input type="hidden" name="ticketTypeId" value={tt.id} />
                    </ActionForm>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {!closed && paidTypes.length > 0 && (
        <>
          <h2>{tr.priceStepsTitle}</h2>
          <div className="card">
            <p className="muted">{tr.priceStepsHint}</p>
            {paidTypes.map((tt) => {
              const nowMs = Date.now();
              const steps = tt.priceSteps ?? [];
              const inEffect = steps.filter((x) => new Date(x.startsAt).getTime() <= nowMs);
              const future = steps.filter((x) => new Date(x.startsAt).getTime() > nowMs);
              return (
                <div key={tt.id} className="card inset">
                  <h3>{tr.priceStepsFor(pick(tr.lang, tt.name, tt.nameMy))}</h3>
                  <p className="muted">
                    {tr.priceBase}: {fmtMmk(tt.basePriceMmk ?? tt.priceMmk, tr.lang)}
                    {inEffect.map((x) => <span key={x.startsAt}> · {tr.priceInEffect}: {fmtMmk(x.priceMmk, tr.lang)} ({fmtDate(x.startsAt, tr.lang)})</span>)}
                  </p>
                  <ActionForm action={setPriceStepsAction} submitLabel={tr.save} okText={okText} errorText={{ conflict: tr.stepsConflict, badStep: tr.stepsBad }}>
                    {hidden}
                    <input type="hidden" name="ticketTypeId" value={tt.id} />
                    <ListEditor
                      fields={[
                        { name: 'startsAt', label: tr.priceFrom, type: 'datetime', required: true },
                        { name: 'priceMmk', label: tr.priceNew, type: 'number', required: true, min: 100, step: 100 },
                      ]}
                      initial={future.map((x) => ({ startsAt: toLocalInput(x.startsAt), priceMmk: String(x.priceMmk) }))}
                      labels={{ add: tr.addStep, remove: tr.remove, up: tr.moveUp, empty: tr.nothingYet }}
                    />
                  </ActionForm>
                </div>
              );
            })}
          </div>
        </>
      )}
      {!closed && (
        <>
          <h2>{tr.addTicketType}</h2>
          <div className="card">
            <p className="muted">{tr.paidFeeNote}</p>
            <ActionForm action={addTicketTypeAction} submitLabel={tr.addTicketType} okText={okText}>
              {hidden}
              <TicketTypeAddFields
                canPerTable={mapHasTables}
                labels={{ nameEn: `${tr.name} (EN)`, nameMy: `${tr.name} (MY)`, price: tr.price, quota: tr.quota, maxPerOrder: tr.maxPerOrder, perTable: tr.tbPerTable, perTableHint: tr.tbPerTableHint, quotaFromTables: tr.tbQuotaFromTables }}
              />
            </ActionForm>
          </div>
        </>
      )}

      {ann && e.publishedAt && !['CANCELLED', 'COMPLETED'].includes(e.status) && (
        <>
          <h2>{tr.announceTitle}</h2>
          <div className="card">
            <p className="muted">{tr.announceHint}</p>
            <p>{tr.announceRecipients}: <strong>{ann.ticketHolders}</strong> · {tr.announceRemaining}: <strong>{ann.remainingToday}</strong></p>
            {ann.remainingToday > 0 && ann.ticketHolders > 0 && codes !== null && (
              <ActionForm action={sendAnnouncementAction} submitLabel={tr.announceSend} confirm={tr.announceConfirm} okText={{ announced: tr.announceSent }}>
                <input type="hidden" name="orgId" value={orgId} />
                <input type="hidden" name="eventId" value={id} />
                <div className="grid">
                  <div className="field"><label>{tr.announceHeading} ({tr.en})</label><input name="title" required minLength={3} maxLength={80} /></div>
                  <div className="field"><label>{tr.announceHeading} ({tr.myLabel})</label><input name="titleMy" lang="my" maxLength={80} /></div>
                </div>
                <div className="field"><label>{tr.announceBody} ({tr.en})</label><textarea name="body" required minLength={3} maxLength={500} rows={3} /></div>
                <div className="field"><label>{tr.announceBody} ({tr.myLabel})</label><textarea name="bodyMy" lang="my" maxLength={500} rows={3} /></div>
              </ActionForm>
            )}
          </div>
          {ann.items.length > 0 && (
            <div className="table-card">
              <table>
                <thead><tr><th>{tr.sentAt}</th><th>{tr.announceHeading}</th><th>{tr.announceRecipients}</th></tr></thead>
                <tbody>
                  {ann.items.map((a) => (
                    <tr key={a.id}>
                      <td>{fmtDate(a.createdAt, tr.lang)}</td>
                      <td><strong>{pick(tr.lang, a.title, a.titleMy)}</strong><div className="muted small">{a.body}</div></td>
                      <td>{a.recipients}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}

      {promos && hasPaid && (
        <>
          <h2>{tr.promoTitle}</h2>
          <p className="muted">{tr.promoHint}</p>
          {promos.length > 0 && (
            <div className="table-card">
              <table>
                <thead><tr><th>{tr.promoCode}</th><th>{tr.promoKind}</th><th>{tr.promoUsed}</th><th>{tr.promoDiscountGiven}</th><th>{tr.promoEnds}</th><th /></tr></thead>
                <tbody>
                  {promos.map((p) => (
                    <tr key={p.id} className={p.isActive ? undefined : 'dim'}>
                      <td><code>{p.code}</code> {!p.isActive && <span className="badge DRAFT">{tr.promoInactive}</span>}</td>
                      <td>
                        {p.kind === 'PERCENT' ? `${p.value}%` : fmtMmk(p.value, tr.lang)}
                        {p.ticketTypeIds.length > 0 && (
                          <div className="muted small">{e.ticketTypes.filter((tt) => p.ticketTypeIds.includes(tt.id)).map((tt) => tt.name).join(', ')}</div>
                        )}
                      </td>
                      <td>{p.used}{p.maxUses ? ` / ${p.maxUses}` : ''}</td>
                      <td>{fmtMmk(p.discountGivenMmk, tr.lang)}</td>
                      <td>{p.endsAt ? fmtDate(p.endsAt, tr.lang) : '—'}</td>
                      <td style={{ minWidth: 200 }}>
                        {codes !== null && (
                          <div className="row" style={{ gap: 6 }}>
                            <ActionForm action={togglePromoAction} submitLabel={p.isActive ? tr.promoOff : tr.promoOn} variant="secondary">
                              <input type="hidden" name="orgId" value={orgId} /><input type="hidden" name="eventId" value={id} />
                              <input type="hidden" name="promoId" value={p.id} /><input type="hidden" name="op" value={p.isActive ? 'off' : 'on'} />
                            </ActionForm>
                            <ActionForm action={togglePromoAction} submitLabel={tr.promoDelete} variant="secondary" confirm={tr.promoDeleteConfirm}>
                              <input type="hidden" name="orgId" value={orgId} /><input type="hidden" name="eventId" value={id} />
                              <input type="hidden" name="promoId" value={p.id} /><input type="hidden" name="op" value="delete" />
                            </ActionForm>
                          </div>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          {codes !== null && !closed && (
            <div className="card">
              <ActionForm action={createPromoAction} submitLabel={tr.promoCreate} okText={okText}>
                <input type="hidden" name="orgId" value={orgId} />
                <input type="hidden" name="eventId" value={id} />
                <div className="grid">
                  <div className="field"><label>{tr.promoCode}</label><input name="code" required pattern="[A-Za-z0-9_\-]{3,24}" placeholder="EARLYBIRD" style={{ textTransform: 'uppercase' }} /></div>
                  <div className="field">
                    <label>{tr.promoKind}</label>
                    <select name="kind" defaultValue="PERCENT"><option value="PERCENT">{tr.percentOff}</option><option value="FIXED">{tr.fixedOff}</option></select>
                  </div>
                  <div className="field"><label>{tr.promoValue}</label><input name="value" type="number" min={1} required placeholder="10" /></div>
                  <div className="field"><label>{tr.promoMaxUses}</label><input name="maxUses" type="number" min={1} /></div>
                  <div className="field"><label>{tr.promoStarts}</label><input name="startsAt" type="datetime-local" /></div>
                  <div className="field"><label>{tr.promoEnds}</label><input name="endsAt" type="datetime-local" /></div>
                </div>
                {paidTypes.length > 1 && (
                  <div className="field">
                    <label>{tr.promoTypes}</label>
                    <div className="row" style={{ gap: 12 }}>
                      {paidTypes.map((tt) => (
                        <label key={tt.id} className="check"><input type="checkbox" name="ticketTypeIds" value={tt.id} /> {pick(tr.lang, tt.name, tt.nameMy)}</label>
                      ))}
                    </div>
                  </div>
                )}
              </ActionForm>
            </div>
          )}
        </>
      )}

      {hasPaid && (e.groupDiscounts?.length || (canEditTiers && !closed)) && (
        <>
          <h2>{tr.groupTitle}</h2>
          <div className="card">
            <p className="muted">{tr.groupHint}</p>
            {canEditTiers && !closed ? (
              <ActionForm action={setGroupDiscountsAction} submitLabel={tr.groupSave} okText={okText} errorText={{ badTier: tr.tierBad }}>
                {hidden}
                <ListEditor
                  fields={[
                    { name: 'minQuantity', label: tr.groupMinQty, type: 'number', required: true, min: 2, max: 100, step: 1 },
                    { name: 'percent', label: tr.groupPercent, type: 'number', required: true, min: 1, max: 90, step: 'any' },
                  ]}
                  initial={(e.groupDiscounts ?? []).map((g) => ({ minQuantity: String(g.minQuantity), percent: String(g.percentBp / 100) }))}
                  labels={{ add: tr.addTier, remove: tr.remove, up: tr.moveUp, empty: tr.nothingYet }}
                />
              </ActionForm>
            ) : (
              <ul className="fine-list">{e.groupDiscounts?.map((g) => <li key={g.minQuantity}>{g.minQuantity}+ → {g.percentBp / 100}%</li>)}</ul>
            )}
          </div>
        </>
      )}

      {waitlist && (
        <>
          <h2>{tr.waitlistTitle}</h2>
          <div className="table-card" data-testid="waitlist-counts">
            <p className="muted">{tr.waitlistHint}</p>
            {waitlist.total === 0 ? (
              <p className="muted">{tr.waitlistNobody}</p>
            ) : (
              <table>
                <thead><tr><th>{tr.name}</th><th>{tr.wlWaiting}</th><th>{tr.wlWantedTickets}</th><th>{tr.wlOffered}</th><th>{tr.wlOfferedTickets}</th></tr></thead>
                <tbody>
                  {waitlist.ticketTypes.filter((x) => x.waiting + x.offered > 0).map((x) => (
                    <tr key={x.id}><td>{pick(tr.lang, x.name, x.nameMy)}</td><td>{x.waiting}</td><td>{x.waitingQuantity}</td><td>{x.offered}</td><td>{x.offeredQuantity}</td></tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        </>
      )}

      {sales?.directSales && (
        <>
          <h2>{tr.tbPaidOutside}</h2>
          <p className="muted">{tr.tbPaidOutsideHint}</p>
          <div className="stat-grid" data-testid="paid-outside">
            <StatTile label={tr.tbDsCount} value={sales.directSales.count} />
            <StatTile label={tr.tbDsPlaces} value={sales.directSales.places} />
            <StatTile label={`${tr.tbDsColAmount} (${tr.tbDsTyped})`} value={fmtMmk(sales.directSales.amountMmk, tr.lang)} />
          </div>
        </>
      )}

      {sales && hasPaid && (
        <>
          <h2>{tr.salesTitle}</h2>
          <div className="stat-grid">
            <StatTile label={tr.paidOrders} value={sales.paidOrders} />
            <StatTile label={tr.gross} value={fmtMmk(sales.grossMmk, tr.lang)} />
            <StatTile label={tr.commission} value={fmtMmk(sales.commissionMmk, tr.lang)} />
            <StatTile label={tr.net} value={fmtMmk(sales.netMmk, tr.lang)} />
            <StatTile label={tr.refunded} value={`${sales.refundedOrders} · ${fmtMmk(sales.refundedMmk, tr.lang)}`} />
          </div>
          <div className="table-card">
            <table>
              <thead><tr><th>{tr.name}</th><th>{tr.price}</th><th>{tr.sold}</th><th>{tr.held}</th><th>{tr.offered}</th><th>{tr.quota}</th><th>{tr.revenue}</th></tr></thead>
              <tbody>
                {sales.ticketTypes.filter((x) => x.priceMmk > 0).map((x) => (
                  <tr key={x.id}><td>{x.name}{x.unit === 'TABLE' && <span className="muted small"> · {tr.tbPerTableShort}</span>}</td><td>{fmtMmk(x.priceMmk, tr.lang)}</td><td>{x.sold}</td><td>{x.held}</td><td>{x.offered ?? 0}</td><td>{x.quota}</td><td>{fmtMmk(x.revenueMmk, tr.lang)}</td></tr>
                ))}
              </tbody>
            </table>
          </div>
          <h3>{tr.recentOrders}</h3>
          <div className="table-card">
            {sales.recent.length === 0 ? (
              <p className="muted">{tr.nothingYet}</p>
            ) : (
              <table>
                <thead><tr><th>{tr.time}</th><th>{tr.buyer}</th><th>{tr.qty}</th><th>{tr.total}</th><th>{tr.status}</th></tr></thead>
                <tbody>
                  {sales.recent.map((o) => (
                    <tr key={o.id}>
                      <td>{fmtDate(o.createdAt, tr.lang)}</td>
                      <td>{o.buyer ?? ''}</td>
                      <td>{o.quantity}</td>
                      <td>{fmtMmk(o.totalMmk, tr.lang)}</td>
                      <td><span className={`badge ${o.status === 'PAID' ? 'PUBLISHED' : o.status === 'REFUNDED' ? 'DRAFT' : 'SUBMITTED'}`}>{o.status}</span></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        </>
      )}

      {!closed && (
        <>
          {(
            [
              {
                kind: 'sessions',
                title: tr.schedule,
                fields: [
                  { name: 'title', label: `${tr.sessionTitle} (${tr.en})`, required: true },
                  { name: 'titleMy', label: `${tr.sessionTitle} (${tr.myLabel})`, lang: 'my' as const },
                  { name: 'startsAt', label: tr.startsAt, type: 'datetime' as const, required: true },
                  { name: 'endsAt', label: tr.endsAt, type: 'datetime' as const, required: true },
                  { name: 'location', label: tr.location },
                  ...sessionExtras,
                ],
                initial: (e.sessions ?? []).map((x) => ({
                  id: x.id,
                  title: x.title, titleMy: x.titleMy ?? '', location: x.location ?? '',
                  startsAt: toLocalInput(x.startsAt), endsAt: toLocalInput(x.endsAt),
                  ...(guideOn
                    ? {
                        kind: x.kind ?? '', kindMy: x.kindMy ?? '', dressCode: x.dressCode ?? '', dressCodeMy: x.dressCodeMy ?? '',
                        doorsAt: x.doorsAt ? toLocalInput(x.doorsAt) : '', note: x.note ?? '', noteMy: x.noteMy ?? '',
                        groupIds: (x.groupIds ?? []).join(','), performerIds: (x.performerIds ?? []).join(','),
                      }
                    : {}),
                })),
              },
              {
                kind: 'performers',
                title: tr.lineup,
                fields: [
                  { name: 'name', label: `${tr.name} (${tr.en})`, required: true },
                  { name: 'nameMy', label: `${tr.name} (${tr.myLabel})`, lang: 'my' as const },
                  { name: 'role', label: `${tr.performerRole} (${tr.en})` },
                  { name: 'roleMy', label: `${tr.performerRole} (${tr.myLabel})`, lang: 'my' as const },
                  { name: 'photoKey', label: tr.photo, type: 'image' as const },
                  { name: 'bio', label: `${tr.bio} (${tr.en})`, type: 'textarea' as const },
                  { name: 'bioMy', label: `${tr.bio} (${tr.myLabel})`, type: 'textarea' as const, lang: 'my' as const },
                ],
                initial: (e.performers ?? []).map((x) => ({
                  id: x.id, // the API matches people by id: without it a save deletes and recreates everyone and unlinks every speaker
                  name: x.name, nameMy: x.nameMy ?? '', role: x.role ?? '', roleMy: x.roleMy ?? '',
                  bio: x.bio ?? '', bioMy: x.bioMy ?? '', photoKey: x.photoKey ?? '', _url: x.photoUrl ?? '',
                })),
              },
              {
                kind: 'media',
                title: tr.gallery,
                fields: [
                  { name: 'key', label: tr.image, type: 'image' as const },
                  { name: 'caption', label: `${tr.caption} (${tr.en})` },
                  { name: 'captionMy', label: `${tr.caption} (${tr.myLabel})`, lang: 'my' as const },
                ],
                initial: (e.media ?? []).map((x) => ({ key: x.key, caption: x.caption ?? '', captionMy: x.captionMy ?? '', _url: x.url })),
              },
              {
                kind: 'faqs',
                title: tr.faq,
                fields: [
                  { name: 'question', label: `${tr.question} (${tr.en})`, required: true },
                  { name: 'questionMy', label: `${tr.question} (${tr.myLabel})`, lang: 'my' as const },
                  { name: 'answer', label: `${tr.answer} (${tr.en})`, type: 'textarea' as const },
                  { name: 'answerMy', label: `${tr.answer} (${tr.myLabel})`, type: 'textarea' as const, lang: 'my' as const },
                ],
                initial: (e.faqs ?? []).map((x) => ({ question: x.question, questionMy: x.questionMy ?? '', answer: x.answer, answerMy: x.answerMy ?? '' })),
              },
            ] as const
          ).map((sec) => (
            <Fragment key={sec.kind}>
            <section>
              <h2>{sec.title}</h2>
              <div className="card">
                <ActionForm action={saveListAction} reviewConfirm={reviewConfirm} submitLabel={tr.saveList} okText={okText}>
                  {hidden}
                  <input type="hidden" name="kind" value={sec.kind} />
                  {sec.kind === 'sessions' && guideOn && <input type="hidden" name="guide" value="1" />}
                  <ListEditor
                    // The schedule editor is never rebuilt by a prop: the line-up, a group or the status changing on the server must not
                    // drop what is typed. It reloads the saved rows (with their ids) only when its own save finishes.
                    key={sec.kind === 'sessions' ? `sessions:${guideOn}` : rowsKey(sec.initial)}
                    reloadOnSave={sec.kind === 'sessions'}
                    fields={[...sec.fields]}
                    initial={sec.initial.map((r) => ({ ...r }))}
                    labels={{ add: tr.add, remove: tr.remove, up: tr.moveUp, empty: tr.nothingYet }}
                    removeGuard={sec.kind === 'performers' ? { counts: speakerSessions, message: tr.cgRemoveSpeaker } : undefined}
                  />
                </ActionForm>
              </div>
            </section>
            {sec.kind === 'performers' && canEditTiers && (
              <section>
                <h2>{tr.cgTitle}</h2>
                <div className="card">
                  <p className="muted">{tr.cgHint}</p>
                  <p>{guideOn ? tr.cgIsOn : tr.cgIsOff}</p>
                  {guideOn && <p className="muted small">{tr.cgOffNote}</p>}
                  <ActionForm
                    action={setConferenceGuideAction}
                    submitLabel={guideOn ? tr.cgTurnOff : tr.cgTurnOn}
                    variant="secondary"
                    confirm={!guideOn && e.status === 'PUBLISHED' ? tr.cgOnConfirm : undefined}
                    okText={okText}
                  >
                    {hidden}
                    <input type="hidden" name="enabled" value={guideOn ? 'false' : 'true'} />
                  </ActionForm>
                </div>
                {guideOn && (
                  <>
                    <h3>{tr.cgGroups}</h3>
                    <div className="card">
                      <p className="muted">{tr.cgGroupsHint}</p>
                      <ActionForm action={saveGroupsAction} reviewConfirm={reviewConfirm} submitLabel={tr.cgSaveGroups} okText={okText}>
                        {hidden}
                        <GroupsEditor
                          key={rowsKey(e.groups)}
                          initial={e.groups ?? []}
                          ticketTypes={e.ticketTypes.map((tt) => ({ id: tt.id, name: pick(tr.lang, tt.name, tt.nameMy) }))}
                          labels={{
                            name: tr.cgGroupName, nameMy: tr.cgGroupNameMy, color: tr.cgColor, noColor: tr.cgNoColor, ticketTypes: tr.cgGroupTickets, noTicketTypes: tr.cgNoTicketTypes,
                            add: tr.cgAddGroup, remove: tr.remove, up: tr.moveUp, empty: tr.nothingYet, full: tr.cgGroupsFull,
                          }}
                        />
                      </ActionForm>
                    </div>
                    <h3>{tr.cgDays}</h3>
                    <div className="card">
                      <p className="muted">{tr.cgDaysHint}</p>
                      <ActionForm action={saveDayNotesAction} reviewConfirm={reviewConfirm} submitLabel={tr.cgSaveDays} okText={okText} errorText={{ needsText: tr.cgDayNeedsText, outsideNotConfirmed: tr.cgDayOutsideConfirm }}>
                        {hidden}
                        <input type="hidden" name="days" value={JSON.stringify(eventDays)} />
                        <input type="hidden" name="outside" value={JSON.stringify(outsideNotes.map((n) => n.day))} />
                        {outsideNotes.length > 0 && (
                          <div className="error">
                            <p>{tr.cgDayOutside}</p>
                            <ul className="fine-list">
                              {outsideNotes.map((n) => <li key={n.day}><strong>{dayLabel(n.day)}</strong>{n.title ? ` · ${pick(tr.lang, n.title, n.titleMy)}` : ''}: {pick(tr.lang, n.body, n.bodyMy)}</li>)}
                            </ul>
                            <label className="check"><input type="checkbox" name="removeOutside" /> {tr.cgDayOutsideRemove}</label>
                          </div>
                        )}
                        {eventDays.map((d) => {
                          const n = (e.dayNotes ?? []).find((x) => x.day === d);
                          return (
                            <div key={d} className="card inset">
                              <h4>{dayLabel(d)}</h4>
                              <div className="grid">
                                <div className="field"><label>{tr.cgDayTitle}</label><input name={`title_${d}`} maxLength={120} defaultValue={n?.title ?? ''} /></div>
                                <div className="field"><label>{tr.cgDayTitleMy}</label><input name={`titleMy_${d}`} lang="my" maxLength={120} defaultValue={n?.titleMy ?? ''} /></div>
                                <div className="field" style={{ gridColumn: '1 / -1' }}><label>{tr.cgDayBody}</label><textarea name={`body_${d}`} maxLength={1000} defaultValue={n?.body ?? ''} style={{ minHeight: 70 }} /></div>
                                <div className="field" style={{ gridColumn: '1 / -1' }}><label>{tr.cgDayBodyMy}</label><textarea name={`bodyMy_${d}`} lang="my" maxLength={1000} defaultValue={n?.bodyMy ?? ''} style={{ minHeight: 70 }} /></div>
                              </div>
                            </div>
                          );
                        })}
                      </ActionForm>
                    </div>
                    <h3>{tr.cgInfo}</h3>
                    <div className="card">
                      <p className="muted">{tr.cgInfoHint}</p>
                      <ActionForm action={saveInfoCardsAction} reviewConfirm={reviewConfirm} submitLabel={tr.cgSaveCards} okText={okText} errorText={{ phoneNeedsLabel: tr.cgPhoneLabelRequired }}>
                        {hidden}
                        <InfoCardsEditor
                          key={rowsKey(e.infoCards)}
                          initial={e.infoCards ?? []}
                          lang={tr.lang}
                          labels={{
                            starter: tr.cgStarter, addBlank: tr.cgAddBlank, addEmergency: tr.cgAddEmergency, addTeam: tr.cgAddTeam, full: tr.cgCardsFull,
                            icon: tr.cgIcon, icons: iconLabels, title: tr.cgCardTitle, titleMy: tr.cgCardTitleMy, body: tr.cgCardBody, bodyMy: tr.cgCardBodyMy,
                            visibleToAll: tr.cgVisibleAll, teamNote: tr.cgTeamNote, emergencyTag: tr.cgEmergencyTag, teamTag: tr.cgTeamTag,
                            phones: tr.cgPhones, phoneLabel: tr.cgPhoneLabel, phoneLabelMy: tr.cgPhoneLabelMy, phoneNumber: tr.cgPhoneNumber, phoneLabelRequired: tr.cgPhoneLabelRequired, phoneNumberRequired: tr.cgPhoneNumberRequired, phoneNumberBad: tr.cgPhoneNumberBad, addPhone: tr.cgAddPhone,
                            remove: tr.remove, up: tr.moveUp, empty: tr.nothingYet,
                          }}
                        />
                      </ActionForm>
                    </div>
                  </>
                )}
              </section>
            )}
            {sec.kind === 'performers' && communitySection}
            </Fragment>
          ))}

          <h2>{tr.save}</h2>
          <div className="card">
            <ActionForm action={updateEventAction} reviewConfirm={reviewConfirm} submitLabel={tr.save} id="event-main-form" scrollResult okText={okText}>
              {hidden}
              <EventFields tr={tr} categories={categories} event={e} />
            </ActionForm>
          </div>
        </>
      )}

      {closed && communitySection}

      {e.status === 'PUBLISHED' && (
        <section>
          <h2>{tr.checkin}</h2>
          <div className="card">
            <p className="muted">{tr.checkinHint}</p>
            {crewAppUrl && (
              <p>{tr.crewAppHint} <a href={crewAppUrl} target="_blank" rel="noreferrer">{crewAppUrl}</a></p>
            )}
            <h3>{tr.liveAttendance}</h3>
            <AttendanceLive initial={attendance} load={loadAttendance} labels={crewLabels} lang={tr.lang} />
          </div>
          {codes && (
            <>
              <h3>{tr.crewCodes}</h3>
              {codes.length === 0 ? (
                <div className="card"><p className="muted">{tr.noCodes}</p></div>
              ) : (
                <div className="table-card">
                  <table>
                      <thead><tr><th>{tr.crewCodeLabel}</th><th>{tr.crewGate}</th><th>{tr.devices}</th><th>{tr.expires}</th><th>{tr.status}</th><th /></tr></thead>
                      <tbody>
                        {codes.map((c) => (
                          <tr key={c.id}>
                            <td>{c.label}</td>
                            <td>{c.gate ?? '—'}</td>
                            <td>{c.devices}</td>
                            <td>{fmtDate(c.expiresAt, tr.lang)}</td>
                            <td><span className={`badge ${c.active ? 'PUBLISHED' : 'CANCELLED'}`}>{c.active ? tr.active : tr.inactive}</span></td>
                            <td>
                              {c.active && (
                                <ActionForm action={revokeCrewCodeAction} submitLabel={tr.revoke} variant="danger" confirm={tr.revokeConfirm} okText={{ revoked: tr.saved }}>
                                  {hidden}
                                  <input type="hidden" name="codeId" value={c.id} />
                                </ActionForm>
                              )}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                  </table>
                </div>
              )}
              <div className="card">
                <CrewCodeForm action={createCrewCodeAction} hidden={{ orgId, eventId: id }} labels={crewLabels} crewAppUrl={crewAppUrl} lang={tr.lang} />
              </div>
            </>
          )}
        </section>
      )}

      {streaming && !closed && codes && (
        <section>
          <h2>{tr.liveTitle}</h2>
          <LiveStudio orgId={orgId} eventId={id} initial={streaming} labels={tr.live} lang={tr.lang} />
        </section>
      )}

      <div className="section-head">
        <h2>{tr.attendees} ({attendees.length})</h2>
        {(attendees.length > 0 || groupFilter) && <a className="btn btn-outline" href={`/organizer/${orgId}/events/${id}/attendees.csv`}>{groupFilter ? tr.cgCsvAll : tr.downloadAttendees}</a>}
      </div>
      {guideOn && (e.groups ?? []).length > 0 && (
        <GroupFilter
          selected={groupFilter ?? ''}
          label={tr.cgFilterGroup}
          allLabel={tr.cgAllGroups}
          groups={(e.groups ?? []).map((g) => ({ value: g.id, label: pick(tr.lang, g.name, g.nameMy) }))}
        />
      )}
      {attendees.length === 0 ? (
        <div className="card"><p className="muted">{tr.noAttendees}</p></div>
      ) : (
        <div className="table-card">
          <table>
            <thead><tr><th>{tr.name}</th><th>{tr.phone}</th><th>{tr.ticketTypes}</th>{seatedList && <th>{tr.stSeat}</th>}{guideOn && <th>{tr.cgGuestGroups}</th>}<th>{tr.registeredAt}</th><th>{tr.status}</th></tr></thead>
            <tbody>
              {attendees.map((a) => (
                <tr key={a.id}>
                  <td>
                    {a.holder.displayName || a.shareName || a.guestName || '—'}
                    {a.guestOf && <div className="muted small">{tr.shGuestOf.replace('{name}', a.guestOf)}</div>}
                  </td>
                  <td>{a.holder.phone ?? a.holder.maskedPhone ?? '—'}</td>
                  <td>
                    {a.ticketType.name}
                    {a.isComplimentary && <> <span className="badge">{tr.compTag}</span></>}
                  </td>
                  {seatedList && <td>{pick(tr.lang, a.seatLabel, a.seatLabelMy) || '—'}</td>}
                  {guideOn && (
                    <td>
                      <TicketGroupsControl
                        key={a.id}
                        groupFilter={groupFilter}
                        orgId={orgId}
                        eventId={id}
                        ticketId={a.id}
                        groups={a.groups ?? []}
                        overridden={!!a.groupsOverridden}
                        allGroups={e.groups ?? []}
                        lang={tr.lang}
                        canEdit={canEditTiers && !closed}
                        editing={editingGuest === a.id}
                        labels={{ edit: tr.cgChangeGroups, save: tr.cgSaveGuest, reset: tr.cgResetGroups, byHand: tr.cgByHand, none: tr.cgNoGroup, close: tr.cgCloseGuest }}
                        okText={okText}
                      />
                    </td>
                  )}
                  <td>{fmtDate(a.createdAt, tr.lang)}</td>
                  <td>{a.status}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {!closed && (
        <div className="card">
          <ActionForm action={cancelEventAction} submitLabel={tr.cancelEvent} variant="danger" confirm={tr.confirmCancel} okText={okText}>{hidden}</ActionForm>
        </div>
      )}

      {!closed && (
        <SaveBar formId="event-main-form" label={tr.save} navy={awaitingSubmit} />
      )}
    </>
  );
}
