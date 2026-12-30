import { describe, expect, it } from 'bun:test';
import {
  normalizeBaseUrl,
  buildFeedUrl,
  buildEventsUrl,
} from '../src/url-helper.js';

describe('cross-promote-rn: url-helper', () => {
  it('normalizeBaseUrl strips trailing slashes', () => {
    expect(normalizeBaseUrl('https://promo.example.com/')).toBe(
      'https://promo.example.com'
    );
    expect(normalizeBaseUrl('https://promo.example.com///')).toBe(
      'https://promo.example.com'
    );
  });

  it('normalizeBaseUrl strips redundant /api/v1 and /api suffixes', () => {
    expect(normalizeBaseUrl('https://promo.example.com/api/v1')).toBe(
      'https://promo.example.com'
    );
    expect(normalizeBaseUrl('https://promo.example.com/api/v1/')).toBe(
      'https://promo.example.com'
    );
    expect(normalizeBaseUrl('https://promo.example.com/api')).toBe(
      'https://promo.example.com'
    );
  });

  it('buildFeedUrl constructs accurate query parameters', () => {
    const url = buildFeedUrl('https://promo.example.com/api/v1', 'app_rn_host', {
      os: 'ios',
      locale: 'en-US',
      limit: 10,
    });

    const parsed = new URL(url);
    expect(parsed.origin).toBe('https://promo.example.com');
    expect(parsed.pathname).toBe('/api/v1/feed');
    expect(parsed.searchParams.get('source_app_id')).toBe('app_rn_host');
    expect(parsed.searchParams.get('os')).toBe('ios');
    expect(parsed.searchParams.get('locale')).toBe('en-US');
    expect(parsed.searchParams.get('limit')).toBe('10');
  });

  it('buildEventsUrl targets /api/v1/events', () => {
    expect(buildEventsUrl('https://promo.example.com')).toBe(
      'https://promo.example.com/api/v1/events'
    );
  });
});
