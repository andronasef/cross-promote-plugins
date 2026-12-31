import '../models/promotion_item.dart';

/// The images worth saving for one app: its icon, the trailer's cover when the trailer comes first,
/// then its first [screenshots] pictures. Never videos. Banners only when there is nothing else, like the cards.
List<String> imagesOf(PromotionItem promo, int screenshots) {
  List<String> media(bool banner) => [
        for (final m in promo.media)
          if ((m.type == 'banner') == banner)
            if (m.type == 'video' ? m.thumbnailUrl : m.url case final url?) url,
      ];
  var shots = media(false);
  if (shots.isEmpty) shots = media(true);
  if (shots.isEmpty) shots = [if (promo.creativeUrl case final url?) url];
  return [
    if (promo.iconUrl case final url?) url,
    if (promo.trailerFirst)
      if (promo.trailerPosterUrl case final url?) url,
    ...shots.take(screenshots),
  ];
}
