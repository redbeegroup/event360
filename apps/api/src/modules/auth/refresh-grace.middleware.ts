import { Injectable, NestMiddleware } from '@nestjs/common';
import type { NextFunction, Request, Response } from 'express';

/**
 * Advertises that this server accepts a swapped refresh token once more within the grace period. An app retries a
 * refresh whose reply may have been lost only after seeing this header: against a server without the grace (an old
 * pod during a rolling deploy, or after a rollback) that retry would be reuse and end every session of the user.
 */
export const REFRESH_GRACE_HEADER = 'X-E360-Refresh-Grace';

/** Set before routing, so it is on every response: success, errors (401, 404, 429), 304 and health checks. */
@Injectable()
export class RefreshGraceHeaderMiddleware implements NestMiddleware {
  use(_req: Request, res: Response, next: NextFunction) {
    res.setHeader(REFRESH_GRACE_HEADER, '1');
    next();
  }
}
