import 'dart:convert';
import '../models/promotion_item.dart';

abstract class CrossPromoteStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class InMemoryStorage implements CrossPromoteStorage {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }

  void clear() => _data.clear();
}

/// Limits set in the dashboard for this app. The SDK applies them, so the host app has nothing to do.
class ShowRules {
  /// Times one user sees each promoted app. null = no limit.
  final int? maxShows;

  /// The limit counts the last N days. null = forever.
  final int? perDays;

  /// Stop showing an app the user already tapped.
  final bool stopAfterClick;

  /// One card in every N app opens. 0 = never.
  final int cardEvery;

  /// Every Nth rewarded ad is our own trailer. 0 = never.
  final int rewardedEvery;

  const ShowRules({
    this.maxShows,
    this.perDays,
    this.stopAfterClick = false,
    this.cardEvery = 5,
    this.rewardedEvery = 3,
  });

  factory ShowRules.fromJson(Map<String, dynamic> json) => ShowRules(
        maxShows: (json['max_shows'] as num?)?.toInt(),
        perDays: (json['per_days'] as num?)?.toInt(),
        stopAfterClick: json['stop_after_click'] == true,
        cardEvery: (json['card_every'] as num?)?.toInt() ?? 5,
        rewardedEvery: (json['rewarded_every'] as num?)?.toInt() ?? 3,
      );

  Map<String, dynamic> toJson() => {
        'max_shows': maxShows,
        'per_days': perDays,
        'stop_after_click': stopAfterClick,
        'card_every': cardEvery,
        'rewarded_every': rewardedEvery,
      };
}

/// What this user already saw, by promoted app ID.
class SeenApps {
  static const _maxRemembered = 100; // the dashboard allows limits up to 100

  final Map<String, List<int>> _shownAt = {};
  final Set<String> _clicked = {};

  SeenApps();

  factory SeenApps.deserialize(String? raw) {
    final seen = SeenApps();
    try {
      final json = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
      (json['shown_at'] as Map<String, dynamic>? ?? {}).forEach((id, times) =>
          seen._shownAt[id] = (times as List).cast<int>().toList());
      seen._clicked.addAll((json['clicked'] as List? ?? []).cast<String>());
    } catch (_) {
      // Start counting again on a corrupted payload
    }
    return seen;
  }

  String serialize() =>
      jsonEncode({'shown_at': _shownAt, 'clicked': _clicked.toList()});

  void noteShown(String targetAppId, DateTime now) {
    final times = _shownAt.putIfAbsent(targetAppId, () => [])
      ..add(now.millisecondsSinceEpoch);
    if (times.length > _maxRemembered) times.removeAt(0);
  }

  void noteClicked(String targetAppId) => _clicked.add(targetAppId);

  int timesShown(String targetAppId) => _shownAt[targetAppId]?.length ?? 0;

  /// Counts are kept as times, so a limit changed later applies to past showings.
  bool mayShow(String targetAppId, ShowRules? rules, DateTime now) {
    if (rules == null) return true;
    if (rules.stopAfterClick && _clicked.contains(targetAppId)) return false;
    final max = rules.maxShows;
    if (max == null) return true;
    final days = rules.perDays;
    final since = days == null
        ? 0
        : now.millisecondsSinceEpoch - days * Duration.millisecondsPerDay;
    return (_shownAt[targetAppId] ?? const []).where((t) => t > since).length <
        max;
  }
}

class CachedFeedData {
  final List<PromotionItem> promotions;
  final ShowRules? rules;
  final String? etag;

  /// The language it was asked for in.
  final String? locale;
  final DateTime cachedAt;

  const CachedFeedData({
    required this.promotions,
    this.rules,
    this.etag,
    this.locale,
    required this.cachedAt,
  });

  bool isFresh(Duration ttl) {
    return DateTime.now().difference(cachedAt).abs() <
        ttl; // abs: the phone's clock may have been moved back
  }

  Map<String, dynamic> toJson() {
    return {
      'cached_at': cachedAt.toIso8601String(),
      if (etag != null) 'etag': etag,
      if (locale != null) 'locale': locale,
      if (rules != null) 'rules': rules!.toJson(),
      'promotions': promotions.map((p) => p.toJson()).toList(),
    };
  }

  factory CachedFeedData.fromJson(Map<String, dynamic> json) {
    final cachedAtStr = json['cached_at'] as String?;
    final cachedAt = cachedAtStr != null
        ? DateTime.tryParse(cachedAtStr) ?? DateTime.now()
        : DateTime.now();

    final etag = json['etag'] as String?;
    final rawList = json['promotions'] as List? ?? [];
    final promotions = rawList
        .whereType<Map<String, dynamic>>()
        .map((m) => PromotionItem.fromJson(m))
        .toList();

    return CachedFeedData(
      promotions: promotions,
      rules: json['rules'] is Map<String, dynamic>
          ? ShowRules.fromJson(json['rules'] as Map<String, dynamic>)
          : null,
      etag: etag,
      locale: json['locale'] as String?,
      cachedAt: cachedAt,
    );
  }

  static String serialize(CachedFeedData data) => jsonEncode(data.toJson());

  static CachedFeedData? deserialize(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return CachedFeedData.fromJson(decoded);
      }
    } catch (_) {
      // Return null on corrupted storage payload
    }
    return null;
  }
}
