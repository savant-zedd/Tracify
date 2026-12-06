/// Jamendo is a free catalogue of Creative Commons music with a public API.
/// No server is needed: the API only requires a free client id.
///
/// 1. Register at https://devportal.jamendo.com and create an application.
/// 2. Paste your client id below.
///
/// Jamendo's API terms allow free use for NON-COMMERCIAL apps only. If Tracify
/// ever shows ads or charges money, contact Jamendo licensing first.
class MusicConfig {
  static const String clientId = '9994a0c7';
  static const String baseUrl = 'https://api.jamendo.com/v3.0';
  static bool get configured =>
      clientId.isNotEmpty && clientId != 'YOUR_JAMENDO_CLIENT_ID';
}
