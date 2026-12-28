import 'package:animestream/animestream.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'verification_desktop.dart' if (dart.library.js_interop) 'verification_web.dart';

Future<bool> promptCloudflareVerification(Uri page) async {
  final context = AnimeStream.navigatorKey.currentState?.overlay?.context;
  if (context == null || !context.mounted) return false;
  return showCloudflareVerification(context, page);
}

Future<bool> openVerificationPage(Uri page) async {
  if (kIsWeb) return launchUrl(page, webOnlyWindowName: '_blank');
  try {
    if (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) {
      if (await launchUrl(page, mode: LaunchMode.inAppWebView)) return true;
    } else if (await openDesktopWindow(page)) {
      return true;
    }
  } catch (_) {
    // The native WebView runtime may be missing.
  }
  return launchUrl(page, mode: LaunchMode.externalApplication);
}

Future<bool> showCloudflareVerification(
  BuildContext context,
  Uri page, {
  Future<bool> Function(Uri) open = openVerificationPage,
}) async {
  bool opening = false;
  bool opened = false;
  bool failed = false;
  return await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setState) {
            Future<void> launch(Future<bool> Function() action) async {
              setState(() => opening = true);
              bool success;
              try {
                success = await action();
              } catch (_) {
                success = false;
              }
              if (!context.mounted) return;
              setState(() {
                opening = false;
                opened |= success;
                failed = !success;
              });
            }

            return AlertDialog(
              title: const Text('Cloudflare verification'),
              content: Text(
                failed
                    ? 'Could not open ${page.host}. Check your browser and try again.'
                    : 'Open ${page.host} and complete the check yourself. You can keep watching there. '
                          'Verification stays in that browser, so retrying in the app may still fail.',
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                if (!kIsWeb)
                  TextButton(
                    onPressed: opening
                        ? null
                        : () => launch(() => launchUrl(page, mode: LaunchMode.externalApplication)),
                    child: const Text('Use browser'),
                  ),
                TextButton(
                  onPressed: opening ? null : () => launch(() => open(page)),
                  child: Text(kIsWeb ? 'Open tab' : 'Open WebView'),
                ),
                if (opened)
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Retry in app')),
              ],
            );
          },
        ),
      ) ??
      false;
}
