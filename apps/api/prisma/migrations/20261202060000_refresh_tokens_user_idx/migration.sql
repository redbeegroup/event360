-- "Ever signed in" (table ticket sharing, decision 13) looks refresh tokens up by person (additive only).
-- Plain CREATE INDEX (the table is small today); give up rather than queue behind a long lock.
SET lock_timeout = '5s';

CREATE INDEX IF NOT EXISTS "refresh_tokens_user_id_idx" ON "refresh_tokens"("user_id");
