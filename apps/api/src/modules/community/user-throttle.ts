import { CanActivate, ExecutionContext, Injectable, SetMetadata } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import { InjectThrottlerStorage, ThrottlerException, ThrottlerStorage } from '@nestjs/throttler';
import { createHash } from 'crypto';
import { isPrivateIp } from '../../common/throttle.guard';

const KEY = 'perUserLimit';
const NAME = 'perUser';

/**
 * A rate limit per signed-in person (community and My profile routes). At a venue hundreds of attendees share one
 * Wi-Fi address, so per-IP limits alone would make them use up each other's budget; the route's ordinary per-IP
 * `@Throttle` stays as a much looser backstop. The person is read from the Bearer token (this guard does not need
 * AuthGuard to have run); without a valid token the request is counted per IP.
 *
 * By default each route has its own budget (class and handler name in the key). `shared` names a budget several
 * routes spend together: every route that passes the same name counts into one key per person.
 */
export const PerUserLimit = (limit: number, ttl = 60_000, shared?: string) => SetMetadata(KEY, { limit, ttl, shared });

@Injectable()
export class PerUserThrottleGuard implements CanActivate {
  constructor(
    @InjectThrottlerStorage() private readonly storage: ThrottlerStorage,
    private readonly jwt: JwtService,
    private readonly reflector: Reflector,
  ) {}

  private async tracker(req: { headers: Record<string, string | undefined>; ip?: string }): Promise<string> {
    const [type, token] = (req.headers.authorization ?? '').split(' ');
    if (type === 'Bearer' && token) {
      try {
        const p = await this.jwt.verifyAsync<{ sub?: string; typ?: string }>(token);
        if (p.sub) return `user:${p.typ ?? 'user'}:${p.sub}`;
      } catch {
        /* counted per IP */
      }
    }
    return `ip:${req.ip ?? ''}`;
  }

  async canActivate(ctx: ExecutionContext): Promise<boolean> {
    const cfg = this.reflector.getAllAndOverride<{ limit: number; ttl: number; shared?: string } | undefined>(KEY, [ctx.getHandler(), ctx.getClass()]);
    if (!cfg) return true;
    const req = ctx.switchToHttp().getRequest();
    // Same exemption as the global guard: calls from inside the cluster are not limited (tests opt in)
    if (process.env.THROTTLE_INTERNAL !== 'true' && isPrivateIp(req?.ip)) return true;
    const who = await this.tracker(req);
    const route = cfg.shared ? `shared:${cfg.shared}` : `${ctx.getClass().name}-${ctx.getHandler().name}`;
    const key = createHash('sha256').update(`${route}-${NAME}-${who}`).digest('hex');
    const r = await this.storage.increment(key, cfg.ttl, cfg.limit, cfg.ttl, NAME);
    if (r.isBlocked) throw new ThrottlerException();
    return true;
  }
}
