import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../domain/legal_document.dart';
import 'privacy_security_screen.dart' show showUnavailableDialog;

/// Answers describe the app as it is built today; where a feature is not
/// connected yet, the answer says so.
const List<(String question, String answer)> _faqs = [
  (
    'What is a Safe Circle?',
    'A Safe Circle is your family group. One member creates it and invites '
        'the others. Each member has a permission level: View, Admin or '
        'Emergency Only.',
  ),
  (
    'How do I add a family member?',
    'Open Safe Circle, choose a family and tap "+ Add Member", then enter '
        'their mobile number. They can accept the invitation from Safe Circle '
        '→ Pending invitations.',
  ),
  (
    'How does SOS work?',
    'The SOS button on Home is for alerting your Safe Circle in an '
        'emergency. Sending real alerts is not connected yet — always call '
        'your local emergency number in an emergency.',
  ),
  (
    'Who can see my location?',
    'Only members of your Safe Circle, according to the tracking mode you '
        'choose in Settings → Location sharing. Live tracking is not '
        'connected yet.',
  ),
  (
    'Why am I not getting notifications?',
    'Check Settings → Notifications to see whether notifications are '
        'allowed for EYYE24 on this device.',
  ),
  (
    'What are guardian contacts?',
    'Two trusted numbers that receive the verification code if the app is '
        'deactivated or a critical setting is changed.',
  ),
];

/// Help & Support: FAQs, feedback, and the legal/about pages.
class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: 'Help & support',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text('Frequently asked questions', style: AppTextStyles.titleMedium),
          const SizedBox(height: 10),
          AppCard(
            padding: EdgeInsets.zero,
            radius: 20,
            child: Theme(
              // ExpansionTile draws its own dividers; the card has a border.
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: Column(
                children: [
                  for (final (question, answer) in _faqs)
                    ExpansionTile(
                      title: Text(
                        question,
                        style: AppTextStyles.bodyLarge.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      iconColor: AppColors.primary,
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      expandedAlignment: Alignment.centerLeft,
                      children: [
                        Text(
                          answer,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Contact',
            children: [
              SettingsTile(
                icon: Icons.rate_review_outlined,
                title: 'Send feedback',
                subtitle: 'Rate the app and tell us what to improve',
                onTap: () => context.push(RoutePaths.settingsFeedback),
              ),
              SettingsTile(
                icon: Icons.support_agent_rounded,
                title: 'Contact support',
                subtitle: 'Not available yet',
                onTap: () => showUnavailableDialog(
                  context,
                  title: 'Contact support',
                  message:
                      'Support contact details have not been published yet. '
                      'They will appear here once they are confirmed.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsSection(
            title: 'More',
            children: [
              SettingsTile(
                icon: Icons.info_outline_rounded,
                title: 'About EYYE24',
                onTap: () => context.push(RoutePaths.settingsAbout),
              ),
              for (final document in LegalDocument.values)
                SettingsTile(
                  icon: Icons.description_outlined,
                  title: document.title,
                  onTap: () => context.push(
                    RoutePaths.settingsLegalFor(document.name),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
