import type { CorsOptions } from '@nestjs/common/interfaces/external/cors-options.interface';
import { REFRESH_GRACE_HEADER } from '../modules/auth/refresh-grace.middleware';

/**
 * CORS for the API: the allowed origins (comma-separated, all when unset) with credentials, and the response
 * headers the web apps may read.
 */
export function corsOptions(origins = process.env.CORS_ORIGINS): CorsOptions {
  return { origin: origins?.split(',') ?? true, credentials: true, exposedHeaders: [REFRESH_GRACE_HEADER] };
}
