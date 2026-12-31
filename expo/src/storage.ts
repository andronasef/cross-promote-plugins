import type { CrossPromoteStorage, PromotionItem, ShowRules } from './types.js';

export class MemoryStorage implements CrossPromoteStorage {
  private map = new Map<string, string>();

  getItem(key: string): string | null {
    return this.map.get(key) ?? null;
  }

  setItem(key: string, value: string): void {
    this.map.set(key, value);
  }

  removeItem(key: string): void {
    this.map.delete(key);
  }

  clear(): void {
    this.map.clear();
  }
}

export interface CachedFeedPayload {
  cachedAt: number;
  etag?: string;
  /** The language it was asked for in. */
  locale?: string;
  promotions: PromotionItem[];
  rules?: ShowRules;
}

/** What this user already saw, by promoted app ID: when each showing happened, and whether they tapped it. */
export type SeenApps = Record<string, { at: number[]; clicked?: boolean }>;

const MAX_REMEMBERED = 100; // the dashboard allows limits up to 100

export function noteShown(seen: SeenApps, targetAppId: string, now: number): void {
  const entry = (seen[targetAppId] ??= { at: [] });
  entry.at = [...entry.at, now].slice(-MAX_REMEMBERED);
}

/** Whether an app may still be shown. Counts are kept as times, so a limit changed later applies to past showings. */
export function mayShow(seen: SeenApps, targetAppId: string, rules: ShowRules | undefined, now: number): boolean {
  if (!rules) return true;
  const entry = seen[targetAppId];
  if (rules.stop_after_click && entry?.clicked) return false;
  if (rules.max_shows == null) return true;
  const since = rules.per_days == null ? -Infinity : now - rules.per_days * 86_400_000;
  return (entry?.at ?? []).filter((t) => t > since).length < rules.max_shows;
}

export function serializeCache(data: CachedFeedPayload): string {
  return JSON.stringify(data);
}

export function deserializeCache(raw: string | null): CachedFeedPayload | null {
  if (!raw) return null;
  try {
    const parsed = JSON.parse(raw);
    if (parsed && Array.isArray(parsed.promotions) && typeof parsed.cachedAt === 'number') {
      return parsed as CachedFeedPayload;
    }
  } catch {
    // Return null on parsing errors
  }
  return null;
}

/**
 * Resolves the appropriate storage adapter, preferring customStorage or AsyncStorage if present.
 */
export function resolveStorage(customStorage?: CrossPromoteStorage): CrossPromoteStorage {
  if (customStorage) {
    return customStorage;
  }

  // Try optional AsyncStorage if in a React Native environment
  try {
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    const globalAny = globalThis as any;
    if (globalAny.AsyncStorage) {
      return globalAny.AsyncStorage;
    }
  } catch {
    // Continue to memory fallback
  }

  return new MemoryStorage();
}
