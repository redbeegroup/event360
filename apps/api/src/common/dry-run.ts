import { BadRequestException, CanActivate, ExecutionContext, Injectable, SetMetadata } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { ApiPropertyOptional } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsBoolean, IsOptional } from 'class-validator';

/**
 * `?dryRun=1` (or `true`) on the editors that can send a published event back to review: the request is validated
 * exactly as the save (400 / 403 / 404 / 409), then answered with `{ dryRun: true, reReviewRequired }` and nothing is
 * written (no rows, no status change, no notifications, no cache dropped). `0` / `false` or no parameter is the
 * ordinary save. Handlers that take it are marked with `@DryRunnable()`; NoDryRunGuard refuses it everywhere else.
 */
export class DryRunQuery {
  @ApiPropertyOptional({ description: "'1' or 'true': answer { dryRun: true, reReviewRequired } without saving" })
  @IsOptional()
  @Transform(({ value }) => (value === '1' || value === 'true' || value === true ? true : value === '0' || value === 'false' || value === false ? false : value))
  @IsBoolean()
  dryRun?: boolean;
}

/** The dry run's answer: would the same save send the event back to review? `dryRun: true` marks it as no save. */
export type DryRunResult = { dryRun: true; reReviewRequired: boolean };
export const dryRunResult = (reReviewRequired: boolean): DryRunResult => ({ dryRun: true, reReviewRequired });

const DRY_RUNNABLE = 'dryRunnable';
/** Marks a handler that implements `?dryRun` (it must also read DryRunQuery and write nothing when it is set). */
export const DryRunnable = () => SetMetadata(DRY_RUNNABLE, true);

/**
 * Registered for the whole API (APP_GUARD in EventsModule). The validation pipe drops query parameters a handler does
 * not declare, so on a route without a dry run `?dryRun=1` would silently become a real save. Any POST, PUT, PATCH or
 * DELETE carrying `dryRun` (other than `0` / `false`) on a handler not marked @DryRunnable is refused before it runs:
 * 400 with reasonCode NO_DRY_RUN, nothing done.
 */
@Injectable()
export class NoDryRunGuard implements CanActivate {
  constructor(private readonly reflector: Reflector) {}

  canActivate(ctx: ExecutionContext): boolean {
    if (ctx.getType() !== 'http') return true;
    const req = ctx.switchToHttp().getRequest<{ method: string; query?: Record<string, unknown> }>();
    if (!['POST', 'PUT', 'PATCH', 'DELETE'].includes(req.method)) return true;
    const v = req.query?.dryRun;
    if (v === undefined || v === '0' || v === 'false') return true;
    if (this.reflector.getAllAndOverride<boolean>(DRY_RUNNABLE, [ctx.getHandler(), ctx.getClass()])) return true;
    throw new BadRequestException({ message: 'This change has no dry run; nothing was saved', reasonCode: 'NO_DRY_RUN' });
  }
}
