import 'dart:async';

/// Gets every event the SDK records. Send it to the analytics the app already has.
typedef CrossPromoteEventHandler = FutureOr<void> Function(
    CrossPromoteEvent event);

/// One thing the user did with a promotion. The full list is in the README of the plugins repo.
class CrossPromoteEvent {
  /// `impression`, `click`, `dismiss`, `quick_return`, `video_start`, `video_complete`, `video_close`
  /// or `more_open`.
  final String type;

  /// The promoted app. null only for `more_open`.
  final String? targetAppId;

  /// Its title, in the language it was shown in.
  final String? targetAppName;

  /// Where: the screen (`folders`, `discover`), `rewarded` for our video, `more` for the "More from us" page.
  final String? placement;

  /// What was tapped, on `click` and `quick_return`: `button`, `icon`, `screenshot`, `preview` or `card`.
  /// `preview` on `video_start` and `video_close` when the video is the card's App Preview.
  final String? element;

  /// How many times this user has seen this app.
  final int? shows;

  /// Seconds of the video watched, on `video_close`.
  final int? seconds;

  /// Apps on the page, on `more_open`.
  final int? apps;

  const CrossPromoteEvent({
    required this.type,
    this.targetAppId,
    this.targetAppName,
    this.placement,
    this.element,
    this.shows,
    this.seconds,
    this.apps,
  });

  /// Event name, e.g. `cross_promote_click`. Fits Firebase, Amplitude, Mixpanel and the others.
  String get name => 'cross_promote_$type';

  /// Event parameters: only text and whole numbers, texts at most 100 characters, nothing empty.
  Map<String, Object> get parameters => {
        if (targetAppId case final value?) 'target_app_id': value,
        if (targetAppName case final value?)
          'target_app_name':
              value.length > 100 ? value.substring(0, 100) : value,
        if (placement case final value?) 'placement': value,
        if (element case final value?) 'element': value,
        if (shows case final value?) 'shows': value,
        if (seconds case final value?) 'seconds': value,
        if (apps case final value?) 'apps': value,
      };
}
