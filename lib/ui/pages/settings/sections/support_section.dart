import 'package:flutter/material.dart';

import '../../../components/buttons.dart';
import '../../../shared/open_link.dart';
import '../settings_group.dart';

class SupportSection extends StatelessWidget {
  const SupportSection({super.key});

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: 'Support Sentorr',
    description: 'Help keep Sentorr growing',
    children: [
      SettingsTile(
        icon: Icons.volunteer_activism_outlined,
        title: 'GitHub Sponsors',
        subtitle: 'Support ongoing development',
        keywords: 'sponsor donate funding money open source',
        trailing: SButton(
          label: 'Sponsor',
          onPressed: () => openLink(
            context,
            Uri.parse('https://github.com/sponsors/SenZmaKi'),
          ),
        ),
      ),
      SettingsTile(
        icon: Icons.star_outline_rounded,
        title: 'Star Sentorr on GitHub',
        subtitle: 'Help more people discover Sentorr',
        keywords:
            'repository source code community support feedback '
            'bug report issue help contact',
        trailing: SButton(
          label: 'Open GitHub',
          onPressed: () => openLink(
            context,
            Uri.parse('https://github.com/SenZmaKi/Sentorr'),
          ),
        ),
      ),
    ],
  );
}
