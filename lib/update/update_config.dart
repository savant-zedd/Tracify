class UpdateConfig {
  UpdateConfig._();

  static const String owner = 'savant-zedd';
  static const String repo = 'Tracify';

  static bool get isConfigured =>
      owner.isNotEmpty &&
      !owner.startsWith('YOUR_') &&
      repo.isNotEmpty;

  static String get latestReleaseApi =>
      'https://api.github.com/repos/$owner/$repo/releases/latest';

  static String get releasesPage =>
      'https://github.com/$owner/$repo/releases';

  static const Duration checkInterval =
      Duration(hours: 6);
}