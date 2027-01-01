class StoreUrls {
  final String? ios;
  final String? android;
  final String? web;

  const StoreUrls({
    this.ios,
    this.android,
    this.web,
  });

  factory StoreUrls.fromJson(Map<String, dynamic> json) {
    return StoreUrls(
      ios: json['ios'] as String?,
      android: json['android'] as String?,
      web: json['web'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (ios != null) 'ios': ios,
      if (android != null) 'android': android,
      if (web != null) 'web': web,
    };
  }

  @override
  String toString() => 'StoreUrls(ios: $ios, android: $android, web: $web)';
}

/// A screenshot, banner or video of the promoted app, already filtered for this device's platform.
class PromotionMedia {
  /// `screenshot`, `banner` or `video`. Ignore values you do not know.
  final String type;
  final String url;

  /// Still image to show before a video plays.
  final String? thumbnailUrl;

  const PromotionMedia({required this.type, required this.url, this.thumbnailUrl});

  factory PromotionMedia.fromJson(Map<String, dynamic> json) {
    return PromotionMedia(
      type: (json['type'] ?? '') as String,
      url: (json['url'] ?? '') as String,
      thumbnailUrl: (json['thumbnail_url'] ?? json['thumbnailUrl']) as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'url': url,
      if (thumbnailUrl != null) 'thumbnail_url': thumbnailUrl,
    };
  }
}

class PromotionItem {
  final String id;
  final String campaignId;
  final String targetAppId;
  final String title;
  final String? tagline;
  final String? description;
  final String? iconUrl;
  final String? creativeUrl;

  /// Screenshots, banners and videos in display order. Empty when the app has none.
  final List<PromotionMedia> media;

  /// Video ad as a direct file, in the user's language or the closest one that has it.
  final String? trailerUrl;

  /// Video ad as a YouTube link, in the user's language or the closest one that has it.
  /// Play it in a web view, with the screenshots when it does not start.
  final String? trailerYoutubeUrl;

  /// A landscape version of [trailerYoutubeUrl], when the app has one. Use [youtubeTrailer] to pick.
  final String? trailerYoutubeLandscapeUrl;

  /// Still image shown in place of [trailerUrl] until it plays. Saved for offline use when [trailerFirst].
  final String? trailerPosterUrl;

  /// Show [trailerUrl] as the first picture of the card, like a store's App Preview:
  /// playing by itself (muted) on a card, waiting for a tap on the "More from us" page.
  /// Always false without a trailer.
  final bool trailerFirst;

  /// `false` only in the "More from us" list, for apps shown because it lists all apps.
  final bool primary;
  final String? category;
  final String clickUrl;
  final StoreUrls storeUrls;

  const PromotionItem({
    required this.id,
    required this.campaignId,
    required this.targetAppId,
    required this.title,
    this.tagline,
    this.description,
    this.iconUrl,
    this.creativeUrl,
    this.media = const [],
    this.trailerUrl,
    this.trailerYoutubeUrl,
    this.trailerYoutubeLandscapeUrl,
    this.trailerPosterUrl,
    this.trailerFirst = false,
    this.primary = true,
    this.category,
    required this.clickUrl,
    required this.storeUrls,
  });

  /// The YouTube trailer that fits the screen: the landscape one when it is wider than tall, else the portrait
  /// one. When that one is missing, the other. Null when the app has none.
  String? youtubeTrailer({required bool landscape}) => landscape
      ? trailerYoutubeLandscapeUrl ?? trailerYoutubeUrl
      : trailerYoutubeUrl ?? trailerYoutubeLandscapeUrl;

  /// Factory constructor supporting both camelCase and snake_case API payload fields.
  factory PromotionItem.fromJson(Map<String, dynamic> json) {
    final rawStoreUrls = json['store_urls'] ?? json['storeUrls'];
    final storeUrls = rawStoreUrls is Map<String, dynamic>
        ? StoreUrls.fromJson(rawStoreUrls)
        : const StoreUrls();

    return PromotionItem(
      id: (json['id'] ?? json['campaign_id'] ?? json['campaignId'] ?? '') as String,
      campaignId: (json['campaign_id'] ?? json['campaignId'] ?? json['id'] ?? '') as String,
      targetAppId: (json['target_app_id'] ?? json['targetAppId'] ?? '') as String,
      title: (json['title'] ?? '') as String,
      tagline: (json['tagline'] as String?),
      description: (json['description'] as String?),
      iconUrl: (json['icon_url'] ?? json['iconUrl']) as String?,
      creativeUrl: (json['creative_url'] ?? json['creativeUrl']) as String?,
      media: [
        for (final m in (json['media'] as List?) ?? const [])
          if (m is Map<String, dynamic>) PromotionMedia.fromJson(m),
      ],
      trailerUrl: (json['trailer_url'] ?? json['trailerUrl']) as String?,
      trailerYoutubeUrl:
          (json['trailer_youtube_url'] ?? json['trailerYoutubeUrl']) as String?,
      trailerYoutubeLandscapeUrl: (json['trailer_youtube_landscape_url'] ??
          json['trailerYoutubeLandscapeUrl']) as String?,
      trailerPosterUrl:
          (json['trailer_poster_url'] ?? json['trailerPosterUrl']) as String?,
      trailerFirst: (json['trailer_first'] ?? json['trailerFirst']) == true,
      primary: json['primary'] != false,
      category: json['category'] as String?,
      clickUrl: (json['click_url'] ?? json['clickUrl'] ?? '') as String,
      storeUrls: storeUrls,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'campaign_id': campaignId,
      'target_app_id': targetAppId,
      'title': title,
      if (tagline != null) 'tagline': tagline,
      if (description != null) 'description': description,
      if (iconUrl != null) 'icon_url': iconUrl,
      if (creativeUrl != null) 'creative_url': creativeUrl,
      if (media.isNotEmpty) 'media': [for (final m in media) m.toJson()],
      if (trailerUrl != null) 'trailer_url': trailerUrl,
      if (trailerYoutubeUrl != null) 'trailer_youtube_url': trailerYoutubeUrl,
      if (trailerYoutubeLandscapeUrl != null)
        'trailer_youtube_landscape_url': trailerYoutubeLandscapeUrl,
      if (trailerPosterUrl != null) 'trailer_poster_url': trailerPosterUrl,
      if (trailerFirst) 'trailer_first': true,
      if (!primary) 'primary': false,
      if (category != null) 'category': category,
      'click_url': clickUrl,
      'store_urls': storeUrls.toJson(),
    };
  }

  @override
  String toString() =>
      'PromotionItem(id: $id, campaignId: $campaignId, targetAppId: $targetAppId, title: $title)';
}
