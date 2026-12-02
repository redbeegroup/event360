import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import type { Prisma } from '@prisma/client';
import { randomUUID } from 'crypto';
import { PrismaService } from '../prisma/prisma.service';
import { effectiveGroups, toInfoCardDto } from './conference-groups';
import { DayNoteItemDto, GroupItemDto, InfoCardItemDto } from './conference.dto';
import { EventsService } from './events.service';

const YANGON_OFFSET_MS = 6.5 * 3600e3; // fixed +6:30
const yangonDay = (d: Date) => new Date(d.getTime() + YANGON_OFFSET_MS).toISOString().slice(0, 10);
const nz = (v: string | null | undefined) => (v === undefined || v === '' ? null : v); // "" is nothing entered
const guideOff = () => new ConflictException('The conference guide is switched off for this event');
const dupe = (ids: (string | undefined)[]) => {
  const given = ids.filter((x): x is string => !!x);
  return new Set(given).size !== given.length;
};

/**
 * Organizer editors for the conference guide: the switch, groups, day introductions, info cards, and per-ticket
 * groups. The session extras and the line-up live in EventsService (replaceSessions, replacePerformers).
 * Every write returns the staff event detail plus reReviewRequired, like the other list editors.
 */
@Injectable()
export class ConferenceGuideService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly events: EventsService,
  ) {}

  /** The event for the per-ticket groups: 404 / 409 as the list editors, and 409 while the guide is switched off. */
  private async guideEvent(orgId: string, id: string, orgVerified: boolean) {
    const r = await this.events.editableForLists(orgId, id, orgVerified);
    if (!r.event.conferenceGuide) throw guideOff();
    return r;
  }

  // ───────────── Switch ─────────────

  setSwitch(orgId: string, id: string, enabled: boolean, orgVerified: boolean) {
    return this.events.listEdit(orgId, id, orgVerified, false, async (tx, { needsReview: published, event }) => {
      let review = false;
      // Switching on makes whatever was entered while it was off public for the first time.
      if (enabled && !event.conferenceGuide && published) {
        const inEvent = { eventId: id };
        const [groups, notes, cards, extras, sGroups, sPerformers] = await Promise.all([
          tx.eventGroup.count({ where: inEvent }),
          tx.eventDayNote.count({ where: inEvent }),
          tx.eventInfoCard.count({ where: { ...inEvent, isPublic: true } }),
          tx.eventSession.count({
            where: {
              ...inEvent,
              OR: [{ doorsAt: { not: null } }, ...['kind', 'kindMy', 'dressCode', 'dressCodeMy', 'note', 'noteMy'].map((f) => ({ AND: [{ [f]: { not: null } }, { [f]: { not: '' } }] }))],
            },
          }),
          tx.sessionGroup.count({ where: { session: inEvent } }),
          tx.sessionPerformer.count({ where: { session: inEvent } }),
        ]);
        review = groups + notes + cards + extras + sGroups + sPerformers > 0;
      }
      const write = async () => {
        if (enabled !== event.conferenceGuide) await tx.event.update({ where: { id }, data: { conferenceGuide: enabled } });
      };
      return { review, write };
    });
  }

  // ───────────── Groups ─────────────

  replaceGroups(orgId: string, id: string, items: GroupItemDto[], orgVerified: boolean, dryRun = false) {
    return this.events.listEdit(orgId, id, orgVerified, dryRun, async (tx, { needsReview: published, event }) => {
      if (!event.conferenceGuide) throw guideOff();
      if (dupe(items.map((x) => x.id))) throw new BadRequestException('A group appears twice');
      const existing = await tx.eventGroup.findMany({ where: { eventId: id } });
      const byId = new Map(existing.map((g) => [g.id, g]));
      for (const x of items) if (x.id && !byId.has(x.id)) throw new BadRequestException('Unknown group');
      const typeIds = [...new Set(items.flatMap((x) => x.ticketTypeIds))];
      if (typeIds.length && (await tx.ticketType.count({ where: { id: { in: typeIds }, eventId: id } })) !== typeIds.length) throw new BadRequestException('Unknown ticket type');

      const keep = new Set(items.map((x) => x.id).filter((x): x is string => !!x));
      const changed =
        existing.some((g) => !keep.has(g.id)) ||
        items.some((x) => {
          const g = x.id ? byId.get(x.id) : null;
          return !g || g.name !== x.name || nz(g.nameMy) !== nz(x.nameMy) || nz(g.color) !== nz(x.color);
        });

      const rows = items.map((x, sortOrder) => ({ ...x, rowId: x.id ?? randomUUID(), sortOrder }));
      const write = async () => {
        await tx.eventGroup.deleteMany({ where: { eventId: id, id: { notIn: [...keep] } } });
        for (const r of rows) {
          const data = { name: r.name, nameMy: nz(r.nameMy), color: nz(r.color), sortOrder: r.sortOrder };
          if (r.id) await tx.eventGroup.update({ where: { id: r.id }, data });
          else await tx.eventGroup.create({ data: { ...data, id: r.rowId, eventId: id } });
        }
        await tx.ticketTypeGroup.deleteMany({ where: { groupId: { in: rows.map((r) => r.rowId) } } });
        await tx.ticketTypeGroup.createMany({ data: rows.flatMap((r) => [...new Set(r.ticketTypeIds)].map((ticketTypeId) => ({ ticketTypeId, groupId: r.rowId }))) });
      };
      return { review: published && changed, write };
    });
  }

  // ───────────── Day introductions ─────────────

  replaceDayNotes(orgId: string, id: string, items: DayNoteItemDto[], orgVerified: boolean, dryRun = false) {
    return this.events.listEdit(orgId, id, orgVerified, dryRun, async (tx, { event }) => {
      if (!event.conferenceGuide) throw guideOff();
      const first = yangonDay(event.startsAt);
      const last = yangonDay(event.endsAt);
      for (const x of items) {
        if (new Date(`${x.day}T00:00:00Z`).toISOString().slice(0, 10) !== x.day) throw new BadRequestException(`"${x.day}" is not a date`);
        if (x.day < first || x.day > last) throw new BadRequestException(`"${x.day}" is outside the event's dates`);
      }
      if (dupe(items.map((x) => x.day))) throw new BadRequestException('A day appears twice');
      const write = async () => {
        await tx.eventDayNote.deleteMany({ where: { eventId: id } });
        await tx.eventDayNote.createMany({
          data: items.map((x) => ({ eventId: id, day: new Date(`${x.day}T00:00:00Z`), title: nz(x.title), titleMy: nz(x.titleMy), body: x.body, bodyMy: nz(x.bodyMy) })),
        });
      };
      return { review: false, write }; // day introductions never send an event back to review
    });
  }

  // ───────────── Info cards ─────────────

  replaceInfoCards(orgId: string, id: string, items: InfoCardItemDto[], orgVerified: boolean, dryRun = false) {
    return this.events.listEdit(orgId, id, orgVerified, dryRun, async (tx, { needsReview: published, event }) => {
      if (!event.conferenceGuide) throw guideOff();
      if (dupe(items.map((x) => x.id))) throw new BadRequestException('A card appears twice');
      if (items.filter((x) => x.kind === 'EMERGENCY').length > 1) throw new BadRequestException('Only one emergency card');
      if (items.filter((x) => x.kind === 'CONTACT').length > 1) throw new BadRequestException('Only one event-team card');
      if (items.some((x) => x.kind === 'CONTACT' && x.isPublic)) throw new BadRequestException('The event-team card is for ticket holders only');
      const existing = await tx.eventInfoCard.findMany({ where: { eventId: id }, orderBy: { sortOrder: 'asc' } });
      const have = new Set(existing.map((c) => c.id));
      for (const x of items) if (x.id && !have.has(x.id)) throw new BadRequestException('Unknown card');

      // What the public sees: the public cards, in order. Any difference there sends the event back to review.
      const sig = (c: { id: string; kind: string; icon: string; title: string; titleMy: string | null; body: string | null; bodyMy: string | null; phones: { label: string; labelMy: string; number: string }[] }) =>
        JSON.stringify([c.id, c.kind, c.icon, c.title, c.titleMy, c.body, c.bodyMy, c.phones]);
      const before = existing.filter((c) => c.isPublic).map((c) => sig({ ...toInfoCardDto(c), titleMy: nz(c.titleMy), body: nz(c.body), bodyMy: nz(c.bodyMy) }));
      const phonesOf = (x: InfoCardItemDto) => x.phones.map((p) => ({ label: p.label, labelMy: p.labelMy ?? '', number: p.number }));
      const after = items
        .filter((x) => x.isPublic)
        .map((x) => sig({ id: x.id ?? 'new', kind: x.kind, icon: x.icon, title: x.title, titleMy: nz(x.titleMy), body: nz(x.body), bodyMy: nz(x.bodyMy), phones: phonesOf(x) }));
      const changed = before.length !== after.length || before.some((s, i) => s !== after[i]);

      const keep = items.map((x) => x.id).filter((x): x is string => !!x);
      const write = async () => {
        await tx.eventInfoCard.deleteMany({ where: { eventId: id, id: { notIn: keep } } });
        for (const [sortOrder, x] of items.entries()) {
          const data = {
            kind: x.kind,
            icon: x.icon,
            title: x.title,
            titleMy: nz(x.titleMy),
            body: nz(x.body),
            bodyMy: nz(x.bodyMy),
            phones: phonesOf(x) as Prisma.InputJsonValue,
            isPublic: x.isPublic,
            sortOrder,
          };
          if (x.id) await tx.eventInfoCard.update({ where: { id: x.id }, data });
          else await tx.eventInfoCard.create({ data: { ...data, eventId: id } });
        }
      };
      return { review: published && changed, write };
    });
  }

  // ───────────── Per-ticket groups ─────────────

  private async ticketOf(orgId: string, eventId: string, ticketId: string) {
    await this.guideEvent(orgId, eventId, true);
    const t = await this.prisma.ticket.findFirst({ where: { id: ticketId, ticketType: { eventId } }, select: { id: true, ticketTypeId: true } });
    if (!t) throw new NotFoundException('Ticket not found');
    return t;
  }

  /** Moves one person: this ticket's groups are then its own, whatever its ticket type says. */
  async setTicketGroups(orgId: string, eventId: string, ticketId: string, groupIds: string[]) {
    const t = await this.ticketOf(orgId, eventId, ticketId);
    const ids = [...new Set(groupIds)];
    if (ids.length && (await this.prisma.eventGroup.count({ where: { id: { in: ids }, eventId } })) !== ids.length) throw new BadRequestException('Unknown group');
    await this.prisma.$transaction([
      this.prisma.ticket.update({ where: { id: t.id }, data: { groupsOverridden: true } }),
      this.prisma.ticketGroup.deleteMany({ where: { ticketId: t.id } }),
      this.prisma.ticketGroup.createMany({ data: ids.map((groupId) => ({ ticketId: t.id, groupId })) }),
    ]);
    return this.ticketGroups(t.id, t.ticketTypeId, true);
  }

  /** Back to the ticket type's groups. */
  async resetTicketGroups(orgId: string, eventId: string, ticketId: string) {
    const t = await this.ticketOf(orgId, eventId, ticketId);
    await this.prisma.$transaction([
      this.prisma.ticketGroup.deleteMany({ where: { ticketId: t.id } }),
      this.prisma.ticket.update({ where: { id: t.id }, data: { groupsOverridden: false } }),
    ]);
    return this.ticketGroups(t.id, t.ticketTypeId, false);
  }

  private async ticketGroups(ticketId: string, ticketTypeId: string, groupsOverridden: boolean) {
    const m = await effectiveGroups(this.prisma, [{ id: ticketId, ticketTypeId, groupsOverridden }]);
    return { ticketId, groups: m.get(ticketId) ?? [], groupsOverridden };
  }
}
