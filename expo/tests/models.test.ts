import { describe, expect, it } from 'bun:test';
import { CrossPromoteClient } from '../src/client.js';
import { buildFeedUrl } from '../src/url-helper.js';

describe('cross-promote-rn: models & normalization', () => {
  it('normalizes snake_case feed API payloads', () => {
    const raw = {
      id: 'p_100',
      campaign_id: 'c_100',
      target_app_id: 'app_target_1',
      title: 'Workout Tracker',
      tagline: 'Get fit today',
      description: 'The easiest way to track workouts.',
      icon_url: 'https://promo.example.com/icon.webp',
      creative_url: 'https://promo.example.com/banner.webp',
      category: 'Health & Fitness',
      click_url: 'https://promo.example.com/l/workout',
      store_urls: {
        ios: 'https://apps.apple.com/app/1',
        android: 'https://play.google.com/store/apps/details?id=workout',
        web: 'https://workout.com',
      },
    };

    const item = CrossPromoteClient.normalizePromotion(raw);

    // Primary camelCase
    expect(item.id).toBe('p_100');
    expect(item.campaignId).toBe('c_100');
    expect(item.targetAppId).toBe('app_target_1');
    expect(item.title).toBe('Workout Tracker');
    expect(item.tagline).toBe('Get fit today');
    expect(item.iconUrl).toBe('https://promo.example.com/icon.webp');
    expect(item.clickUrl).toBe('https://promo.example.com/l/workout');
    expect(item.storeUrls.ios).toBe('https://apps.apple.com/app/1');
    expect(item.storeUrls.android).toBe(
      'https://play.google.com/store/apps/details?id=workout'
    );
    expect(item.storeUrls.web).toBe('https://workout.com');

    // Dual casing aliases
    expect(item.campaign_id).toBe('c_100');
    expect(item.target_app_id).toBe('app_target_1');
    expect(item.icon_url).toBe('https://promo.example.com/icon.webp');
    expect(item.click_url).toBe('https://promo.example.com/l/workout');
    expect(item.store_urls.ios).toBe('https://apps.apple.com/app/1');
  });

  it('normalizes media, and defaults to an empty list', () => {
    const item = CrossPromoteClient.normalizePromotion({
      media: [{ type: 'video', url: 'https://cdn.example.com/a.mp4', thumbnail_url: 'https://cdn.example.com/a.png' }],
    });
    expect(item.media).toEqual([
      { type: 'video', url: 'https://cdn.example.com/a.mp4', thumbnailUrl: 'https://cdn.example.com/a.png' },
    ]);
    expect(CrossPromoteClient.normalizePromotion(item).media).toEqual(item.media);
    expect(CrossPromoteClient.normalizePromotion({}).media).toEqual([]);
  });

  it('normalizes camelCase feed API payloads', () => {
    const raw = {
      campaignId: 'c_200',
      targetAppId: 'app_target_2',
      title: 'Recipe Book',
      iconUrl: 'https://promo.example.com/recipe.webp',
      clickUrl: 'https://promo.example.com/l/recipe',
      storeUrls: {
        ios: 'https://apps.apple.com/app/2',
      },
    };

    const item = CrossPromoteClient.normalizePromotion(raw);

    expect(item.campaignId).toBe('c_200');
    expect(item.targetAppId).toBe('app_target_2');
    expect(item.title).toBe('Recipe Book');
    expect(item.tagline).toBeNull();
    expect(item.iconUrl).toBe('https://promo.example.com/recipe.webp');
    expect(item.clickUrl).toBe('https://promo.example.com/l/recipe');
    expect(item.storeUrls.ios).toBe('https://apps.apple.com/app/2');
    expect(item.storeUrls.android).toBeNull();
  });
});

describe('categories', () => {
  it('are sent only when given', () => {
    expect(buildFeedUrl('https://x.test', 'a', { categories: ['Games', 'Sounds & Co'] })).toContain('categories=Games%2CSounds+%26+Co');
    expect(buildFeedUrl('https://x.test', 'a', {})).not.toContain('categories');
  });
});
