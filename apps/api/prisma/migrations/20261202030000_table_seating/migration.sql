-- Table seating (additive only): the unit a ticket type is priced in (per place or per whole table), the
-- organizer's direct-sale fee rate, direct sales recorded by organizers, and payments received from organizers.
CREATE TYPE "TicketUnit" AS ENUM ('SEAT', 'TABLE');

CREATE TYPE "DirectSaleMethod" AS ENUM ('BANK_TRANSFER', 'CASH', 'OTHER');

ALTER TABLE "ticket_types" ADD COLUMN "unit" "TicketUnit" NOT NULL DEFAULT 'SEAT';

ALTER TABLE "organizations" ADD COLUMN "direct_sale_fee_bp" INTEGER NOT NULL DEFAULT 0;

CREATE TABLE "direct_sales" (
    "id" UUID NOT NULL,
    "order_id" UUID NOT NULL,
    "event_id" UUID NOT NULL,
    "buyer_name" TEXT NOT NULL,
    "method" "DirectSaleMethod" NOT NULL,
    "note" TEXT,
    "listed_price_mmk" BIGINT NOT NULL,
    "fee_bp" INTEGER NOT NULL,
    "fee_mmk" BIGINT NOT NULL,
    "recorded_by_id" UUID NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "cancelled_at" TIMESTAMP(3),
    "cancelled_by_id" UUID,
    "cancel_outcome" TEXT,

    CONSTRAINT "direct_sales_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "org_payments_received" (
    "id" UUID NOT NULL,
    "organization_id" UUID NOT NULL,
    "amount_mmk" BIGINT NOT NULL,
    "received_at" TIMESTAMP(3) NOT NULL,
    "reference" TEXT NOT NULL,
    "note" TEXT,
    "created_by_id" UUID NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "org_payments_received_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "direct_sales_order_id_key" ON "direct_sales"("order_id");

CREATE INDEX "direct_sales_event_id_created_at_idx" ON "direct_sales"("event_id", "created_at");

CREATE INDEX "org_payments_received_organization_id_received_at_idx" ON "org_payments_received"("organization_id", "received_at");

ALTER TABLE "direct_sales" ADD CONSTRAINT "direct_sales_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "orders"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "direct_sales" ADD CONSTRAINT "direct_sales_event_id_fkey" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "direct_sales" ADD CONSTRAINT "direct_sales_recorded_by_id_fkey" FOREIGN KEY ("recorded_by_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "direct_sales" ADD CONSTRAINT "direct_sales_cancelled_by_id_fkey" FOREIGN KEY ("cancelled_by_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

ALTER TABLE "org_payments_received" ADD CONSTRAINT "org_payments_received_organization_id_fkey" FOREIGN KEY ("organization_id") REFERENCES "organizations"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

ALTER TABLE "org_payments_received" ADD CONSTRAINT "org_payments_received_created_by_id_fkey" FOREIGN KEY ("created_by_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
