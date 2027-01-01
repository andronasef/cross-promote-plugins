import { describe, expect, it, beforeEach, afterEach } from 'bun:test';
import {
  CrossPromote,
  CrossPromoteClient,
  MemoryStorage,
  PLACEMENT_MORE,
  PLACEMENT_REWARDED,
  serializeCache,
  youtubeTrailer,
} from '../src/index.js';

describe('cross-promote-rn: CrossPromoteClient & Facade', () => {
  let storage: MemoryStorage;
  let originalFetch: typeof globalThis.fetch;

  beforeEach(() => {
    storage = new MemoryStorage();
    CrossPromote.reset();
    originalFetch = globalThis.fetch;
  });

  afterEach(() => {
    globalThis.fetch = originalFetch;
    CrossPromote.reset();
  });

  it('throws an Error when accessing CrossPromote.client before init', () => {
    expect(() => CrossPromote.client).toThrow(/not initialized/);
    expect(CrossPromote.isInitialized).toBe(false);
  });

  it('initializes the singleton instance cleanly (RN-01)', () => {
    CrossPromote.init(
      {
        baseUrl: 'https://promo.example.com',
        sourceAppId: 'app_rn_host',
      },
      storage
    );

    expect(CrossPromote.isInitialized).toBe(true);
    expect(CrossPromote.client.config.sourceAppId).toBe('app_rn_host');
    expect(CrossPromote.client.config.baseUrl).toBe('https://promo.example.com');
  });

  it('strictly enforces client-side self-exclusion (RN-04)', async () => {
    // Mock fetch returning self app and other app
    globalThis.fetch = (async (input: RequestInfo | URL) => {
      const urlStr = String(input);
      if (urlStr.includes('/api/v1/feed')) {
        return new Response(
          JSON.stringify({
            promotions: [
              {
                id: 'p_self',
                campaign_id: 'c_self',
                target_app_id: 'app_rn_host', // Self!
                title: 'Host App Self Promo',
                click_url: 'https://promo.example.com/l/self',
              },
              {
                id: 'p_other',
                campaign_id: 'c_other',
                target_app_id: 'app_other_friend', // Other!
                title: 'Other Portfolio App',
                click_url: 'https://promo.example.com/l/other',
              },
            ],
          }),
          {
            status: 200,
            headers: { etag: 'etag_rn_123', 'content-type': 'application/json' },
          }
        );
      }
      return new Response('Not found', { status: 404 });
    }) as typeof fetch;

    const client = new CrossPromoteClient(
      {
        baseUrl: 'https://promo.example.com',
        sourceAppId: 'app_rn_host',
      },
      storage
    );

    const promotions = await client.getPromotions({ forceRefresh: true });

    // Self must be filtered out
    expect(promotions.length).toBe(1);
    expect(promotions[0].targetAppId).toBe('app_other_friend');
    expect(promotions[0].title).toBe('Other Portfolio App');
  });

  it('serves cached promotions immediately and revalidates in background (RN-02, RN-03)', async () => {
    // Pre-seed storage
    const preseedData = {
      cachedAt: Date.now() - 2 * 86_400_000,
      etag: 'etag_cached_rn',
      promotions: [
        CrossPromoteClient.normalizePromotion({
          id: 'p_cached',
          campaign_id: 'c_cached',
          target_app_id: 'app_target_cached',
          title: 'Cached RN App',
          click_url: 'https://example.com/cached',
        }),
      ],
    };
    storage.setItem('cp_feed_v1_app_rn_host', serializeCache(preseedData));

    let networkCalled = false;
    let sentIfNoneMatch: string | null = null;

    globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
      networkCalled = true;
      sentIfNoneMatch = (init?.headers as Record<string, string>)?.[
        'If-None-Match'
      ] ?? null;
      // Return 304 Not Modified
      return new Response(null, { status: 304 });
    }) as typeof fetch;

    const client = new CrossPromoteClient(
      {
        baseUrl: 'https://promo.example.com',
        sourceAppId: 'app_rn_host',
      },
      storage
    );

    // Initial getPromotions without forceRefresh returns cached data immediately
    const items = await client.getPromotions();
    expect(items.length).toBe(1);
    expect(items[0].title).toBe('Cached RN App');

    // Wait for background SWR revalidation
    await new Promise((r) => setTimeout(r, 50));
    expect(networkCalled).toBe(true);
    expect(sentIfNoneMatch).toBe('etag_cached_rn');
  });

  it('dispatches telemetry asynchronously without blocking (RN-05)', async () => {
    const receivedBodies: any[] = [];

    globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
      const urlStr = String(input);
      if (urlStr.includes('/api/v1/events')) {
        if (init?.body) {
          receivedBodies.push(JSON.parse(String(init.body)));
        }
        return new Response(JSON.stringify({ success: true, processed: 1 }), {
          status: 200,
        });
      }
      return new Response('Not found', { status: 404 });
    }) as typeof fetch;

    const client = new CrossPromoteClient(
      {
        baseUrl: 'https://promo.example.com',
        sourceAppId: 'app_rn_host',
        deviceOs: 'ios',
      },
      storage
    );

    client.recordImpression({
      campaignId: 'c_rn_imp',
      targetAppId: 'target_app_rn',
    });

    client.recordClick({
      campaignId: 'c_rn_click',
      targetAppId: 'target_app_rn',
    });

    await new Promise((r) => setTimeout(r, 50));

    expect(receivedBodies.length).toBe(2);

    const impEvent = receivedBodies[0].events[0];
    expect(impEvent.event_type).toBe('impression');
    expect(impEvent.campaign_id).toBe('c_rn_imp');
    expect(impEvent.source_app_id).toBe('app_rn_host');
    expect(impEvent.target_app_id).toBe('target_app_rn');
    expect(impEvent.device_os).toBe('ios');
    expect(impEvent.event_id).toBeDefined();

    const clickEvent = receivedBodies[1].events[0];
    expect(clickEvent.event_type).toBe('click');
    expect(clickEvent.campaign_id).toBe('c_rn_click');
  });

  it('suppresses network errors safely during telemetry logging', async () => {
    globalThis.fetch = (async () => {
      throw new Error('Network offline');
    }) as typeof fetch;

    const client = new CrossPromoteClient(
      {
        baseUrl: 'https://promo.example.com',
        sourceAppId: 'app_rn_host',
      },
      storage
    );

    // Must not throw or crash
    client.recordImpression({
      campaignId: 'c1',
      targetAppId: 't1',
    });
    client.recordClick({
      campaignId: 'c1',
      targetAppId: 't1',
    });

    await new Promise((r) => setTimeout(r, 50));
    expect(true).toBe(true);
  });

  it('clearCache removes stored feed data', async () => {
    storage.setItem('cp_feed_v1_app_rn_host', 'cached_data');
    expect(storage.getItem('cp_feed_v1_app_rn_host')).toBe('cached_data');

    const client = new CrossPromoteClient(
      {
        baseUrl: 'https://promo.example.com',
        sourceAppId: 'app_rn_host',
      },
      storage
    );

    await client.clearCache();
    expect(storage.getItem('cp_feed_v1_app_rn_host')).toBeNull();
  });

  describe('placements', () => {
    let sent: any[];
    const item = (id: string, extra = {}) => ({ id, campaign_id: `app-${id}`, target_app_id: id, title: id, click_url: '', ...extra });
    const newClient = () => new CrossPromoteClient({ baseUrl: 'https://promo.test', sourceAppId: 'host' }, storage);
    const settle = () => new Promise((r) => setTimeout(r, 2));
    const promo = (id: string, placement: string) => ({ campaignId: `app-${id}`, targetAppId: id, placement });

    beforeEach(() => {
      sent = [];
      globalThis.fetch = (async (url: string, init?: RequestInit) => {
        if (init?.method === 'POST') {
          sent.push(...JSON.parse(String(init.body)).events);
          return new Response('{}');
        }
        const more = String(url).includes('view=more');
        const promotions = [
          ...(more ? [item('z', { primary: false })] : []),
          item('a'),
          item('b', { trailer_url: 'https://cdn.test/b.mp4' }),
          ...(more ? [item('c')] : []),
        ];
        return new Response(JSON.stringify({ promotions, rules: { max_shows: more ? null : 1, per_days: null, stop_after_click: !more } }));
      }) as unknown as typeof fetch;
    });

    it('More from us lists everything, closest first, in changing order, and uses no showings', async () => {
      const client = newClient();
      const orders = new Set<string>();
      for (let i = 0; i < 40; i++) {
        const ids = (await client.getMoreApps()).map((p) => p.targetAppId);
        expect(ids).toHaveLength(4);
        expect(ids[3]).toBe('z');
        orders.add(ids.join());
        client.recordImpression(promo('a', PLACEMENT_MORE));
      }
      expect(orders.size).toBeGreaterThan(1);
      await settle();
      expect(sent.at(-1).shows).toBe(0);
      expect((await client.getPromotions()).map((p) => p.targetAppId)).toEqual(['a', 'b']);
    });

    it('events say where, what and after how many showings; a fast return is reported once', async () => {
      const client = newClient();
      client.recordImpression(promo('a', 'discover'));
      await settle();
      client.recordClick({ ...promo('a', 'discover'), element: 'button' });
      await settle();
      client.appResumed();
      client.appResumed();
      client.recordDismiss(promo('b', 'folders'));
      await settle();
      expect(sent.map((e) => [e.event_type, e.placement, e.element, e.shows])).toEqual([
        ['impression', 'discover', undefined, 1],
        ['click', 'discover', 'button', 1],
        ['quick_return', 'discover', 'button', 1],
        ['dismiss', 'folders', undefined, 0],
      ]);
    });

    it('one card in every 5 opens, none in the first session, due until seen', async () => {
      expect(await newClient().startSession(['x'])).toBeNull();
      let due = 0;
      for (let i = 0; i < 9; i++) {
        const got = await newClient().startSession(['x']);
        if (due > 0) expect(got).toBe('x');
        if (got) due++;
      }
      expect(due).toBeGreaterThanOrEqual(5);
      let client = newClient();
      await client.startSession(['x']);
      client.recordImpression(promo('a', 'x'));
      await settle();
      for (let round = 0; round < 6; round++) {
        let cards = 0;
        for (let i = 0; i < 5; i++) {
          client = newClient();
          if (!(await client.startSession(['x']))) continue;
          cards++;
          client.recordImpression(promo('a', 'x'));
          await settle();
        }
        expect(cards).toBe(1);
      }
    });

    it('the dashboard sets how often, also when it changes in the middle of a round', async () => {
      const rules = (card_every: number, rewarded_every: number) =>
        storage.setItem('cp_feed_v1_host', serializeCache({
          cachedAt: Date.now(),
          promotions: [CrossPromoteClient.normalizePromotion(item('b', { trailer_url: 'https://cdn.test/b.mp4' }))],
          rules: { max_shows: null, per_days: null, stop_after_click: true, card_every, rewarded_every },
        }));
      rules(100, 1);
      await newClient().startSession(['x']);
      expect(await newClient().nextRewardedPromotion()).not.toBeNull();
      rules(0, 0);
      expect(await newClient().startSession(['x'])).toBeNull();
      expect(await newClient().nextRewardedPromotion()).toBeNull();
      rules(1, 3);
      expect(await newClient().startSession(['x'])).toBe('x');
    });

    it('every third rewarded ad is ours, and stays next until it is shown', async () => {
      let client = newClient();
      expect(await client.nextRewardedPromotion()).toBeNull();
      await client.recordOtherRewardedAd();
      await client.recordOtherRewardedAd();
      client = newClient();
      expect((await client.nextRewardedPromotion())?.trailerUrl).toBe('https://cdn.test/b.mp4');
      expect((await client.nextRewardedPromotion())?.targetAppId).toBe('b');
      client.recordImpression(promo('b', PLACEMENT_REWARDED));
      await settle();
      await client.recordOtherRewardedAd();
      expect(await client.nextRewardedPromotion()).toBeNull();
      await client.recordOtherRewardedAd();
      expect(await client.nextRewardedPromotion()).toBeNull(); // b reached its limit, no other trailer: AdMob
    });

    it('an app without a trailer is ours only with screenshots: true', async () => {
      const media = [{ type: 'screenshot', url: 'https://cdn.test/1.png' }];
      storage.setItem('cp_feed_v1_host', serializeCache({
        cachedAt: Date.now(),
        promotions: [item('bare'), item('shots', { media })].map((p) => CrossPromoteClient.normalizePromotion(p)),
        rules: { max_shows: null, per_days: null, stop_after_click: true, card_every: 1, rewarded_every: 1 },
      }));
      expect(await newClient().nextRewardedPromotion()).toBeNull();
      expect((await newClient().nextRewardedPromotion(undefined, { screenshots: true }))?.targetAppId).toBe('shots');
    });
  });

  describe('show limits', () => {
    let rules: Record<string, unknown> | undefined;
    const item = (id: string) => ({ id, campaign_id: `app-${id}`, target_app_id: id, title: id, click_url: '' });
    const newClient = () => new CrossPromoteClient({ baseUrl: 'https://promo.test', sourceAppId: 'host' }, storage);
    const ids = async (client: CrossPromoteClient) =>
      (await client.getPromotions({ forceRefresh: true })).map((p) => p.targetAppId);
    const show = async (client: CrossPromoteClient, id: string) => {
      client.recordImpression({ campaignId: `app-${id}`, targetAppId: id });
      await new Promise((r) => setTimeout(r, 1));
    };

    beforeEach(() => {
      rules = { max_shows: 3, per_days: null, stop_after_click: true };
      globalThis.fetch = (async () =>
        new Response(JSON.stringify({ promotions: [item('a'), item('b')], rules }))) as unknown as typeof fetch;
    });

    it('stops each app at its own limit, remembers it after a restart, and continues when raised', async () => {
      const client = newClient();
      for (let i = 0; i < 3; i++) {
        expect(await ids(client)).toEqual(['a', 'b']);
        await show(client, 'a');
      }
      expect(await ids(client)).toEqual(['b']);
      expect(await ids(newClient())).toEqual(['b']);

      rules = { ...rules, max_shows: 5 };
      const later = newClient();
      await show(later, 'a');
      expect(await ids(later)).toEqual(['a', 'b']);
      await show(later, 'a');
      expect(await ids(later)).toEqual(['b']);
    });

    it('counts only the last N days', async () => {
      rules = { max_shows: 1, per_days: 7, stop_after_click: true };
      const day = 86_400_000;
      storage.setItem('cp_seen_v1_host', JSON.stringify({ a: { at: [Date.now() - 8 * day] }, b: { at: [Date.now() - 6 * day] } }));
      expect(await ids(newClient())).toEqual(['a']);
    });

    it('stops an app after a tap, also in the cached feed', async () => {
      rules = { max_shows: null, per_days: null, stop_after_click: true };
      const client = newClient();
      expect(await ids(client)).toEqual(['a', 'b']);
      client.recordClick({ campaignId: 'app-a', targetAppId: 'a' });
      await new Promise((r) => setTimeout(r, 1));
      expect((await client.getPromotions()).map((p) => p.targetAppId)).toEqual(['b']);
    });

    it('has no limits when the server sends no rules', async () => {
      rules = undefined;
      const client = newClient();
      for (let i = 0; i < 5; i++) await show(client, 'a');
      expect(await ids(client)).toEqual(['a', 'b']);
    });
  });

  it('prefetch gets both lists and the first images once, never videos; a new language is asked for at once', async () => {
    const asked: string[] = [];
    const images: string[] = [];
    let online = true;
    globalThis.fetch = (async (input: RequestInfo | URL) => {
      if (!online) throw new Error('offline');
      const url = new URL(String(input));
      asked.push(url.searchParams.get('view') ?? 'cards');
      const media = ['banner', 'screenshot', 'video', 'screenshot'].map((type) => ({
        type, url: type, thumbnail_url: type === 'video' ? 'thumb' : null,
      }));
      return Response.json({
        promotions: [{ id: 'a', target_app_id: 'a', title: url.searchParams.get('locale'), icon_url: 'icon', trailer_url: 'trailer', media }],
      });
    }) as typeof fetch;
    const newClient = (locale: string, cacheTtlMs?: number) =>
      new CrossPromoteClient(
        { baseUrl: 'https://promo.test', sourceAppId: 'host', locale, cacheTtlMs, savedScreenshots: 2, prefetchImage: (url) => images.push(url) },
        storage
      );

    await newClient('en').prefetch();
    expect(asked).toEqual(['cards', 'more']);
    expect(images).toEqual(['icon', 'screenshot', 'thumb']);
    await newClient('en').prefetch();
    expect(asked).toHaveLength(2);
    await newClient('en', 0).prefetch();
    expect(asked).toHaveLength(4);

    const ar = newClient('ar');
    const [one] = await Promise.all([ar.getPromotions(), ar.getPromotions()]);
    expect(one[0].title).toBe('ar');
    expect(asked).toHaveLength(5);

    online = false;
    expect((await newClient('fr').getPromotions())[0].title).toBe('ar');
    expect(await newClient('en', 0).getMoreApps()).toHaveLength(1);
  });

  it('setLocale gets the new language ready, and later calls use it', async () => {
    const asked: string[] = [];
    globalThis.fetch = (async (input: RequestInfo | URL) => {
      const url = new URL(String(input));
      asked.push(`${url.searchParams.get('view') ?? 'cards'} ${url.searchParams.get('locale')}`);
      return Response.json({ promotions: [{ id: 'a', target_app_id: 'a', title: url.searchParams.get('locale') }] });
    }) as typeof fetch;
    const client = new CrossPromoteClient({ baseUrl: 'https://promo.test', sourceAppId: 'host', locale: 'en' }, storage);
    expect((await client.getPromotions())[0].title).toBe('en');
    await client.setLocale('ar');
    expect(asked).toEqual(['cards en', 'cards ar', 'more ar']);
    expect((await client.getPromotions())[0].title).toBe('ar');
    expect((await client.getMoreApps())[0].title).toBe('ar');
    expect(asked).toHaveLength(3);
  });

  it('picks the YouTube trailer that fits the screen, or the other one', () => {
    const [up, wide] = ['up', 'wide'];
    expect(youtubeTrailer({ trailerYoutubeUrl: up, trailerYoutubeLandscapeUrl: wide }, true)).toBe(wide);
    expect(youtubeTrailer({ trailerYoutubeUrl: up, trailerYoutubeLandscapeUrl: wide }, false)).toBe(up);
    expect(youtubeTrailer({ trailerYoutubeUrl: up }, true)).toBe(up);
    expect(youtubeTrailer({ trailerYoutubeLandscapeUrl: wide }, false)).toBe(wide);
    expect(youtubeTrailer({}, true)).toBeNull();
  });

  it('saves the trailer cover only when the trailer comes first', async () => {
    const images: string[] = [];
    const feedWith = (first: boolean) =>
      (async () =>
        Response.json({
          promotions: [{ id: 'a', target_app_id: 'a', title: 'a', icon_url: 'icon', trailer_url: 'v.mp4', trailer_poster_url: 'cover', trailer_youtube_url: 'yt', trailer_youtube_landscape_url: 'wide', trailer_first: first }],
        })) as unknown as typeof fetch;
    const client = () =>
      new CrossPromoteClient({ baseUrl: 'https://promo.test', sourceAppId: 'host', cacheTtlMs: 0, prefetchImage: (url) => images.push(url) }, storage);
    globalThis.fetch = feedWith(true);
    const [promo] = await client().getPromotions();
    expect(promo).toMatchObject({ trailerFirst: true, trailerPosterUrl: 'cover', trailerYoutubeUrl: 'yt', trailerYoutubeLandscapeUrl: 'wide' });
    await client().prefetch();
    expect(images).toContain('cover');
    images.length = 0;
    globalThis.fetch = feedWith(false);
    await client().prefetch();
    expect(images).not.toContain('cover');
  });

  it('with no connection images stop after 3 failures', async () => {
    globalThis.fetch = (async () =>
      Response.json({
        promotions: ['a', 'b', 'c', 'd'].map((id) => ({ id, target_app_id: id, title: id, icon_url: id })),
      })) as typeof fetch;
    let tries = 0;
    await new CrossPromoteClient(
      {
        baseUrl: 'https://promo.test',
        sourceAppId: 'host',
        prefetchImage: async () => {
          tries++;
          throw new Error('offline');
        },
      },
      storage
    ).prefetch();
    expect(tries).toBe(3);
  });

  it('every event also goes to the app, and an error there changes nothing', async () => {
    const events: { name: string; parameters: Record<string, string | number> }[] = [];
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    const posted: any[] = [];
    globalThis.fetch = (async (_: RequestInfo | URL, init?: RequestInit) => {
      if (init?.method === 'POST') posted.push(JSON.parse(String(init.body)).events[0]);
      return Response.json({ promotions: [{ id: 'a', campaign_id: 'c', target_app_id: 'a', title: 'App A' }] });
    }) as typeof fetch;
    const client = new CrossPromoteClient(
      {
        baseUrl: 'https://promo.test',
        sourceAppId: 'host',
        appKey: 'key',
        onEvent: (e) => {
          events.push(e);
          throw new Error('app analytics broke');
        },
      },
      storage
    );
    await client.getPromotions();
    client.recordClick({ campaignId: 'c', targetAppId: 'a', placement: 'folders', element: 'button' });
    await Bun.sleep(5);
    client.recordVideoStart({ targetAppId: 'a' });
    client.recordVideoClose({ targetAppId: 'a', seconds: 4 });
    await Bun.sleep(5);
    client.recordMoreOpen({ apps: 6 });
    await Bun.sleep(5);
    expect(events.map((e) => e.name)).toEqual([
      'cross_promote_click', 'cross_promote_video_start', 'cross_promote_video_close', 'cross_promote_more_open',
    ]);
    expect(events[0].parameters).toEqual({
      target_app_id: 'a', target_app_name: 'App A', placement: 'folders', element: 'button', shows: 0,
    });
    expect(events[2].parameters).toEqual({ target_app_id: 'a', target_app_name: 'App A', placement: 'rewarded', shows: 0, seconds: 4 });
    expect(events[3].parameters).toEqual({ placement: 'more', apps: 6 });
    expect(posted.map((e) => e.event_type)).toEqual(['click', 'video_start', 'video_close', 'more_open']);
    expect(posted.every((e) => e.app_key === 'key')).toBe(true);
    expect(posted[2]).toMatchObject({ seconds: 4, campaign_id: 'c', target_app_id: 'a' });
    expect(posted[3].target_app_id).toBeUndefined();
  });

  it('a development build shows promotions but sends no event anywhere', async () => {
    const dev = globalThis as { __DEV__?: boolean };
    dev.__DEV__ = true;
    try {
      let told = 0;
      let posted = 0;
      globalThis.fetch = (async (_: RequestInfo | URL, init?: RequestInit) => {
        if (init?.method === 'POST') posted++;
        return Response.json({ promotions: [{ id: 'a', campaign_id: 'c', target_app_id: 'a', title: 'App A' }] });
      }) as typeof fetch;
      const client = new CrossPromoteClient(
        { baseUrl: 'https://promo.test', sourceAppId: 'host', appKey: 'key', onEvent: () => void told++ },
        storage
      );
      expect(await client.getPromotions()).toHaveLength(1);
      client.recordImpression({ campaignId: 'c', targetAppId: 'a', placement: 'folders' });
      client.recordClick({ campaignId: 'c', targetAppId: 'a' });
      client.recordVideoStart({ targetAppId: 'a' });
      client.recordMoreOpen({ apps: 1 });
      client.appResumed();
      await Bun.sleep(20);
      expect([told, posted]).toEqual([0, 0]);
    } finally {
      delete dev.__DEV__;
    }
  });
});
