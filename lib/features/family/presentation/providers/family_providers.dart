import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/error/exceptions.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../auth/presentation/providers/auth_session_controller.dart';
import '../../data/family_remote_data_source.dart';
import '../../data/family_repository.dart';
import '../../domain/family_group.dart';
import '../../domain/family_member.dart';

/// Dependency wiring for the family feature. Reuses the authenticated
/// [authApiClientProvider] — no second Dio client, no token handling here.
final familyRemoteDataSourceProvider = Provider<FamilyRemoteDataSource>((ref) {
  return FamilyRemoteDataSourceImpl(ref.watch(authApiClientProvider));
});

final familyRepositoryProvider = Provider<FamilyRepository>((ref) {
  return FamilyRepository(ref.watch(familyRemoteDataSourceProvider));
});

/// One family from `GET /families/{id}` — for a family that is not (yet) in
/// the loaded `GET /families` list, e.g. one just joined. Keyed by family ID
/// and auto-disposed; never retried automatically. A 401 clears the session.
final familyDetailProvider = FutureProvider.autoDispose
    .family<FamilyGroup, String>((ref, familyId) async {
      try {
        return await ref.watch(familyRepositoryProvider).fetchFamily(familyId);
      } on UnauthorizedException catch (e) {
        if (e.statusCode == 401) {
          await ref.read(authSessionProvider.notifier).expireSession();
        }
        rethrow;
      }
    }, retry: (_, _) => null);

/// The members of one family, from `GET /families/{id}/members`.
///
/// Keyed by family ID and auto-disposed, so one family's members are never
/// shown for another and each visit fetches fresh data. A failure stays an
/// error until the screen retries (`ref.invalidate`) — there is no automatic
/// retry. A 401 clears the session exactly as the family list does.
final familyMembersProvider = FutureProvider.autoDispose
    .family<List<FamilyMember>, String>((ref, familyId) async {
      final currentUserId = ref.read(authSessionProvider).user?.id.toString();
      try {
        final members = await ref
            .watch(familyRepositoryProvider)
            .fetchMembers(familyId);
        return [
          for (final member in members)
            member.userId != null && member.userId == currentUserId
                ? member.copyWith(isCurrentUser: true)
                : member,
        ];
      } on UnauthorizedException catch (e) {
        if (e.statusCode == 401) {
          await ref.read(authSessionProvider.notifier).expireSession();
        }
        rethrow;
      }
    }, retry: (_, _) => null);
