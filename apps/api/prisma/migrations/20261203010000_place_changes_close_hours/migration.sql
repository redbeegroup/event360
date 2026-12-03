-- Tables clean-up: an organizer may close take-back and send-to-someone-else of shared places this many hours before
-- the event starts (null = off, the default; additive only). Adding a nullable column without a default is a
-- catalog-only change; give up rather than queue behind a long lock.
SET lock_timeout = '5s';

ALTER TABLE "events" ADD COLUMN "place_changes_close_hours" INTEGER;
