import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import 'event.dart';

class CrossPromoteConfig {
  /// Base API URL for the Cross-Promote server (e.g. `https://promo.myportfolio.com`).
  final String baseUrl;

  /// The unique registered identifier of the hosting app, used for self-exclusion.
  final String sourceAppId;

  /// This app's key, from its page in the dashboard. The dashboard only counts events that carry it.
  /// Pass it from the build (`--dart-define`), never write it in public code.
  final String? appKey;

  /// How long saved promotions are used before asking the server again (default: a day).
  final Duration cacheTtl;

  /// Target mobile operating system (`ios`, `android`, or `desktop`).
  final String? deviceOs;

  /// Target BCP-47 locale code (e.g. `en-US`, `ar-SA`).
  final String? locale;

  /// Categories to show promotions from (e.g. `['Games']`). Default: this app's own category.
  final List<String>? categories;

  /// HTTP request timeout (default: 5 seconds).
  final Duration timeout;

  /// Save icons and screenshots in [prefetch] (default: true).
  final bool saveImages;

  /// Where images are saved. null = the cache `CachedNetworkImage` reads.
  final BaseCacheManager? imageCache;

  /// How many screenshots of each app to save (default: 4, what fits on a card).
  final int savedScreenshots;

  /// Gets every event too, for the analytics the app already has. Release builds only, like our own count.
  final CrossPromoteEventHandler? onEvent;

  const CrossPromoteConfig({
    required this.baseUrl,
    required this.sourceAppId,
    this.appKey,
    this.cacheTtl = const Duration(days: 1),
    this.deviceOs,
    this.locale,
    this.categories,
    this.timeout = const Duration(seconds: 5),
    this.saveImages = true,
    this.imageCache,
    this.savedScreenshots = 4,
    this.onEvent,
  });

  CrossPromoteConfig copyWith({
    String? baseUrl,
    String? sourceAppId,
    String? appKey,
    Duration? cacheTtl,
    String? deviceOs,
    String? locale,
    List<String>? categories,
    Duration? timeout,
    bool? saveImages,
    BaseCacheManager? imageCache,
    int? savedScreenshots,
    CrossPromoteEventHandler? onEvent,
  }) {
    return CrossPromoteConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      sourceAppId: sourceAppId ?? this.sourceAppId,
      appKey: appKey ?? this.appKey,
      cacheTtl: cacheTtl ?? this.cacheTtl,
      deviceOs: deviceOs ?? this.deviceOs,
      locale: locale ?? this.locale,
      categories: categories ?? this.categories,
      timeout: timeout ?? this.timeout,
      saveImages: saveImages ?? this.saveImages,
      imageCache: imageCache ?? this.imageCache,
      savedScreenshots: savedScreenshots ?? this.savedScreenshots,
      onEvent: onEvent ?? this.onEvent,
    );
  }
}
