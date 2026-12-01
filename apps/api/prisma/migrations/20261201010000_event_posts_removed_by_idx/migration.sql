-- Event community: index for the removed_by_id foreign key (additive only).

-- CreateIndex
CREATE INDEX "event_posts_removed_by_id_idx" ON "event_posts"("removed_by_id");
