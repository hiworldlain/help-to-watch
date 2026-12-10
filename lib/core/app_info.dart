/// Compile-time application version and GitHub repository metadata.
class AppInfo {
  static const String version = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.1.0',
  );

  static const String gitSha = String.fromEnvironment(
    'GIT_SHA',
    defaultValue: '',
  );

  static const String repoOwner = 'hiworldlain';
  static const String repoName = 'help-to-watch';
  static const String defaultBranch = 'main';

  static const String repoUrl = 'https://github.com/$repoOwner/$repoName';
  static const String releasesUrl = '$repoUrl/releases/latest';
  static const String mainBranchUrl = '$repoUrl/tree/$defaultBranch';

  static String get shortSha =>
      gitSha.length >= 7 ? gitSha.substring(0, 7) : gitSha;

  static String get displayVersion =>
      shortSha.isNotEmpty ? 'v$version ($shortSha)' : 'v$version';
}
