class UrlHelper {
  /// Normalizes a user-provided base URL by trimming trailing slashes
  /// and any redundant `/api/v1` or `/api` suffixes, so endpoint paths
  /// can be appended consistently.
  static String normalizeBaseUrl(String rawUrl) {
    var url = rawUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }

    if (url.endsWith('/api/v1')) {
      url = url.substring(0, url.length - 7);
    } else if (url.endsWith('/api')) {
      url = url.substring(0, url.length - 4);
    }

    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }

    return url;
  }

  /// Builds the `/api/v1/feed` URL with required and optional query parameters.
  static Uri buildFeedUri({
    required String baseUrl,
    required String sourceAppId,
    String? os,
    String? locale,
    int? limit,
    List<String>? categories,
    String? view,
  }) {
    final cleanBase = normalizeBaseUrl(baseUrl);
    final queryParams = <String, String>{
      'source_app_id': sourceAppId,
      if (os != null && os.isNotEmpty) 'os': os,
      if (locale != null && locale.isNotEmpty) 'locale': locale,
      if (limit != null && limit > 0) 'limit': limit.toString(),
      if (categories != null && categories.isNotEmpty) 'categories': categories.join(','),
      if (view != null) 'view': view,
    };

    return Uri.parse('$cleanBase/api/v1/feed').replace(
      queryParameters: queryParams,
    );
  }

  /// Builds the `/api/v1/events` URL for telemetry ingestion.
  static Uri buildEventsUri(String baseUrl) {
    final cleanBase = normalizeBaseUrl(baseUrl);
    return Uri.parse('$cleanBase/api/v1/events');
  }
}
