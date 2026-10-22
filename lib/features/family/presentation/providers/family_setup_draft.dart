import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/family_group.dart';

/// Local, in-memory draft for the onboarding Create Family form.
///
/// Holds only what the user has typed. Submitting it goes through
/// [FamilyController.createGroup]; no group or ID is produced here.
class FamilySetupDraft {
  const FamilySetupDraft({this.name = '', this.type});

  final String name;
  final GroupType? type;

  String get trimmedName => name.trim();
  bool get isValid => trimmedName.isNotEmpty && type != null;
}

class FamilySetupDraftController extends Notifier<FamilySetupDraft> {
  @override
  FamilySetupDraft build() => const FamilySetupDraft();

  void updateName(String value) =>
      state = FamilySetupDraft(name: value, type: state.type);

  void selectType(GroupType? value) =>
      state = FamilySetupDraft(name: state.name, type: value);
}

final familySetupDraftProvider =
    NotifierProvider.autoDispose<FamilySetupDraftController, FamilySetupDraft>(
      FamilySetupDraftController.new,
    );
