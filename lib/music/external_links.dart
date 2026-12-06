import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/common.dart';

/// Opens [url] in the phone's own browser (never inside Tracify).
Future<bool> openExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

Future<void> openExternalWithFeedback(BuildContext context, String url) async {
  final ok = await openExternalUrl(url);
  if (!ok && context.mounted) {
    showTSnack(context, 'Could not open the browser.', error: true);
  }
}
