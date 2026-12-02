import { ApiPropertyOptional } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsBoolean, IsOptional } from 'class-validator';

/**
 * `?dryRun=1` (or `true`) on the editors that can send a published event back to review: the request is validated
 * exactly as the save (400 / 403 / 404 / 409), then answered with `{ reReviewRequired }` and nothing is written (no
 * rows, no status change, no notifications, no cache dropped). `0` / `false` or no parameter is the ordinary save.
 */
export class DryRunQuery {
  @ApiPropertyOptional({ description: "'1' or 'true': answer { reReviewRequired } without saving" })
  @IsOptional()
  @Transform(({ value }) => (value === '1' || value === 'true' || value === true ? true : value === '0' || value === 'false' || value === false ? false : value))
  @IsBoolean()
  dryRun?: boolean;
}

/** The dry run's answer: would the same save send the event back to review? */
export type DryRunResult = { reReviewRequired: boolean };
export const dryRunResult = (reReviewRequired: boolean): DryRunResult => ({ reReviewRequired });
