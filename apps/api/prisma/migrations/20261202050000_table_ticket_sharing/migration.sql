-- Additive only. Table ticket sharing: a ticket's host (the person who sent the place and stays in charge of it;
-- null = held outright by its holder), the name the host typed, when it was sent and first opened, the texts sent
-- for it; and the kind of each change of hands in the ticket history (today's rows are ordinary transfers).
CREATE TYPE "TicketTransferKind" AS ENUM ('TRANSFER', 'SHARE', 'TAKE_BACK', 'RELEASE');

ALTER TABLE "ticket_transfers" ADD COLUMN "kind" "TicketTransferKind" NOT NULL DEFAULT 'TRANSFER';

ALTER TABLE "tickets" ADD COLUMN "host_user_id" UUID,
ADD COLUMN "share_name" TEXT,
ADD COLUMN "shared_at" TIMESTAMP(3),
ADD COLUMN "opened_at" TIMESTAMP(3),
ADD COLUMN "share_sms_count" INTEGER NOT NULL DEFAULT 0;

-- The places a host sent; a person's history of one kind (what they gave away)
CREATE INDEX "tickets_host_user_id_idx" ON "tickets"("host_user_id");

CREATE INDEX "ticket_transfers_from_user_id_kind_idx" ON "ticket_transfers"("from_user_id", "kind");

ALTER TABLE "tickets" ADD CONSTRAINT "tickets_host_user_id_fkey" FOREIGN KEY ("host_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
