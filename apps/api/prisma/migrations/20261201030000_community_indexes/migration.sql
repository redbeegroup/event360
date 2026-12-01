-- Event community: the visibility checks join tickets by holder and ticket types by event (additive only).
-- Plain CREATE INDEX (the tables are small today); give up rather than queue behind a long lock.
SET lock_timeout = '5s';

CREATE INDEX IF NOT EXISTS "tickets_holder_user_id_idx" ON "tickets"("holder_user_id");
CREATE INDEX IF NOT EXISTS "tickets_ticket_type_id_status_idx" ON "tickets"("ticket_type_id", "status");
CREATE INDEX IF NOT EXISTS "ticket_types_event_id_idx" ON "ticket_types"("event_id");
