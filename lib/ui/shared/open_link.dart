import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:url_launcher/url_launcher.dart';

import '../components/adaptive_sheet.dart';
import '../components/buttons.dart';
import '../components/dialog_actions.dart';
import 'theme/theme.dart';

final _log = Logger('sentorr.links');

/// Opens [url] in the browser; without one, e.g. on a TV, shows the link to
/// copy or type elsewhere.
Future<void> openLink(BuildContext context, Uri url) async {
  try {
    if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    _log.info('Nothing on this device opens $url');
  } catch (error) {
    _log.info('Could not open $url: $error');
  }
  if (!context.mounted) return;
  await showAdaptiveSheet<void>(
    context,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "Couldn't open a browser",
          style: context.type.title.copyWith(color: context.colors.foreground),
        ),
        const SizedBox(height: Space.s8),
        SelectableText(
          '$url',
          style: context.type.body.copyWith(
            color: context.colors.foregroundSecondary,
          ),
        ),
        const SizedBox(height: Space.s24),
        DialogActions(
          children: [
            SButton(
              label: 'Close',
              onPressed: () => Navigator.of(context).pop(),
            ),
            SButton.primary(
              label: 'Copy link',
              icon: Icons.copy_rounded,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: '$url'));
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ],
    ),
  );
}
