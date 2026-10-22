import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_notice.dart';
import '../../../../core/widgets/app_scaffold.dart';
import '../providers/feedback_controller.dart';

const int _minMessageLength = 10;
const int _maxMessageLength = 500;

/// Feedback / Ratings (docs/UI_UX_PLAN.md, Flow 13).
///
/// There is no feedback API yet, so a submission is saved on this device
/// only. The confirmation says exactly that — it never claims the feedback
/// reached EYYE24.
class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _formKey = GlobalKey<FormState>();
  final _messageController = TextEditingController();
  int _rating = 0;
  bool _submitted = false;

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  void _submit() {
    setState(() => _submitted = true);
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid || _rating == 0) return;
    FocusScope.of(context).unfocus();

    ref
        .read(feedbackProvider.notifier)
        .add(rating: _rating, message: _messageController.text.trim());
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Saved on this device. Feedback is not sent to EYYE24 yet.',
          ),
        ),
      );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(feedbackProvider).length;

    return AppScaffold(
      title: 'Send feedback',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppNotice(
                message:
                    'Feedback is not connected to a server yet. What you '
                    'write here is saved on this device only.',
              ),
              const SizedBox(height: 20),
              Text('How would you rate EYYE24?', style: AppTextStyles.titleMedium),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var star = 1; star <= 5; star++)
                    IconButton(
                      tooltip: '$star star${star == 1 ? '' : 's'}',
                      isSelected: star <= _rating,
                      onPressed: () => setState(() => _rating = star),
                      icon: const Icon(
                        Icons.star_outline_rounded,
                        size: 34,
                        color: AppColors.borderStrong,
                      ),
                      selectedIcon: const Icon(
                        Icons.star_rounded,
                        size: 34,
                        color: AppColors.accentYellow,
                      ),
                    ),
                ],
              ),
              if (_submitted && _rating == 0)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    'Choose a rating',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _messageController,
                minLines: 4,
                maxLines: 8,
                maxLength: _maxMessageLength,
                textCapitalization: TextCapitalization.sentences,
                autovalidateMode: _submitted
                    ? AutovalidateMode.onUserInteraction
                    : AutovalidateMode.disabled,
                decoration: const InputDecoration(
                  labelText: 'Your feedback',
                  hintText: 'What is working well? What should we improve?',
                  alignLabelWithHint: true,
                ),
                validator: (value) {
                  final length = (value ?? '').trim().length;
                  if (length == 0) return 'Enter your feedback';
                  if (length < _minMessageLength) {
                    return 'Please write at least $_minMessageLength characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              AppButton(label: 'Save Feedback', onPressed: _submit),
              if (saved > 0) ...[
                const SizedBox(height: 12),
                Text(
                  '$saved feedback entr${saved == 1 ? 'y' : 'ies'} saved on '
                  'this device.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
