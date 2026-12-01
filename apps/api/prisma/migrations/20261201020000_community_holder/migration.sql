-- Event community, holder side (additive only).

-- The client showed the listed-by-default notice before this checkout or registration (old clients: false).
ALTER TABLE "orders" ADD COLUMN "list_notice_shown" BOOLEAN NOT NULL DEFAULT false;

-- An author's delete of a reported or removed post keeps the row (and its reports) for moderation.
ALTER TABLE "event_posts" ADD COLUMN "deleted_at" TIMESTAMP(3);
