/**
 * Table ticket sharing, read side: what door staff are shown (the table count, the name line of a sent place, its
 * host, search by the typed name, table keys in the offline list) and what organizers see (the typed name, "guest
 * of", a masked number for a hosted guest). Real PostgreSQL; assertions only on this suite's own rows. Skipped when
 * DATABASE_URL is not set.
 */
import { JwtService } from "@nestjs/jwt";
import { PrismaClient } from "@prisma/client";
import { maskPhone } from "../src/common/util";
import { normalizeMyanmarPhone } from "../src/modules/auth/phone";
import { CheckinService } from "../src/modules/checkin/checkin.service";
import { MediaService } from "../src/modules/media/media.module";
import { EventSeatsService } from "../src/modules/seating/event-seats.service";
import { SmsService } from "../src/modules/notifications/sms.service";
import { TicketTokenService } from "../src/modules/tickets/ticket-token.service";
import { bootSharing, type H, type SharingCtx } from "./sharing-fixture";
import { uniquePhone } from "./unique-phone";

const run = process.env.DATABASE_URL ? describe : describe.skip;
jest.setTimeout(180_000);

/** The keys of a door ticket view and of a manifest ticket as they were before sharing. */
const VIEW_KEYS = [
  "id",
  "code",
  "status",
  "holderName",
  "phoneLast4",
  "seat",
  "seatMy",
  "isComplimentary",
  "ticketType",
  "checkedIn",
  "groups",
];
const MANIFEST_KEYS = [
  "eventId",
  "generatedAt",
  "publicKey",
  "ticketTypes",
  "groups",
  "tickets",
];
const MANIFEST_TICKET_KEYS = [
  "id",
  "code",
  "tt",
  "v",
  "status",
  "holderName",
  "phoneLast4",
  "seat",
  "seatMy",
  "checkedInAt",
  "groupIds",
];
const CSV_HEADER =
  "ticket,holder,phone,ticket_type,price_mmk,status,order,order_status,promo_code,discount,purchased_at_mmt,checked_in_at_mmt,gate,transfers,complimentary,seat";

run("Sharing: door and organizer views", () => {
  let ctx: SharingCtx;
  beforeAll(async () => {
    ctx = await bootSharing();
    // SMS off for these sends (no text is asked); never a real send
    const sms = ctx.app.get(SmsService);
    jest
      .spyOn(sms, "send")
      .mockImplementation(async () => ({
        messageId: "m",
        status: "Accepted",
        network: "MPT",
      }));
  });
  afterAll(async () => {
    jest.restoreAllMocks();
    await ctx?.close();
  });

  const crew = (eventId: string) => `/v1/crew/events/${eventId}`;
  const org = (eventId: string) =>
    `/v1/organizations/${ctx.orgId}/events/${eventId}`;
  const places = (eventId: string) => `/v1/me/events/${eventId}/places`;
  const send = (
    h: H,
    eventId: string,
    list: { ticketId: string; phone: string; name?: string }[],
  ) =>
    ctx.http
      .post(`${places(eventId)}/send`)
      .set(h.h)
      .send({ places: list })
      .expect(200);
  const named = (h: H, name: string) =>
    ctx.prisma.user.update({
      where: { id: h.user.id },
      data: { displayName: name },
    });
  const qrOf = async (ticketId: string) => {
    const t = await ctx.prisma.ticket.findUniqueOrThrow({
      where: { id: ticketId },
      include: { ticketType: { select: { eventId: true } } },
    });
    return ctx.app
      .get(TicketTokenService)
      .sign({
        tid: t.id,
        eid: t.ticketType.eventId,
        tt: t.ticketTypeId,
        v: t.qrVersion,
      });
  };
  const scan = async (eventId: string, ticketId: string) =>
    (
      await ctx.http
        .post(`${crew(eventId)}/scan`)
        .set(ctx.C)
        .send({ qr: await qrOf(ticketId) })
        .expect(200)
    ).body;
  const search = async (
    eventId: string,
    q: string,
    h: Record<string, string> = ctx.C,
  ) =>
    (
      await ctx.http
        .get(`${crew(eventId)}/search`)
        .query({ q })
        .set(h)
        .expect(200)
    ).body as any[];
  const code = (id: string) => id.slice(0, 8);
  /** A direct sale of `seats` to a new buyer; its ticket ids. */
  const directSale = async (eventId: string, seats: string[]) => {
    const r = await ctx.http
      .post(`${org(eventId)}/seating/direct-sales`)
      .set(ctx.O)
      .send({
        seats,
        phone: uniquePhone(),
        buyerName: "Walk In",
        amountMmk: 10_000,
        method: "CASH",
      })
      .expect(201);
    return (
      await ctx.prisma.ticket.findMany({
        where: { orderId: r.body.orderId as string },
      })
    ).map((t) => t.id);
  };
  const last4 = (phone: string) => normalizeMyanmarPhone(phone)!.slice(-4);

  it("scan shows the table count", async () => {
    const T = await ctx.tableEvent();
    for (const id of T.places.slice(0, 4))
      expect((await scan(T.eventId, id)).result).toBe("ACCEPTED");
    const fifth = await scan(T.eventId, T.places[4]);
    expect(fifth.result).toBe("ACCEPTED");
    expect(fifth.ticket.table).toEqual({
      key: "T:12",
      label: "12",
      labelMy: "12",
      arrived: 5,
      places: 10,
    });

    // Lookup and undo agree
    const [found] = await search(T.eventId, code(T.places[4]));
    expect(found.table).toEqual(fifth.ticket.table);
    const undo = (
      await ctx.http
        .post(`${crew(T.eventId)}/tickets/${T.places[4]}/undo`)
        .set(ctx.C)
        .expect(200)
    ).body;
    expect(undo.ticket.table).toEqual({
      key: "T:12",
      label: "12",
      labelMy: "12",
      arrived: 4,
      places: 10,
    });
    // A repeat scan answers the same count
    const again = await scan(T.eventId, T.places[0]);
    expect(again.result).toBe("ALREADY_CHECKED_IN");
    expect(again.ticket.table.arrived).toBe(4);

    // A table sold by the seat counts its live places; a row seat has no table
    const [vip] = await directSale(T.eventId, ["V:A:1"]);
    const v = await scan(T.eventId, vip);
    expect(v.ticket.table).toEqual({
      key: "V:A",
      label: "A",
      labelMy: "A",
      arrived: 1,
      places: 1,
    });
    const [row] = await directSale(T.eventId, ["S:1:1"]);
    const r = await scan(T.eventId, row);
    expect(r.result).toBe("ACCEPTED");
    expect("table" in r.ticket).toBe(false);
    expect(Object.keys(r.ticket)).toEqual(VIEW_KEYS);
  });

  it("the door's name line for a sent place", async () => {
    const T = await ctx.tableEvent();
    await named(T.host, `Host ${ctx.tag}`);
    const [G1, G2, G3] = [
      await ctx.login(),
      await ctx.login(),
      await ctx.login(),
    ];
    await named(G2, `Profile ${ctx.tag}`);
    await send(T.host, T.eventId, [
      { ticketId: T.places[0], phone: G1.phone, name: `Typed ${ctx.tag}` },
      { ticketId: T.places[1], phone: G2.phone, name: "Not shown" },
      { ticketId: T.places[2], phone: G3.phone },
    ]);
    const a = await scan(T.eventId, T.places[0]);
    expect(a.result).toBe("ACCEPTED");
    expect(a.ticket.holderName).toBe(`Typed ${ctx.tag}`);
    expect(a.ticket.hostName).toBe(`Host ${ctx.tag}`);
    expect(a.ticket.phoneLast4).toBe(last4(G1.phone)); // the door keeps today's data
    expect(Object.keys(a.ticket)).toEqual([...VIEW_KEYS, "table", "hostName"]);
    const b = await scan(T.eventId, T.places[1]);
    expect(b.ticket.holderName).toBe(`Profile ${ctx.tag}`);
    expect(b.ticket.hostName).toBe(`Host ${ctx.tag}`);
    const c = await scan(T.eventId, T.places[2]);
    expect(c.ticket.holderName).toBe(`•••• ${last4(G3.phone)}`);

    // An unsent place: today's keys plus its table only; an event without tables: today's keys exactly
    const own = await scan(T.eventId, T.places[3]);
    expect(own.ticket.holderName).toBe(`Host ${ctx.tag}`);
    expect(Object.keys(own.ticket)).toEqual([...VIEW_KEYS, "table"]);
    const free = await ctx.freeEvent(4);
    const B = await ctx.login();
    await ctx.http
      .post(`/v1/events/${free.eventId}/registrations`)
      .set(B.h)
      .send({ ticketTypeId: free.ttId, quantity: 1 })
      .expect(201);
    const [bt] = await ctx.prisma.ticket.findMany({
      where: { holderUserId: B.user.id, ticketType: { eventId: free.eventId } },
    });
    expect(Object.keys((await scan(free.eventId, bt.id)).ticket)).toEqual(
      VIEW_KEYS,
    );

    // A host with no profile name: masked
    const T2 = await ctx.tableEvent();
    const G4 = await ctx.login();
    await send(T2.host, T2.eventId, [
      { ticketId: T2.places[0], phone: G4.phone, name: "Ko Ko" },
    ]);
    expect((await scan(T2.eventId, T2.places[0])).ticket.hostName).toBe(
      `•••• ${last4(T2.host.phone)}`,
    );

    // A guest ticket sent on: the typed name, " · Complimentary · <label>"; host = the guest the organizer named
    const CG = await ctx.login();
    const comp = await ctx.compTable(CG.phone);
    const G5 = await ctx.login();
    await send(CG, comp.eventId, [
      {
        ticketId: comp.places[0],
        phone: G5.phone,
        name: `Comp typed ${ctx.tag}`,
      },
    ]);
    const d = await scan(comp.eventId, comp.places[0]);
    expect(d.ticket.holderName).toBe(
      `Comp typed ${ctx.tag} · Complimentary · VIP`,
    );
    expect(d.ticket.hostName).toBe("Daw Mya");
    const plain = await scan(comp.eventId, comp.places[1]);
    expect(plain.ticket.holderName).toBe("Daw Mya · Complimentary · VIP");
    expect("hostName" in plain.ticket).toBe(false);

    // Recent check-ins use the same name for a sent place
    const stats = (
      await ctx.http
        .get(`${crew(T.eventId)}/stats`)
        .set(ctx.C)
        .expect(200)
    ).body;
    const recent = (id: string) =>
      stats.recent.find((x: any) => x.ticket.id === id).ticket.holderName;
    expect(recent(T.places[0])).toBe(`Typed ${ctx.tag}`);
    expect(recent(T.places[2])).toBe(`•••• ${last4(G3.phone)}`);

    // Volunteer devices (event code) get exactly what invited crew get
    const cc = await ctx.http
      .post(`${org(T.eventId)}/crew-codes`)
      .set(ctx.O)
      .send({ label: "Volunteers" })
      .expect(201);
    const red = await ctx.http
      .post("/v1/crew/redeem")
      .send({ code: cc.body.code, deviceName: "Phone" })
      .expect(200);
    const V = { Authorization: `Bearer ${red.body.accessToken}` };
    expect(await search(T.eventId, code(T.places[0]), V)).toEqual(
      await search(T.eventId, code(T.places[0])),
    );
  });

  it("door search finds the typed name", async () => {
    const T = await ctx.tableEvent();
    const G = await ctx.login();
    await send(T.host, T.eventId, [
      {
        ticketId: T.places[5],
        phone: G.phone,
        name: `Mg Searchable ${ctx.tag}`,
      },
    ]);
    const found = await search(T.eventId, `searchable ${ctx.tag}`);
    expect(found.map((x) => x.id)).toEqual([T.places[5]]);
    expect(found[0].holderName).toBe(`Mg Searchable ${ctx.tag}`);
    // Never a full number
    expect(JSON.stringify(found)).not.toContain(
      normalizeMyanmarPhone(G.phone)!.slice(3),
    );
    expect(JSON.stringify(found)).not.toContain(
      normalizeMyanmarPhone(T.host.phone)!.slice(3),
    );
    // Today's limits
    expect(await search(T.eventId, "S")).toEqual([]);
  });

  it("manifest carries table keys", async () => {
    const T = await ctx.tableEvent();
    const [row] = await directSale(T.eventId, ["S:1:2"]);
    await scan(T.eventId, T.places[0]);
    const m = (
      await ctx.http
        .get(`${crew(T.eventId)}/manifest`)
        .set(ctx.C)
        .expect(200)
    ).body;
    expect(Object.keys(m)).toEqual([...MANIFEST_KEYS, "tables"]);
    expect(m.tables).toEqual([
      { key: "T:12", label: "12", labelMy: "12", places: 10 },
    ]);
    for (const id of T.places) {
      const t = m.tickets.find((x: any) => x.id === id);
      expect(Object.keys(t)).toEqual([...MANIFEST_TICKET_KEYS, "tableKey"]);
      expect(t.tableKey).toBe("T:12");
    }
    expect(Object.keys(m.tickets.find((x: any) => x.id === row))).toEqual(
      MANIFEST_TICKET_KEYS,
    );

    // An event without tables: the manifest as before
    const free = await ctx.freeEvent(4);
    const B = await ctx.login();
    await ctx.http
      .post(`/v1/events/${free.eventId}/registrations`)
      .set(B.h)
      .send({ ticketTypeId: free.ttId, quantity: 2 })
      .expect(201);
    const f = (
      await ctx.http
        .get(`${crew(free.eventId)}/manifest`)
        .set(ctx.C)
        .expect(200)
    ).body;
    expect(Object.keys(f)).toEqual(MANIFEST_KEYS);
    expect(f.tickets).toHaveLength(2);
    for (const t of f.tickets)
      expect(Object.keys(t)).toEqual(MANIFEST_TICKET_KEYS);
  });

  it("organizers see a hosted guest's number masked", async () => {
    const T = await ctx.tableEvent();
    await named(T.host, `Host Org ${ctx.tag}`);
    const G = await ctx.login();
    await send(T.host, T.eventId, [
      { ticketId: T.places[0], phone: G.phone, name: `Ma Typed ${ctx.tag}` },
    ]);
    const gPhone = normalizeMyanmarPhone(G.phone)!;
    const hPhone = normalizeMyanmarPhone(T.host.phone)!;

    // Attendees: the hosted row masked with the typed name and its host; the host's own rows as today
    const att = (
      await ctx.http
        .get(`${org(T.eventId)}/attendees`)
        .set(ctx.O)
        .expect(200)
    ).body as any[];
    const hosted = att.find((r) => r.id === T.places[0]);
    // An older organizer app strips non-digits from holder.phone: a masked number goes in maskedPhone instead
    expect(hosted.holder.phone).toBeNull();
    expect(hosted.holder.maskedPhone).toBe(maskPhone(gPhone));
    expect(Object.keys(hosted.holder)).toEqual(["id", "displayName", "phone", "maskedPhone"]);
    expect(hosted.shareName).toBe(`Ma Typed ${ctx.tag}`);
    expect(hosted.guestOf).toBe(`Host Org ${ctx.tag}`);
    const own = att.find((r) => r.id === T.places[1]);
    expect(own.holder.phone).toBe(hPhone);
    expect("maskedPhone" in own.holder).toBe(false);
    expect("shareName" in own || "guestOf" in own).toBe(false);
    expect(JSON.stringify(att)).not.toContain(gPhone);

    // CSV: holder = the typed name, a trailing guest_of column
    const csv = (
      await ctx.http
        .get(`${org(T.eventId)}/attendees.csv`)
        .set(ctx.O)
        .expect(200)
    ).text as string;
    const lines = csv.replace(/^﻿/, "").split("\r\n");
    expect(lines[0]).toBe(`${CSV_HEADER},guest_of`);
    const line = lines.find((l) =>
      l.startsWith(`"${code(T.places[0]).toUpperCase()}"`),
    )!;
    expect(
      line.startsWith(
        `"${code(T.places[0]).toUpperCase()}","Ma Typed ${ctx.tag}","${maskPhone(gPhone)}"`,
      ),
    ).toBe(true);
    expect(line.endsWith(`,"Host Org ${ctx.tag}"`)).toBe(true);
    expect(
      lines
        .find((l) => l.startsWith(`"${code(T.places[1]).toUpperCase()}"`))!
        .endsWith(',""'),
    ).toBe(true);
    expect(csv).not.toContain(gPhone);

    // An event without sharing: today's header
    const free = await ctx.freeEvent(4);
    const B = await ctx.login();
    await ctx.http
      .post(`/v1/events/${free.eventId}/registrations`)
      .set(B.h)
      .send({ ticketTypeId: free.ttId, quantity: 1 })
      .expect(201);
    const plain = (
      await ctx.http
        .get(`${org(free.eventId)}/attendees.csv`)
        .set(ctx.O)
        .expect(200)
    ).text as string;
    expect(plain.replace(/^﻿/, "").split("\r\n")[0]).toBe(CSV_HEADER);
    const plainAtt = (
      await ctx.http
        .get(`${org(free.eventId)}/attendees`)
        .set(ctx.O)
        .expect(200)
    ).body as any[];
    expect(Object.keys(plainAtt[0])).toEqual([
      "id",
      "status",
      "createdAt",
      "seatLabel",
      "seatLabelMy",
      "isComplimentary",
      "guestName",
      "ticketType",
      "holder",
    ]);

    // Guest tickets: a sent comp shows the typed name, its host, a masked number; print data the typed name
    const CG = await ctx.login();
    const comp = await ctx.compTable(CG.phone);
    const G2 = await ctx.login();
    await send(CG, comp.eventId, [
      {
        ticketId: comp.places[0],
        phone: G2.phone,
        name: `Comp Typed ${ctx.tag}`,
      },
    ]);
    const guests = (
      await ctx.http
        .get(`${org(comp.eventId)}/seating/guests`)
        .set(ctx.O)
        .expect(200)
    ).body as any[];
    const sent = guests.find((g) => g.id === comp.places[0]);
    expect(sent.guestName).toBe(`Comp Typed ${ctx.tag}`);
    expect(sent.hostName).toBe("Daw Mya");
    expect(sent.phone).toBe(maskPhone(normalizeMyanmarPhone(G2.phone)));
    const kept = guests.find((g) => g.id === comp.places[1]);
    expect(kept.guestName).toBe("Daw Mya");
    expect("hostName" in kept).toBe(false);
    const print = (
      await ctx.http
        .get(`${org(comp.eventId)}/seating/comps/print`)
        .query({ ids: comp.places.slice(0, 2).join(",") })
        .set(ctx.O)
        .expect(200)
    ).body;
    expect(
      print.tickets.find((t: any) => t.id === comp.places[0]).guestName,
    ).toBe(`Comp Typed ${ctx.tag}`);
    expect(
      print.tickets.find((t: any) => t.id === comp.places[1]).guestName,
    ).toBe("Daw Mya");
  });

  /**
   * Query cost of an accepted scan, counted with Prisma query logging on a service of its own (warm: the event's table
   * outlines are cached). 17 is what an accepted scan made before table sharing (measured on that code): a ticket not
   * at a table makes exactly that, a table ticket one more (the count), a sent place at a table two more (+ its host).
   */
  describe("door cost", () => {
    let db: PrismaClient;
    let svc: CheckinService;
    let n = 0;
    const BEFORE = 17;
    beforeAll(async () => {
      db = new PrismaClient({ log: [{ emit: "event", level: "query" }] });
      (db as unknown as { $on: (e: "query", f: () => void) => void }).$on(
        "query",
        () => n++,
      );
      svc = new CheckinService(
        db as never,
        ctx.app.get(TicketTokenService),
        ctx.app.get(JwtService),
        ctx.app.get(MediaService),
        ctx.app.get(EventSeatsService),
      );
    });
    afterAll(async () => {
      await db?.$disconnect();
    });
    const counted = async <T>(f: () => Promise<T>) => {
      n = 0;
      const r = await f();
      return { r, n };
    };
    const actor = () => ({ userId: ctx.ownerId });

    it("an accepted scan costs what it did before, at most two queries more at a table", async () => {
      const T = await ctx.tableEvent();
      const rows = await directSale(T.eventId, ["S:1:5", "S:1:6"]);
      const free = await ctx.freeEvent(4);
      const B = await ctx.login();
      await ctx.http
        .post(`/v1/events/${free.eventId}/registrations`)
        .set(B.h)
        .send({ ticketTypeId: free.ttId, quantity: 1 })
        .expect(201);
      const [ga] = await ctx.prisma.ticket.findMany({
        where: {
          holderUserId: B.user.id,
          ticketType: { eventId: free.eventId },
        },
      });
      const G = await ctx.login();
      await send(T.host, T.eventId, [
        { ticketId: T.places[1], phone: G.phone, name: "Cost" },
      ]);
      await svc.scan(actor(), T.eventId, await qrOf(rows[1]), {}, false); // warms the event's outlines

      const a = await counted(async () =>
        svc.scan(actor(), free.eventId, await qrOf(ga.id), {}, false),
      );
      const b = await counted(async () =>
        svc.scan(actor(), T.eventId, await qrOf(rows[0]), {}, false),
      );
      const c = await counted(async () =>
        svc.scan(actor(), T.eventId, await qrOf(T.places[0]), {}, false),
      );
      const d = await counted(async () =>
        svc.scan(actor(), T.eventId, await qrOf(T.places[1]), {}, false),
      );
      for (const x of [a, b, c, d]) expect(x.r.result).toBe("ACCEPTED");
      expect(c.r.ticket).toHaveProperty("table");
      expect(d.r.ticket).toHaveProperty("hostName");
      // qrOf reads the ticket once through the app's client, which is not counted
      expect([a.n, b.n, c.n, d.n]).toEqual([
        BEFORE,
        BEFORE,
        BEFORE + 1,
        BEFORE + 2,
      ]);
    });

    it("a sync batch computes the tables once", async () => {
      const T = await ctx.tableEvent();
      const batch = async (ids: string[]) =>
        Promise.all(
          ids.map(async (id, i) => ({
            clientId: `c${i}`,
            qr: await qrOf(id),
            scannedAt: new Date(Date.now() - 1000 + i).toISOString(),
          })),
        );
      await svc.scan(actor(), T.eventId, await qrOf(T.places[9]), {}, false); // warm
      const two = await batch(T.places.slice(0, 2));
      const four = await batch(T.places.slice(2, 6));
      const x = await counted(() => svc.sync(actor(), T.eventId, two, false));
      const y = await counted(() => svc.sync(actor(), T.eventId, four, false));
      expect(y.r.results.map((r: any) => r.result)).toEqual([
        "ACCEPTED",
        "ACCEPTED",
        "ACCEPTED",
        "ACCEPTED",
      ]);
      // Each answer has its table, counted after the whole batch
      for (const r of y.r.results as any[])
        expect(r.ticket.table).toEqual({
          key: "T:12",
          label: "12",
          labelMy: "12",
          arrived: 7,
          places: 10,
        });
      // Two more scans cost two plain scans: the extras are a constant per batch
      expect(y.n - x.n).toBe(2 * BEFORE);
    });
  });

  it("a failure building the door extras never fails a check-in", async () => {
    const T = await ctx.tableEvent();
    const G = await ctx.login();
    await send(T.host, T.eventId, [
      { ticketId: T.places[0], phone: G.phone, name: "Safe" },
    ]);
    const door = ctx.app.get(CheckinService) as unknown as {
      outlines: { clear(): void };
    };
    door.outlines.clear();
    const seating = ctx.app.get(EventSeatsService);
    const outlines = jest
      .spyOn(seating, "tableOutlinesOfEvent")
      .mockRejectedValue(new Error("map unavailable"));
    const users = jest
      .spyOn(ctx.prisma.user, "findMany")
      .mockRejectedValue(new Error("hosts unavailable"));
    try {
      const a = await scan(T.eventId, T.places[0]);
      expect(a.result).toBe("ACCEPTED");
      expect(Object.keys(a.ticket)).toEqual(VIEW_KEYS);
      const b = await scan(T.eventId, T.places[1]);
      expect(b.result).toBe("ACCEPTED");
      expect("table" in b.ticket).toBe(false);
      // Sync: every entry answered
      const scans = await Promise.all(
        T.places
          .slice(2, 5)
          .map(async (id, i) => ({ clientId: `f${i}`, qr: await qrOf(id) })),
      );
      const s = (
        await ctx.http
          .post(`${crew(T.eventId)}/sync`)
          .set(ctx.C)
          .send({ scans })
          .expect(200)
      ).body;
      expect(s.results.map((r: any) => [r.clientId, r.result])).toEqual([
        ["f0", "ACCEPTED"],
        ["f1", "ACCEPTED"],
        ["f2", "ACCEPTED"],
      ]);
      for (const r of s.results) expect("table" in r.ticket).toBe(false);
      // Search and the manifest answer too
      expect((await search(T.eventId, code(T.places[0])))[0].id).toBe(
        T.places[0],
      );
      const m = (
        await ctx.http
          .get(`${crew(T.eventId)}/manifest`)
          .set(ctx.C)
          .expect(200)
      ).body;
      expect("tables" in m).toBe(false);
    } finally {
      outlines.mockRestore();
      users.mockRestore();
      door.outlines.clear();
    }
    // Back to normal
    expect((await scan(T.eventId, T.places[5])).ticket.table.arrived).toBe(6);
  });

  it("a number a host typed stays masked for the organizer after the place is given away", async () => {
    const T = await ctx.tableEvent();
    const G = await ctx.login();
    await send(T.host, T.eventId, [
      { ticketId: T.places[0], phone: G.phone, name: "Given" },
    ]);
    await ctx.http
      .post(`${places(T.eventId)}/${T.places[0]}/release`)
      .set(T.host.h)
      .expect(200);
    const att = (
      await ctx.http
        .get(`${org(T.eventId)}/attendees`)
        .set(ctx.O)
        .expect(200)
    ).body as any[];
    const row = att.find((r) => r.id === T.places[0]);
    expect(row.holder.id).toBe(G.user.id);
    expect(row.holder.phone).toBeNull();
    expect(row.holder.maskedPhone).toBe(maskPhone(normalizeMyanmarPhone(G.phone)));
    expect(Object.keys(row)).toEqual([
      "id",
      "status",
      "createdAt",
      "seatLabel",
      "seatLabelMy",
      "isComplimentary",
      "guestName",
      "ticketType",
      "holder",
    ]);
    expect(att.find((r) => r.id === T.places[1]).holder.phone).toBe(
      normalizeMyanmarPhone(T.host.phone),
    );

    // An ordinary transfer: as today
    const free = await ctx.freeEvent(4);
    const B = await ctx.login();
    const R = await ctx.login();
    await ctx.http
      .post(`/v1/events/${free.eventId}/registrations`)
      .set(B.h)
      .send({ ticketTypeId: free.ttId, quantity: 2 })
      .expect(201);
    const [t1] = await ctx.prisma.ticket.findMany({
      where: { holderUserId: B.user.id, ticketType: { eventId: free.eventId } },
      orderBy: { id: "asc" },
    });
    await ctx.http
      .post(`/v1/me/tickets/${t1.id}/transfer`)
      .set(B.h)
      .send({ phone: R.phone })
      .expect(200);
    const fa = (
      await ctx.http
        .get(`${org(free.eventId)}/attendees`)
        .set(ctx.O)
        .expect(200)
    ).body as any[];
    expect(fa.find((r) => r.id === t1.id).holder.phone).toBe(
      normalizeMyanmarPhone(R.phone),
    );
    expect("maskedPhone" in fa.find((r) => r.id === t1.id).holder).toBe(false);
  });

  it("a typed name that holds a phone number is refused", async () => {
    const T = await ctx.tableEvent();
    const G = await ctx.login();
    const refused = async (r: {
      status: number;
      body: { reasonCode?: string };
    }) => {
      expect(r.status).toBe(400);
      expect(r.body.reasonCode).toBe("NAME_LOOKS_LIKE_PHONE");
    };
    for (const name of [
      "09 7812 3456",
      "+95-9-781234567",
      "Ko 09781234567",
      "၀၉၇၈၁၂၃၄၅၆",
      "မောင် ၀၉ ဝ၇၈ ၁၂၃၄",
      "0978123456 Mya",
    ]) {
      await refused(
        await ctx.http
          .post(`${places(T.eventId)}/send`)
          .set(T.host.h)
          .send({ places: [{ ticketId: T.places[0], phone: G.phone, name }] }),
      );
    }
    expect(
      await ctx.prisma.ticket.count({
        where: { id: T.places[0], hostUserId: { not: null } },
      }),
    ).toBe(0);
    // Ordinary names with a few digits are fine
    await send(T.host, T.eventId, [
      { ticketId: T.places[0], phone: G.phone, name: "Table 12 guest 3" },
      { ticketId: T.places[1], phone: uniquePhone(), name: "မောင်မောင် ၂" },
    ]);
    // Send-to someone else and renaming the same guest
    await refused(
      await ctx.http
        .post(`${places(T.eventId)}/${T.places[0]}/send-to`)
        .set(T.host.h)
        .send({ phone: uniquePhone(), name: "၀၉၇၈၁၂၃၄၅၆" }),
    );
    await refused(
      await ctx.http
        .post(`${places(T.eventId)}/${T.places[0]}/send-to`)
        .set(T.host.h)
        .send({ phone: G.phone, name: "Call 09 7812 3456" }),
    );
    const t = await ctx.prisma.ticket.findUniqueOrThrow({
      where: { id: T.places[0] },
    });
    expect([t.holderUserId, t.shareName]).toEqual([
      G.user.id,
      "Table 12 guest 3",
    ]);
    await ctx.http
      .post(`${places(T.eventId)}/${T.places[0]}/send-to`)
      .set(T.host.h)
      .send({ phone: G.phone, name: "Ko Ko" })
      .expect(200);
  });

  it("door search cannot rebuild a number a host typed", async () => {
    const T = await ctx.tableEvent();
    const G = await ctx.login();
    const R = await ctx.login();
    await send(T.host, T.eventId, [
      { ticketId: T.places[0], phone: G.phone, name: "Hosted" },
      { ticketId: T.places[2], phone: R.phone, name: "Released" },
    ]);
    await ctx.http
      .post(`${places(T.eventId)}/${T.places[2]}/release`)
      .set(T.host.h)
      .expect(200);
    const ids = async (q: string) =>
      (await search(T.eventId, q)).map((x) => x.id as string);
    for (const [who, ticketId] of [
      [G, T.places[0]],
      [R, T.places[2]],
    ] as const) {
      const full = normalizeMyanmarPhone(who.phone)!; // +959…
      const local = `0${full.slice(3)}`; // 09…
      // What the organizer and the door already show: the first four and the last four digits
      const [first4, last4] = [local.slice(0, 4), local.slice(-4)];
      const middle = local.slice(4, -4);
      // The reconstruction: one more digit after the known start or before the known end, any piece of the middle
      const attempts = [
        ...Array.from({ length: 10 }, (_, d) => `${first4}${d}`),
        ...Array.from({ length: 10 }, (_, d) => `${d}${last4}`),
        ...Array.from({ length: 10 }, (_, d) => `${first4.slice(1)}${d}`),
        middle,
        middle.slice(0, 3),
        middle.slice(1),
        `${middle}${last4}`,
        `${first4}${middle}`,
        local.slice(0, -1),
        local.slice(1),
        full.slice(4),
        last4.slice(1),
        local.slice(-5),
      ];
      for (const q of attempts) expect(await ids(q)).not.toContain(ticketId);
      // The full number in any accepted format, or exactly the last four digits, still finds it
      const myanmar = local.replace(/[0-9]/g, (d) => String.fromCharCode(0x1040 + Number(d)));
      for (const q of [local, full, full.slice(1), `${local.slice(0, 2)} ${local.slice(2, 6)} ${local.slice(6)}`, `${local.slice(0, 4)}-${local.slice(4)}`, myanmar, last4])
        expect(await ids(q)).toContain(ticketId);
      // Names and codes as before
      expect(await ids(code(ticketId))).toContain(ticketId);
    }
    expect(await ids("Hosted")).toContain(T.places[0]);
    // An ordinary ticket (the host's own): any three or more digits, as today
    const h = `0${normalizeMyanmarPhone(T.host.phone)!.slice(3)}`;
    for (const q of [h.slice(3, 6), h.slice(4, 9), h.slice(1, 8), h.slice(-5)])
      expect(await ids(q)).toContain(T.places[1]);
  });

  it("door search finds an ordinary ticket by three digits that start with 0", async () => {
    // The numbers the suites use carry the process id; one run in ten has it start with 0, which is how this showed
    const free = await ctx.freeEvent(4);
    const B = await ctx.login(`097012${uniquePhone().slice(-6)}`);
    await ctx.http
      .post(`/v1/events/${free.eventId}/registrations`)
      .set(B.h)
      .send({ ticketTypeId: free.ttId, quantity: 1 })
      .expect(201);
    const [bt] = await ctx.prisma.ticket.findMany({
      where: { holderUserId: B.user.id, ticketType: { eventId: free.eventId } },
    });
    const ids = async (q: string) => (await search(free.eventId, q)).map((x) => x.id as string);
    expect(await ids("012")).toContain(bt.id);
    expect(await ids("7012")).toContain(bt.id);
    // The local form of the whole start still works (the stored number has no leading 0)
    expect(await ids("09701")).toContain(bt.id);
    // Two digits are still too few
    expect(await ids("01")).not.toContain(bt.id);
  });

  it("an offline manual check-in recorded before the place changed hands is not applied", async () => {
    const T = await ctx.tableEvent();
    const G = await ctx.login();
    await send(T.host, T.eventId, [
      { ticketId: T.places[0], phone: G.phone, name: "Guest" },
    ]);
    // The door, offline, checks G's place in by hand; before it syncs, the host takes the place back
    await new Promise((r) => setTimeout(r, 20));
    const recorded = new Date().toISOString();
    await new Promise((r) => setTimeout(r, 20));
    await ctx.http
      .post(`${places(T.eventId)}/${T.places[0]}/take-back`)
      .set(T.host.h)
      .expect(200);
    // A place that never changed hands, checked in by hand on the same device: applied as today
    const sync = await ctx.http
      .post(`${crew(T.eventId)}/sync`)
      .set(ctx.C)
      .send({
        scans: [
          { clientId: "a", ticketId: T.places[0], method: "MANUAL", scannedAt: recorded, deviceId: "d1" },
          { clientId: "b", ticketId: T.places[1], method: "MANUAL", scannedAt: recorded, deviceId: "d1" },
        ],
      })
      .expect(200);
    const by = new Map((sync.body.results as any[]).map((r) => [r.clientId, r]));
    expect(by.get("a").result).toBe("INVALID");
    expect(by.get("a").reason).toBe("changed_hands");
    expect(by.get("b").result).toBe("ACCEPTED");
    expect("reason" in by.get("b")).toBe(false);
    const t = await ctx.prisma.ticket.findUniqueOrThrow({ where: { id: T.places[0] } });
    expect(t.status).toBe("VALID");
    expect(await ctx.prisma.checkin.count({ where: { ticketId: T.places[0] } })).toBe(0);
    expect(await ctx.prisma.checkin.count({ where: { ticketId: T.places[1], offline: true } })).toBe(1);
    // Recorded after the take-back: the host's own place now, applied as today
    const later = await ctx.http
      .post(`${crew(T.eventId)}/sync`)
      .set(ctx.C)
      .send({ scans: [{ clientId: "c", ticketId: T.places[0], method: "MANUAL", scannedAt: new Date().toISOString() }] })
      .expect(200);
    expect(later.body.results[0].result).toBe("ACCEPTED");
  });
});
