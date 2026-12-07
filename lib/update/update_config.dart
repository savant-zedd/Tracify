class UpdateConfig {
  UpdateConfig._();

  static const String owner = 'savant-zedd';
  static const String repo = 'Tracify';

  static const bool isConfigured = owner != '' && repo != '';

  static const String latestReleaseApi =
      'https://api.github.com/repos/$owner/$repo/releases/latest';

  static const String releasesPage =
      'https://github.com/$owner/$repo/releases';

  static const Duration checkInterval = Duration(hours: 6);
}