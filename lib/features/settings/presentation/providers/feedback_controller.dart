import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/user_scoped_notifier.dart';

/// Feedback the user wrote in Help & Support.
///
/// There is no feedback API yet: entries are kept on this device only and
/// are NOT delivered to EYYE24 — the screen says so instead of claiming the
/// feedback was sent.
class FeedbackEntry {
  const FeedbackEntry({
    required this.rating,
    required this.message,
    required this.createdAt,
  });

  /// 1–5.
  final int rating;
  final String message;
  final DateTime createdAt;
}

class FeedbackController extends UserScopedNotifier<List<FeedbackEntry>> {
  @override
  String get storageName => 'feedback';

  @override
  List<FeedbackEntry> get initial => const [];

  @override
  List<FeedbackEntry> fromJson(Map<String, dynamic> json) => [
    for (final item in (json['entries'] as List? ?? const []))
      if (item is Map)
        FeedbackEntry(
          rating: (item['rating'] as num?)?.toInt() ?? 0,
          message: item['message'] as String? ?? '',
          createdAt:
              DateTime.tryParse(item['created_at'] as String? ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
        ),
  ];

  @override
  Map<String, dynamic> toJson(List<FeedbackEntry> value) => {
    'entries': [
      for (final entry in value)
        {
          'rating': entry.rating,
          'message': entry.message,
          'created_at': entry.createdAt.toIso8601String(),
        },
    ],
  };

  void add({required int rating, required String message}) {
    commit([
      FeedbackEntry(rating: rating, message: message, createdAt: DateTime.now()),
      ...state,
    ]);
  }
}

final feedbackProvider =
    NotifierProvider<FeedbackController, List<FeedbackEntry>>(
      FeedbackController.new,
    );
