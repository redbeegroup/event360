-- Refresh-token grace siblings (additive only): the token whose presentation issued this one. The pair from a
-- swap and the pair from its grace retry share a parent and exclude each other.
ALTER TABLE "refresh_tokens" ADD COLUMN "parent_id" UUID;

CREATE INDEX "refresh_tokens_parent_id_idx" ON "refresh_tokens"("parent_id");
