class CrossPromoteConfig {
  /// Base API URL for the Cross-Promote server (e.g. `https://promo.myportfolio.com`).
  final String baseUrl;

  /// The unique registered identifier of the hosting app, used for self-exclusion.
  final String sourceAppId;

  /// Time-to-live duration for local promotion caching (default: 1 hour).
  final Duration cacheTtl;

  /// Target mobile operating system (`ios`, `android`, or `desktop`).
  final String? deviceOs;

  /// Target BCP-47 locale code (e.g. `en-US`, `ar-SA`).
  final String? locale;

  /// Categories to show promotions from (e.g. `['Games']`). Default: this app's own category.
  final List<String>? categories;

  /// HTTP request timeout (default: 5 seconds).
  final Duration timeout;

  const CrossPromoteConfig({
    required this.baseUrl,
    required this.sourceAppId,
    this.cacheTtl = const Duration(hours: 1),
    this.deviceOs,
    this.locale,
    this.categories,
    this.timeout = const Duration(seconds: 5),
  });

  CrossPromoteConfig copyWith({
    String? baseUrl,
    String? sourceAppId,
    Duration? cacheTtl,
    String? deviceOs,
    String? locale,
    List<String>? categories,
    Duration? timeout,
  }) {
    return CrossPromoteConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      sourceAppId: sourceAppId ?? this.sourceAppId,
      cacheTtl: cacheTtl ?? this.cacheTtl,
      deviceOs: deviceOs ?? this.deviceOs,
      locale: locale ?? this.locale,
      categories: categories ?? this.categories,
      timeout: timeout ?? this.timeout,
    );
  }
}
