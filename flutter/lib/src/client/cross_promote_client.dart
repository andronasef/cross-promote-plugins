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
  Future<SeenApps>? _seen;

  CrossPromoteClient({
    required this.config,
    CrossPromoteStorage? storage,
    http.Client? httpClient,
  })  : _storage = storage ?? InMemoryStorage(),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  String get _cacheKey => '$_storageKeyPrefix${config.sourceAppId}';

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

  Future<void> _remember(String targetAppId, String eventType) async {
    final seen = await _loadSeen();
    if (eventType == 'click') {
      seen.noteClicked(targetAppId);
    } else {
      seen.noteShown(targetAppId, DateTime.now());
    }
    await _storage.write(_seenKey, seen.serialize());
  }

  /// Leaves out this app itself, and apps that reached the show limit or were tapped.
  Future<List<PromotionItem>> _visible(CachedFeedData feed) async {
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
  }) async {
    // 1. Check local cache
    CachedFeedData? cached;
    try {
      final raw = await _storage.read(_cacheKey);
      cached = CachedFeedData.deserialize(raw);
    } catch (_) {
      // Ignore cache read failures
    }

    if (cached != null && !forceRefresh) {
      final safeCached = await _visible(cached);
      // Trigger background revalidation (SWR)
      unawaited(_revalidate(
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
        cachedEtag: forceRefresh ? null : cached?.etag,
        limit: limit,
        locale: locale,
        os: os,
      );

      if (result.isNotModified && cached != null) {
        // Cache is still valid per server HTTP 304
        return await _visible(cached);
      }

      if (result.promotions != null) {
        final safeItems = _filterSelfExclusion(result.promotions!);
        final newCache = CachedFeedData(
          promotions: safeItems,
          rules: result.rules,
          etag: result.etag,
          cachedAt: DateTime.now(),
        );
        await _storage.write(_cacheKey, CachedFeedData.serialize(newCache));
        return await _visible(newCache);
      }
    } catch (_) {
      // On network failure, fallback to stale cache if available
      if (cached != null) {
        return await _visible(cached);
      }
    }

    return const [];
  }

  /// Background revalidation worker for SWR pattern.
  Future<void> _revalidate({
    String? cachedEtag,
    int? limit,
    String? locale,
    String? os,
  }) async {
    try {
      final result = await _fetchNetwork(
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
        await _storage.write(_cacheKey, CachedFeedData.serialize(newCache));
      }
    } catch (_) {
      // Silent error during background revalidation
    }
  }

  Future<_FeedFetchResult> _fetchNetwork({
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

  /// Fire-and-forget impression telemetry dispatch (FLUTTER-05).
  void recordImpression({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
  }) {
    unawaited(_sendTelemetryEvent(
      campaignId: campaignId,
      targetAppId: targetAppId,
      eventType: 'impression',
      eventId: eventId ?? generateEventId(),
      deviceOs: deviceOs ?? config.deviceOs ?? 'ios',
    ));
  }

  /// Fire-and-forget click telemetry dispatch (FLUTTER-05).
  void recordClick({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
  }) {
    unawaited(_sendTelemetryEvent(
      campaignId: campaignId,
      targetAppId: targetAppId,
      eventType: 'click',
      eventId: eventId ?? generateEventId(),
      deviceOs: deviceOs ?? config.deviceOs ?? 'ios',
    ));
  }

  /// Internal telemetry dispatch with exception suppression.
  Future<void> _sendTelemetryEvent({
    required String campaignId,
    required String targetAppId,
    required String eventType,
    required String eventId,
    required String deviceOs,
  }) async {
    try {
      await _remember(targetAppId, eventType);
    } catch (_) {
      // A storage failure must not stop telemetry
    }
    try {
      final uri = UrlHelper.buildEventsUri(config.baseUrl);
      final payload = {
        'events': [
          {
            'event_id': eventId,
            'campaign_id': campaignId,
            'source_app_id': config.sourceAppId,
            'target_app_id': targetAppId,
            'event_type': eventType,
            'device_os': deviceOs,
          }
        ],
      };

      await _httpClient
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(config.timeout);
    } catch (_) {
      // Telemetry errors are intentionally silenced to avoid breaking host app UI
    }
  }

  /// Clears stored cached promotions for the current source app.
  Future<void> clearCache() async {
    await _storage.delete(_cacheKey);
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
