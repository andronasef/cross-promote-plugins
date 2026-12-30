import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;

import '../models/config.dart';
import '../models/promotion_item.dart';
import '../storage/storage_adapter.dart';
import '../utils/url_helper.dart';

class CrossPromoteClient {
  final CrossPromoteConfig config;
  final CrossPromoteStorage _storage;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  static const String _storageKeyPrefix = 'cross_promote_feed_v1_';
  /// Placement name of the "More from us" page. Showings there do not count toward the limits.
  static const String placementMore = 'more';

  /// Placement name of our video in place of a rewarded ad.
  static const String placementRewarded = 'rewarded';

  Future<SeenApps>? _seen;
  Future<Map<String, dynamic>>? _pace;
  String? _cardPlacement;
  ({DateTime at, Future<void> Function() send})? _lastClick;

  CrossPromoteClient({
    required this.config,
    CrossPromoteStorage? storage,
    http.Client? httpClient,
  })  : _storage = storage ?? InMemoryStorage(),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  String _cacheKey(bool more) => '$_storageKeyPrefix${config.sourceAppId}${more ? '_more' : ''}';
  String get _paceKey => 'cross_promote_pace_v1_${config.sourceAppId}';

  /// Generates a unique client event ID for impression deduplication.
  static String generateEventId() {
    final rand = Random().nextInt(1000000).toString().padLeft(6, '0');
    final ts = DateTime.now().microsecondsSinceEpoch;
    return 'cp_${ts}_$rand';
  }

  /// Filters out items where target_app_id matches the host's sourceAppId (FLUTTER-04).
  List<PromotionItem> _filterSelfExclusion(List<PromotionItem> items) {
    return items
        .where((promo) => promo.targetAppId != config.sourceAppId)
        .toList();
  }

  String get _seenKey => 'cross_promote_seen_v1_${config.sourceAppId}';

  Future<SeenApps> _loadSeen() => _seen ??= () async {
        try {
          return SeenApps.deserialize(await _storage.read(_seenKey));
        } catch (_) {
          return SeenApps();
        }
      }();

  /// Updates what this user saw. Returns how many times they have seen the app.
  Future<int> _remember(String targetAppId, String eventType, String? placement) async {
    final seen = await _loadSeen();
    if (eventType == 'click') {
      seen.noteClicked(targetAppId);
      await _storage.write(_seenKey, seen.serialize());
    } else if (eventType == 'impression' && placement != placementMore) {
      seen.noteShown(targetAppId, DateTime.now());
      await _storage.write(_seenKey, seen.serialize());
      if (placement != null && (placement == _cardPlacement || placement == placementRewarded)) {
        final pace = await _loadPace();
        placement == placementRewarded ? pace['rewarded'] = 0 : pace['seen'] = true;
        await _savePace();
      }
    }
    return seen.timesShown(targetAppId);
  }

  /// Leaves out this app itself, and apps that reached the show limit or were tapped.
  Future<List<PromotionItem>> _visible(CachedFeedData feed, bool more) async {
    if (more) {
      // The user asked for this page: nothing is hidden, and each group gets a new order every time.
      final items = _filterSelfExclusion(feed.promotions)..shuffle();
      return [...items.where((p) => p.primary), ...items.where((p) => !p.primary)];
    }
    final seen = await _loadSeen();
    final now = DateTime.now();
    return _filterSelfExclusion(feed.promotions)
        .where((p) => seen.mayShow(p.targetAppId, feed.rules, now))
        .toList();
  }

  /// Retrieves promotions with offline resilience & Stale-While-Revalidate (SWR) caching.
  Future<List<PromotionItem>> getPromotions({
    bool forceRefresh = false,
    int? limit,
    String? locale,
    String? os,
  }) =>
      _load(false, forceRefresh: forceRefresh, limit: limit, locale: locale, os: os);

  /// Every app for a "More from us" page, in a new order each time, the closest ones first.
  /// The show limits do not apply. Which apps it lists is set in the dashboard.
  Future<List<PromotionItem>> getMoreApps({bool forceRefresh = false, String? locale, String? os}) =>
      _load(true, forceRefresh: forceRefresh, locale: locale, os: os);

  Future<List<PromotionItem>> _load(
    bool more, {
    required bool forceRefresh,
    int? limit,
    String? locale,
    String? os,
  }) async {
    // 1. Check local cache
    CachedFeedData? cached;
    try {
      final raw = await _storage.read(_cacheKey(more));
      cached = CachedFeedData.deserialize(raw);
    } catch (_) {
      // Ignore cache read failures
    }

    if (cached != null && !forceRefresh) {
      final safeCached = await _visible(cached, more);
      // Trigger background revalidation (SWR)
      unawaited(_revalidate(
        more,
        cachedEtag: cached.etag,
        limit: limit,
        locale: locale,
        os: os,
      ));

      return safeCached;
    }

    // 2. Fetch fresh promotions from API
    try {
      final result = await _fetchNetwork(
        more,
        cachedEtag: forceRefresh ? null : cached?.etag,
        limit: limit,
        locale: locale,
        os: os,
      );

      if (result.isNotModified && cached != null) {
        // Cache is still valid per server HTTP 304
        return await _visible(cached, more);
      }

      if (result.promotions != null) {
        final safeItems = _filterSelfExclusion(result.promotions!);
        final newCache = CachedFeedData(
          promotions: safeItems,
          rules: result.rules,
          etag: result.etag,
          cachedAt: DateTime.now(),
        );
        await _storage.write(_cacheKey(more), CachedFeedData.serialize(newCache));
        return await _visible(newCache, more);
      }
    } catch (_) {
      // On network failure, fallback to stale cache if available
      if (cached != null) {
        return await _visible(cached, more);
      }
    }

    return const [];
  }

  /// Background revalidation worker for SWR pattern.
  Future<void> _revalidate(
    bool more, {
    String? cachedEtag,
    int? limit,
    String? locale,
    String? os,
  }) async {
    try {
      final result = await _fetchNetwork(
        more,
        cachedEtag: cachedEtag,
        limit: limit,
        locale: locale,
        os: os,
      );

      if (result.promotions != null) {
        final safeItems = _filterSelfExclusion(result.promotions!);
        final newCache = CachedFeedData(
          promotions: safeItems,
          rules: result.rules,
          etag: result.etag,
          cachedAt: DateTime.now(),
        );
        await _storage.write(_cacheKey(more), CachedFeedData.serialize(newCache));
      }
    } catch (_) {
      // Silent error during background revalidation
    }
  }

  Future<_FeedFetchResult> _fetchNetwork(
    bool more, {
    String? cachedEtag,
    int? limit,
    String? locale,
    String? os,
  }) async {
    final uri = UrlHelper.buildFeedUri(
      baseUrl: config.baseUrl,
      sourceAppId: config.sourceAppId,
      os: os ?? config.deviceOs,
      locale: locale ?? config.locale,
      limit: limit,
      categories: config.categories,
      view: more ? 'more' : null,
    );

    final headers = <String, String>{
      'Accept': 'application/json',
      if (cachedEtag != null && cachedEtag.isNotEmpty)
        'If-None-Match': cachedEtag,
    };

    final response = await _httpClient
        .get(uri, headers: headers)
        .timeout(config.timeout);

    if (response.statusCode == 304) {
      return _FeedFetchResult(isNotModified: true);
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(response.body);
      final rawPromotions = (decoded is Map ? decoded['promotions'] : null) as List? ?? [];
      final items = rawPromotions
          .whereType<Map<String, dynamic>>()
          .map((m) => PromotionItem.fromJson(m))
          .toList();

      final etag = response.headers['etag'] ?? response.headers['ETag'];
      final rules = decoded is Map ? decoded['rules'] : null;
      return _FeedFetchResult(
        promotions: items,
        rules: rules is Map<String, dynamic> ? ShowRules.fromJson(rules) : null,
        etag: etag,
      );
    }

    throw http.ClientException(
      'Feed request failed with status ${response.statusCode}',
      uri,
    );
  }

  /// The promotion is on screen. Counts as one showing, except on the "More from us" page ([placementMore]).
  void recordImpression({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
    String? placement,
  }) =>
      unawaited(_record('impression', campaignId, targetAppId,
          eventId: eventId, deviceOs: deviceOs, placement: placement));

  /// The user tapped the promotion. [element] is what they tapped: `button`, `icon`, `screenshot`, `card`.
  void recordClick({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
    String? placement,
    String? element,
  }) {
    _lastClick = (
      at: DateTime.now(),
      send: () => _record('quick_return', campaignId, targetAppId,
          deviceOs: deviceOs, placement: placement, element: element),
    );
    unawaited(_record('click', campaignId, targetAppId,
        eventId: eventId, deviceOs: deviceOs, placement: placement, element: element));
  }

  /// The user closed the promotion with the ×.
  void recordDismiss({required String campaignId, required String targetAppId, String? placement}) =>
      unawaited(_record('dismiss', campaignId, targetAppId, placement: placement));

  /// The user watched the trailer to the end.
  void recordVideoComplete({required String campaignId, required String targetAppId, String? placement}) =>
      unawaited(_record('video_complete', campaignId, targetAppId, placement: placement));

  /// Call when the app comes back to the front. Back within 5 seconds of a tap means the tap was
  /// probably an accident, and is reported as such.
  void appResumed() {
    final click = _lastClick;
    _lastClick = null;
    if (click != null && DateTime.now().difference(click.at) < const Duration(seconds: 5)) {
      unawaited(click.send());
    }
  }

  Future<void> _record(
    String eventType,
    String campaignId,
    String targetAppId, {
    String? eventId,
    String? deviceOs,
    String? placement,
    String? element,
  }) async {
    int? shows;
    try {
      shows = await _remember(targetAppId, eventType, placement);
    } catch (_) {
      // A storage failure must not stop telemetry
    }
    try {
      final payload = {
        'events': [
          {
            'event_id': eventId ?? generateEventId(),
            'campaign_id': campaignId,
            'source_app_id': config.sourceAppId,
            'target_app_id': targetAppId,
            'event_type': eventType,
            'device_os': deviceOs ?? config.deviceOs ?? 'ios',
            if (placement != null) 'placement': placement,
            if (element != null) 'element': element,
            if (shows != null) 'shows': shows,
          }
        ],
      };

      await _httpClient
          .post(
            UrlHelper.buildEventsUri(config.baseUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(config.timeout);
    } catch (_) {
      // Telemetry errors are intentionally silenced to avoid breaking host app UI
    }
  }

  Future<Map<String, dynamic>> _loadPace() => _pace ??= () async {
        try {
          return jsonDecode(await _storage.read(_paceKey) ?? '{}') as Map<String, dynamic>;
        } catch (_) {
          return <String, dynamic>{};
        }
      }();

  Future<void> _savePace() async {
    try {
      await _storage.write(_paceKey, jsonEncode(await _loadPace()));
    } catch (_) {
      // Pacing continues in memory
    }
  }

  Future<ShowRules> _cachedRules() async {
    try {
      final cached = CachedFeedData.deserialize(await _storage.read(_cacheKey(false)));
      return cached?.rules ?? const ShowRules();
    } catch (_) {
      return const ShowRules();
    }
  }

  /// Call once when the app opens. Returns the one placement, picked at random from [cardPlacements],
  /// that gets a card in this session, or null.
  ///
  /// One open in every N gets a card, at random. N is set in the dashboard (default 5, 0 = never); [every] overrides it. A card nobody saw stays due on the next opens, until
  /// [recordImpression] is called with that placement. The first session never gets one.
  Future<String?> startSession(List<String> cardPlacements, {int? every}) async {
    every ??= (await _cachedRules()).cardEvery;
    final pace = await _loadPace();
    final random = Random();
    final open = (pace['open'] as int?) ?? -1; // opens in the current round; -1 = first launch ever
    final pick = 1 + random.nextInt(max(1, every));
    _cardPlacement = null;
    if (open < 0) {
      pace.addAll({'open': 0, 'pick': pick, 'seen': false});
    } else {
      pace['open'] = open + 1;
      if (open + 1 > every && pace['seen'] == true) {
        pace.addAll({'open': 1, 'pick': pick, 'seen': false});
      }
      final due = min(pace['pick'] as int, every); // the setting may have changed since it was picked
      if (every > 0 && pace['seen'] != true && (pace['open'] as int) >= due && cardPlacements.isNotEmpty) {
        _cardPlacement = cardPlacements[random.nextInt(cardPlacements.length)];
      }
    }
    await _savePace();
    return _cardPlacement;
  }

  /// The promotion to show in place of the next rewarded ad, or null when it is AdMob's turn.
  ///
  /// Every Nth rewarded ad is ours (N is set in the dashboard, default 3, 0 = never; [every] overrides it), if an app with a trailer may still be shown. Calling this changes
  /// nothing, so call it early and load the video. If the video fails, show AdMob; ours stays next.
  Future<PromotionItem?> nextRewardedPromotion({int? every}) async {
    every ??= (await _cachedRules()).rewardedEvery;
    final others = ((await _loadPace())['rewarded'] as int?) ?? 0;
    if (every <= 0 || others < every - 1) return null;
    for (final promo in await getPromotions()) {
      if (promo.trailerUrl != null) return promo;
    }
    return null;
  }

  /// Call after a rewarded ad that was not ours.
  Future<void> recordOtherRewardedAd() async {
    final pace = await _loadPace();
    pace['rewarded'] = ((pace['rewarded'] as int?) ?? 0) + 1;
    await _savePace();
  }

  /// Clears stored cached promotions for the current source app.
  Future<void> clearCache() async {
    await _storage.delete(_cacheKey(false));
    await _storage.delete(_cacheKey(true));
  }

  /// Disposes client resources if owned.
  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}

class _FeedFetchResult {
  final bool isNotModified;
  final List<PromotionItem>? promotions;
  final ShowRules? rules;
  final String? etag;

  _FeedFetchResult({
    this.isNotModified = false,
    this.promotions,
    this.rules,
    this.etag,
  });
}
