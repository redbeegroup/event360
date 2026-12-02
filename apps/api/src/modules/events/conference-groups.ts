import type { EventGroup, EventInfoCard } from '@prisma/client';
import type { PrismaService } from '../prisma/prisma.service';

export type GroupDto = { id: string; name: string; nameMy: string | null; color: string | null };
export type PhoneDto = { label: string; labelMy: string; number: string };
export type InfoCardDto = {
  id: string;
  kind: 'CARD' | 'EMERGENCY' | 'CONTACT';
  icon: string;
  title: string;
  titleMy: string | null;
  body: string | null;
  bodyMy: string | null;
  phones: PhoneDto[];
  isPublic: boolean;
};

export const toGroupDto = (g: Pick<EventGroup, 'id' | 'name' | 'nameMy' | 'color'>): GroupDto => ({ id: g.id, name: g.name, nameMy: g.nameMy, color: g.color });

/** Phones are stored as JSON; anything malformed is left out rather than failing the response. */
function toPhones(v: unknown): PhoneDto[] {
  if (!Array.isArray(v)) return [];
  return v.flatMap((p) => {
    const o = p as Record<string, unknown> | null;
    if (!o || typeof o.number !== 'string') return [];
    return [{ label: typeof o.label === 'string' ? o.label : '', labelMy: typeof o.labelMy === 'string' ? o.labelMy : '', number: o.number }];
  });
}

export function toInfoCardDto(r: Pick<EventInfoCard, 'id' | 'kind' | 'icon' | 'title' | 'titleMy' | 'body' | 'bodyMy' | 'phones' | 'isPublic'>): InfoCardDto {
  return { id: r.id, kind: r.kind, icon: r.icon, title: r.title, titleMy: r.titleMy, body: r.body, bodyMy: r.bodyMy, phones: toPhones(r.phones), isPublic: r.isPublic };
}

/**
 * The groups each ticket shows: its own links when an organizer set them by hand (groupsOverridden), else its
 * ticket type's. Two queries for any number of tickets. Ordered by the group's sortOrder, then name. Given `eventId`,
 * only that event's groups are ever returned (the write routes already enforce it; this keeps a stray link from showing).
 */
export async function effectiveGroups(
  prisma: Pick<PrismaService, 'ticketGroup' | 'ticketTypeGroup'>,
  tickets: { id: string; ticketTypeId: string; groupsOverridden: boolean }[],
  eventId?: string,
): Promise<Map<string, GroupDto[]>> {
  const out = new Map<string, GroupDto[]>();
  if (!tickets.length) return out;
  const overriddenIds = tickets.filter((t) => t.groupsOverridden).map((t) => t.id);
  const typeIds = [...new Set(tickets.filter((t) => !t.groupsOverridden).map((t) => t.ticketTypeId))];
  const [own, typed] = await Promise.all([
    overriddenIds.length ? prisma.ticketGroup.findMany({ where: { ticketId: { in: overriddenIds }, ...(eventId ? { group: { eventId } } : {}) }, select: { ticketId: true, group: true } }) : [],
    typeIds.length ? prisma.ticketTypeGroup.findMany({ where: { ticketTypeId: { in: typeIds }, ...(eventId ? { group: { eventId } } : {}) }, select: { ticketTypeId: true, group: true } }) : [],
  ]);
  const sort = (a: EventGroup, b: EventGroup) => a.sortOrder - b.sortOrder || a.name.localeCompare(b.name);
  const byTicket = new Map<string, EventGroup[]>();
  for (const r of own) byTicket.set(r.ticketId, [...(byTicket.get(r.ticketId) ?? []), r.group]);
  const byType = new Map<string, EventGroup[]>();
  for (const r of typed) byType.set(r.ticketTypeId, [...(byType.get(r.ticketTypeId) ?? []), r.group]);
  for (const t of tickets) {
    const list = (t.groupsOverridden ? byTicket.get(t.id) : byType.get(t.ticketTypeId)) ?? [];
    out.set(t.id, [...list].sort(sort).map(toGroupDto));
  }
  return out;
}
