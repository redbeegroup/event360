-- Additive only. When an event was cancelled (null for events cancelled before this column existed): the organizer
-- may cancel a direct sale of a cancelled event only when the event was cancelled before its start.
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "cancelled_at" TIMESTAMPTZ(3);

-- A table's places (section, row): the whole-table check and the table recount
CREATE INDEX IF NOT EXISTS "event_seats_event_id_section_key_row_label_idx" ON "event_seats"("event_id", "section_key", "row_label");
