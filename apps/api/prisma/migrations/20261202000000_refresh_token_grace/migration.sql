-- Refresh-token grace period (additive only): when a normal refresh swapped the token, and whether the one retry
-- allowed within 60 seconds of that swap was used (or closed by sign-out or reuse detection).
ALTER TABLE "refresh_tokens" ADD COLUMN "rotated_at" TIMESTAMP(3),
ADD COLUMN "grace_used_at" TIMESTAMP(3);
