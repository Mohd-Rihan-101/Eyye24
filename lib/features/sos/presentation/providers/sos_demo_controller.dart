import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/storage/user_scoped_notifier.dart';

/// What kind of emergency the alert is about.
///
/// PROPOSAL — the requirements describe a single SOS button; the categories
/// are a demo-flow addition and need client confirmation before the real
/// SOS API is designed around them.
enum SosCategory {
  medical('Medical', Icons.medical_services_rounded),
  accident('Accident', Icons.car_crash_rounded),
  personalSafety('Personal safety', Icons.shield_rounded),
  fire('Fire', Icons.local_fire_department_rounded),
  other('Other', Icons.more_horiz_rounded);

  const SosCategory(this.label, this.icon);
  final String label;
  final IconData icon;

  static SosCategory fromName(String? name) =>
      values.where((category) => category.name == name).firstOrNull ?? other;
}

/// One completed run of the SOS demo flow.
///
/// A record of a rehearsal, NOT of an alert: no SOS API exists, so nothing
/// was sent to any family member, emergency contact or emergency service.
class SosDemoRecord {
  const SosDemoRecord({
    required this.id,
    required this.category,
    required this.audience,
    required this.createdAt,
    this.message = '',
  });

  final String id;
  final SosCategory category;

  /// Label of the audience chosen in the form (e.g. a Safe Circle's name).
  final String audience;
  final String message;
  final DateTime createdAt;
}

class SosDemoController extends UserScopedNotifier<List<SosDemoRecord>> {
  static const int _maxRecords = 20;

  @override
  String get storageName => 'sos_demo';

  @override
  List<SosDemoRecord> get initial => const [];

  @override
  List<SosDemoRecord> fromJson(Map<String, dynamic> json) => [
    for (final item in (json['records'] as List? ?? const []))
      if (item is Map && item['id'] is String)
        SosDemoRecord(
          id: item['id'] as String,
          category: SosCategory.fromName(item['category'] as String?),
          audience: item['audience'] as String? ?? '',
          message: item['message'] as String? ?? '',
          createdAt:
              DateTime.tryParse(item['created_at'] as String? ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0),
        ),
  ];

  @override
  Map<String, dynamic> toJson(List<SosDemoRecord> value) => {
    'records': [
      for (final record in value)
        {
          'id': record.id,
          'category': record.category.name,
          'audience': record.audience,
          'message': record.message,
          'created_at': record.createdAt.toIso8601String(),
        },
    ],
  };

  /// Records a finished demo run. Local only — this is the whole effect of
  /// "sending" in demo mode.
  SosDemoRecord record({
    required SosCategory category,
    required String audience,
    String message = '',
  }) {
    final now = DateTime.now();
    final record = SosDemoRecord(
      id: now.microsecondsSinceEpoch.toString(),
      category: category,
      audience: audience,
      message: message.trim(),
      createdAt: now,
    );
    commit([record, ...state].take(_maxRecords).toList());
    return record;
  }
}

final sosDemoProvider =
    NotifierProvider<SosDemoController, List<SosDemoRecord>>(
      SosDemoController.new,
    );
