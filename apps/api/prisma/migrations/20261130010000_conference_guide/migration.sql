-- Conference guide: additive only.

-- CreateEnum
CREATE TYPE "InfoCardKind" AS ENUM ('CARD', 'EMERGENCY', 'CONTACT');

-- AlterTable
ALTER TABLE "events" ADD COLUMN "conference_guide" BOOLEAN NOT NULL DEFAULT false;

-- AlterTable
ALTER TABLE "tickets" ADD COLUMN "groups_overridden" BOOLEAN NOT NULL DEFAULT false;

-- AlterTable
ALTER TABLE "event_sessions" ADD COLUMN "kind" TEXT,
ADD COLUMN "kind_my" TEXT,
ADD COLUMN "dress_code" TEXT,
ADD COLUMN "dress_code_my" TEXT,
ADD COLUMN "doors_at" TIMESTAMP(3),
ADD COLUMN "note" TEXT,
ADD COLUMN "note_my" TEXT;

-- CreateTable
CREATE TABLE "event_groups" (
    "id" UUID NOT NULL,
    "event_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "name_my" TEXT,
    "color" TEXT,
    "sort_order" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "event_groups_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ticket_type_groups" (
    "ticket_type_id" UUID NOT NULL,
    "group_id" UUID NOT NULL,

    CONSTRAINT "ticket_type_groups_pkey" PRIMARY KEY ("ticket_type_id","group_id")
);

-- CreateTable
CREATE TABLE "session_groups" (
    "session_id" UUID NOT NULL,
    "group_id" UUID NOT NULL,

    CONSTRAINT "session_groups_pkey" PRIMARY KEY ("session_id","group_id")
);

-- CreateTable
CREATE TABLE "ticket_groups" (
    "ticket_id" UUID NOT NULL,
    "group_id" UUID NOT NULL,

    CONSTRAINT "ticket_groups_pkey" PRIMARY KEY ("ticket_id","group_id")
);

-- CreateTable
CREATE TABLE "session_performers" (
    "session_id" UUID NOT NULL,
    "performer_id" UUID NOT NULL,
    "sort_order" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "session_performers_pkey" PRIMARY KEY ("session_id","performer_id")
);

-- CreateTable
CREATE TABLE "event_day_notes" (
    "id" UUID NOT NULL,
    "event_id" UUID NOT NULL,
    "day" DATE NOT NULL,
    "title" TEXT,
    "title_my" TEXT,
    "body" TEXT NOT NULL,
    "body_my" TEXT,

    CONSTRAINT "event_day_notes_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "event_info_cards" (
    "id" UUID NOT NULL,
    "event_id" UUID NOT NULL,
    "kind" "InfoCardKind" NOT NULL DEFAULT 'CARD',
    "icon" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "title_my" TEXT,
    "body" TEXT,
    "body_my" TEXT,
    "phones" JSONB NOT NULL DEFAULT '[]',
    "is_public" BOOLEAN NOT NULL DEFAULT false,
    "sort_order" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "event_info_cards_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "event_groups_event_id_sort_order_idx" ON "event_groups"("event_id", "sort_order");
CREATE INDEX "ticket_type_groups_group_id_idx" ON "ticket_type_groups"("group_id");
CREATE INDEX "session_groups_group_id_idx" ON "session_groups"("group_id");
CREATE INDEX "ticket_groups_group_id_idx" ON "ticket_groups"("group_id");
CREATE INDEX "session_performers_performer_id_idx" ON "session_performers"("performer_id");
CREATE UNIQUE INDEX "event_day_notes_event_id_day_key" ON "event_day_notes"("event_id", "day");
CREATE INDEX "event_info_cards_event_id_sort_order_idx" ON "event_info_cards"("event_id", "sort_order");

-- AddForeignKey
ALTER TABLE "event_groups" ADD CONSTRAINT "event_groups_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "ticket_type_groups" ADD CONSTRAINT "ticket_type_groups_ticket_type_id_fkey" FOREIGN KEY ("ticket_type_id") REFERENCES "ticket_types"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "ticket_type_groups" ADD CONSTRAINT "ticket_type_groups_group_id_fkey" FOREIGN KEY ("group_id") REFERENCES "event_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "session_groups" ADD CONSTRAINT "session_groups_session_id_fkey" FOREIGN KEY ("session_id") REFERENCES "event_sessions"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "session_groups" ADD CONSTRAINT "session_groups_group_id_fkey" FOREIGN KEY ("group_id") REFERENCES "event_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "ticket_groups" ADD CONSTRAINT "ticket_groups_ticket_id_fkey" FOREIGN KEY ("ticket_id") REFERENCES "tickets"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "ticket_groups" ADD CONSTRAINT "ticket_groups_group_id_fkey" FOREIGN KEY ("group_id") REFERENCES "event_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "session_performers" ADD CONSTRAINT "session_performers_session_id_fkey" FOREIGN KEY ("session_id") REFERENCES "event_sessions"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "session_performers" ADD CONSTRAINT "session_performers_performer_id_fkey" FOREIGN KEY ("performer_id") REFERENCES "event_performers"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "event_day_notes" ADD CONSTRAINT "event_day_notes_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "event_info_cards" ADD CONSTRAINT "event_info_cards_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE CASCADE ON UPDATE CASCADE;
