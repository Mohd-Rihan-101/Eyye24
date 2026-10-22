import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/auth/domain/auth_user.dart';

void main() {
  test('/me user parses the documented profile fields as returned', () {
    final me = MeResult.fromJson({
      'is_profile_complete': true,
      'user': {
        'id': 7,
        'name': 'Asha Verma',
        'email': null,
        'mobile': '+919876543210',
        'gender': 'female',
        'age_group': 'adult',
        'relationship': 'mother',
        'profile_photo': 'https://eyye24.com/storage/profile/7.png',
      },
    });
    expect(me.isProfileComplete, isTrue);
    expect(me.user.ageGroup, 'adult');
    expect(me.user.relationship, 'mother');
    expect(me.user.gender, 'female');
    // Kept verbatim - no URL rewriting.
    expect(me.user.profilePhoto, 'https://eyye24.com/storage/profile/7.png');
  });

  test('a brand-new user without profile fields still parses', () {
    final user = AuthUser.fromJson({'id': 1, 'mobile': '+919876543210'});
    expect(user.ageGroup, isNull);
    expect(user.relationship, isNull);
    expect(user.profilePhoto, isNull);
  });
}
