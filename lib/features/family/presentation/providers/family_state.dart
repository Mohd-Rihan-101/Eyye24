import '../../domain/family_group.dart';

/// Where the `GET /families` list currently stands.
enum FamilyListStatus {
  /// Nothing requested (no signed-in user yet).
  initial,

  /// Fetching with nothing to show yet.
  loading,

  /// [FamilyState.groups] is what the backend returned (possibly empty).
  loaded,

  /// The fetch failed and there is no list to show —
  /// [FamilyState.listError] explains why. Never rendered as "empty".
  error,
}

/// State for Family/Safe Circle. [groups] only ever holds families returned
/// by the backend — nothing is created or persisted locally.
class FamilyState {
  const FamilyState({
    this.groups = const [],
    this.listStatus = FamilyListStatus.initial,
    this.listError,
    this.isRefreshing = false,
    this.refreshWarning,
    this.isCreatingGroup = false,
    this.createGroupError,
    this.createFieldErrors = const {},
  });

  final List<FamilyGroup> groups;
  final FamilyListStatus listStatus;
  final String? listError;

  /// Re-fetching while [groups] stays on screen.
  final bool isRefreshing;

  /// A refresh failed but [groups] is still shown (it may be out of date).
  final String? refreshWarning;

  final bool isCreatingGroup;

  /// Form-level create error (network, server, rate limit, ...).
  final String? createGroupError;

  /// Per-field create errors keyed by backend field name (`name`, `type`).
  final Map<String, String> createFieldErrors;

  /// True until the first list result (or error) arrives.
  bool get isListLoading =>
      listStatus == FamilyListStatus.initial ||
      listStatus == FamilyListStatus.loading;

  bool get hasGroup => groups.isNotEmpty;

  /// Whether the user already OWNS a Safe Circle — the one-circle rule
  /// (docs/ONE_TAP_SOS_AND_SINGLE_CIRCLE.md). From the backend's
  /// `is_owner` only. Null while it is unknown: the list is not loaded yet
  /// (or failed), or a circle came without `is_owner`. Never guessed.
  bool? get ownsCircle {
    if (groups.any((group) => group.isOwner == true)) return true;
    if (listStatus != FamilyListStatus.loaded) return null;
    if (groups.any((group) => group.isOwner == null)) return null;
    return false;
  }

  /// The first circle the user owns, if any.
  FamilyGroup? get ownedGroup {
    for (final group in groups) {
      if (group.isOwner == true) return group;
    }
    return null;
  }

  /// The first family the backend returned. Screens that show a single
  /// Safe Circle (Home's summary) use this.
  FamilyGroup? get primaryGroup => groups.isEmpty ? null : groups.first;

  FamilyGroup? groupById(String id) {
    for (final group in groups) {
      if (group.id == id) return group;
    }
    return null;
  }

  FamilyState copyWith({
    List<FamilyGroup>? groups,
    FamilyListStatus? listStatus,
    String? listError,
    bool clearListError = false,
    bool? isRefreshing,
    String? refreshWarning,
    bool clearRefreshWarning = false,
    bool? isCreatingGroup,
    String? createGroupError,
    bool clearCreateError = false,
    Map<String, String>? createFieldErrors,
  }) {
    return FamilyState(
      groups: groups ?? this.groups,
      listStatus: listStatus ?? this.listStatus,
      listError: clearListError ? null : (listError ?? this.listError),
      isRefreshing: isRefreshing ?? this.isRefreshing,
      refreshWarning: clearRefreshWarning
          ? null
          : (refreshWarning ?? this.refreshWarning),
      isCreatingGroup: isCreatingGroup ?? this.isCreatingGroup,
      createGroupError: clearCreateError
          ? null
          : (createGroupError ?? this.createGroupError),
      createFieldErrors: createFieldErrors ?? this.createFieldErrors,
    );
  }
}
