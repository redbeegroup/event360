-- Event community: additive only (new enums, new nullable/defaulted columns on events, new tables).

-- CreateEnum
CREATE TYPE "AttendeeListMode" AS ENUM ('OPT_IN', 'DEFAULT_LISTED');

-- CreateEnum
CREATE TYPE "ListingState" AS ENUM ('LISTED', 'HIDDEN', 'REMOVED');

-- CreateEnum
CREATE TYPE "ListingSource" AS ENUM ('JOINED', 'DEFAULT');

-- CreateEnum
CREATE TYPE "PostKind" AS ENUM ('NEED', 'OFFER');

-- AlterTable
ALTER TABLE "events" ADD COLUMN     "attendee_list_default_since" TIMESTAMP(3),
ADD COLUMN     "attendee_list_mode" "AttendeeListMode" NOT NULL DEFAULT 'OPT_IN',
ADD COLUMN     "community" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "companies_public" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "needs_leads" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE "profiles" (
    "id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "company" TEXT,
    "job_title" TEXT,
    "headline" TEXT,
    "photo_key" TEXT,
    "contacts" JSONB NOT NULL DEFAULT '[]',
    "show_company" BOOLEAN NOT NULL DEFAULT false,
    "show_job_title" BOOLEAN NOT NULL DEFAULT false,
    "show_headline" BOOLEAN NOT NULL DEFAULT false,
    "show_photo" BOOLEAN NOT NULL DEFAULT false,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "profiles_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "event_attendee_listings" (
    "id" UUID NOT NULL,
    "event_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "state" "ListingState" NOT NULL,
    "source" "ListingSource" NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "event_attendee_listings_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "event_companies" (
    "id" UUID NOT NULL,
    "event_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "name_my" TEXT,
    "logo_key" TEXT,
    "description" TEXT,
    "description_my" TEXT,
    "website" TEXT,
    "label" TEXT,
    "label_my" TEXT,
    "group_ids" UUID[] DEFAULT ARRAY[]::UUID[],
    "sort_order" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "event_companies_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "event_posts" (
    "id" UUID NOT NULL,
    "event_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "kind" "PostKind" NOT NULL,
    "body" TEXT NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "removed_at" TIMESTAMP(3),
    "removed_by_id" UUID,

    CONSTRAINT "event_posts_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "event_post_reports" (
    "id" UUID NOT NULL,
    "post_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "reason" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "event_post_reports_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "profiles_user_id_key" ON "profiles"("user_id");

-- CreateIndex
CREATE INDEX "event_attendee_listings_event_id_state_idx" ON "event_attendee_listings"("event_id", "state");

-- CreateIndex
CREATE INDEX "event_attendee_listings_user_id_idx" ON "event_attendee_listings"("user_id");

-- CreateIndex
CREATE UNIQUE INDEX "event_attendee_listings_event_id_user_id_key" ON "event_attendee_listings"("event_id", "user_id");

-- CreateIndex
CREATE INDEX "event_companies_event_id_sort_order_idx" ON "event_companies"("event_id", "sort_order");

-- CreateIndex
CREATE INDEX "event_posts_event_id_kind_created_at_idx" ON "event_posts"("event_id", "kind", "created_at");

-- CreateIndex
CREATE INDEX "event_posts_user_id_idx" ON "event_posts"("user_id");

-- CreateIndex
CREATE INDEX "event_post_reports_user_id_idx" ON "event_post_reports"("user_id");

-- CreateIndex
CREATE UNIQUE INDEX "event_post_reports_post_id_user_id_key" ON "event_post_reports"("post_id", "user_id");

-- AddForeignKey
ALTER TABLE "profiles" ADD CONSTRAINT "profiles_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_attendee_listings" ADD CONSTRAINT "event_attendee_listings_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_attendee_listings" ADD CONSTRAINT "event_attendee_listings_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_companies" ADD CONSTRAINT "event_companies_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_posts" ADD CONSTRAINT "event_posts_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_posts" ADD CONSTRAINT "event_posts_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_posts" ADD CONSTRAINT "event_posts_removed_by_id_fkey" FOREIGN KEY ("removed_by_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_post_reports" ADD CONSTRAINT "event_post_reports_post_id_fkey" FOREIGN KEY ("post_id") REFERENCES "event_posts"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "event_post_reports" ADD CONSTRAINT "event_post_reports_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

