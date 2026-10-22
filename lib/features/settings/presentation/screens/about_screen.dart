import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/demo/demo_mode.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../../../../core/widgets/settings_tile.dart';
import '../../domain/legal_document.dart';

/// Matches `version:` in pubspec.yaml. The project has no package-info
/// plugin, so this is kept in step by hand when the version is bumped.
const String appVersionLabel = '1.0.0 (1)';

/// About EYYE24, and the legal pages.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demoMode = ref.watch(demoModeProvider);

    return AppScaffold(
      title: 'About',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Center(
            child: Image.asset(
              'assets/images/eyye24_logo.png',
              height: 48,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Security · Safety · Healthcare',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 24),
          SettingsSection(
            children: [
              const SettingsTile(
                icon: Icons.tag_rounded,
                title: 'Version',
                subtitle: appVersionLabel,
              ),
              SettingsTile(
                icon: Icons.build_circle_outlined,
                title: 'Build',
                subtitle:
                    '${AppConfig.environment}'
                    '${demoMode ? ' · demo features on' : ''}',
              ),
              const SettingsTile(
                icon: Icons.public_rounded,
                title: 'Website',
                subtitle: 'eyye24.com',
              ),
            ],
          ),
          if (demoMode) ...[
            const SizedBox(height: 10),
            const AppNotice(
              message:
                  'This is a pre-release build for demonstration. Sign-in, '
                  'profile, family lists and invitations use the live server; '
                  'SOS and the map are '
                  'on-device demos.',
            ),
          ],
          const SizedBox(height: 20),
          SettingsSection(
            title: 'Legal',
            children: [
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

/// One legal page. See [LegalDocument]: this is a labelled outline, not the
/// final text.
class LegalDocumentScreen extends StatelessWidget {
  const LegalDocumentScreen({super.key, required this.document});

  /// Null when the route named a document that does not exist.
  final LegalDocument? document;

  @override
  Widget build(BuildContext context) {
    final document = this.document;
    if (document == null) {
      return const AppScaffold(
        title: 'Legal',
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('This document is not available.'),
          ),
        ),
      );
    }

    return AppScaffold(
      title: document.title,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const AppNotice(
            message:
                'Draft outline for preview. The final legal text has not '
                'been provided yet, so this page is not the binding '
                'document.',
          ),
          const SizedBox(height: 20),
          for (final (heading, body) in document.sections) ...[
            Text(heading, style: AppTextStyles.titleMedium),
            const SizedBox(height: 6),
            Text(
              body,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }
}
