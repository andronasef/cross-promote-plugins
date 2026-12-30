/**
 * Normalizes user-supplied base URL to ensure uniform endpoint resolution.
 */
export function normalizeBaseUrl(rawUrl: string): string {
  let url = rawUrl.trim();
  while (url.endsWith('/')) {
    url = url.slice(0, -1);
  }

  if (url.endsWith('/api/v1')) {
    url = url.slice(0, -7);
  } else if (url.endsWith('/api')) {
    url = url.slice(0, -4);
  }

  while (url.endsWith('/')) {
    url = url.slice(0, -1);
  }

  return url;
}

export function buildFeedUrl(
  baseUrl: string,
  sourceAppId: string,
  options?: { os?: string; locale?: string; limit?: number; categories?: string[]; view?: 'more' }
): string {
  const cleanBase = normalizeBaseUrl(baseUrl);
  const params = new URLSearchParams();
  params.set('source_app_id', sourceAppId);

  if (options?.os) {
    params.set('os', options.os);
  }
  if (options?.locale) {
    params.set('locale', options.locale);
  }
  if (options?.limit && options.limit > 0) {
    params.set('limit', String(options.limit));
  }

  if (options?.categories?.length) {
    params.set('categories', options.categories.join(','));
  }
  if (options?.view) {
    params.set('view', options.view);
  }

  return `${cleanBase}/api/v1/feed?${params.toString()}`;
}

export function buildEventsUrl(baseUrl: string): string {
  const cleanBase = normalizeBaseUrl(baseUrl);
  return `${cleanBase}/api/v1/events`;
}
