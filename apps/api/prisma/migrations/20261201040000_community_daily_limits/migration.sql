-- Event community: daily caps (people's pages viewed, posts made) per person per event (additive only).
-- Only a count per key and Myanmar day; never who was viewed.
CREATE TABLE "community_daily_counters" (
    "key" TEXT NOT NULL,
    "day" DATE NOT NULL,
    "count" INTEGER NOT NULL DEFAULT 0,

    CONSTRAINT "community_daily_counters_pkey" PRIMARY KEY ("key","day")
);
