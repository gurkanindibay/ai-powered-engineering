import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'sp_feedback.dart';

/// Opens [uri] in an external application; returns whether it was launched.
typedef SpUriLauncher = Future<bool> Function(Uri uri);

Future<bool> defaultSpUriLauncher(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// `https://wa.me/?text=<encoded text>`: opens WhatsApp's contact picker with
/// [text] prefilled.
Uri whatsAppShareUri(String text) => Uri.https('wa.me', '/', {'text': text});

/// Shares [text] through WhatsApp and reports a failure through [SpToast].
///
/// [launcher] is injectable for tests. Returns whether the share link opened.
Future<bool> spShareViaWhatsApp(
  BuildContext context,
  String text, {
  SpUriLauncher launcher = defaultSpUriLauncher,
  String failureMessage =
      'WhatsApp açılamadı. Lütfen bağlantıyı kopyalayıp elle paylaşın.',
}) async {
  var launched = false;
  try {
    launched = await launcher(whatsAppShareUri(text));
  } catch (_) {
    launched = false;
  }
  if (!launched && context.mounted) SpToast.error(context, failureMessage);
  return launched;
}
