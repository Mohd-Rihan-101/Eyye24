import 'package:flutter_test/flutter_test.dart';

import 'package:eyye24_app/features/profile/domain/profile_update.dart';

ProfilePhotoFile _photo(String name, {int size = 1024}) =>
    ProfilePhotoFile(path: '/tmp/$name', fileName: name, sizeBytes: size);

void main() {
  group('enum mapping: UI label -> exact backend value', () {
    test('age_group', () {
      expect({
        for (final v in ProfileAgeGroup.values) v.label: v.apiValue,
      }, {
        'Child': 'child',
        'Teen': 'teen',
        'Adult': 'adult',
        'Senior': 'senior',
      });
    });

    test('gender', () {
      expect({for (final v in ProfileGender.values) v.label: v.apiValue}, {
        'Male': 'male',
        'Female': 'female',
        'Other': 'other',
      });
    });

    test('relationship: all 12 documented values', () {
      expect({
        for (final v in ProfileRelationship.values) v.label: v.apiValue,
      }, {
        'Father': 'father',
        'Mother': 'mother',
        'Son': 'son',
        'Daughter': 'daughter',
        'Husband': 'husband',
        'Wife': 'wife',
        'Brother': 'brother',
        'Sister': 'sister',
        'Grandfather': 'grandfather',
        'Grandmother': 'grandmother',
        'Guardian': 'guardian',
        'Other': 'other',
      });
    });

    test('labels and API values round-trip; unknown values map to null', () {
      for (final v in ProfileRelationship.values) {
        expect(ProfileRelationship.fromLabel(v.label), v);
        expect(ProfileRelationship.fromApiValue(v.apiValue), v);
      }
      expect(ProfileAgeGroup.fromApiValue('Adult'), isNull);
      expect(ProfileAgeGroup.fromApiValue(null), isNull);
      expect(ProfileGender.fromLabel('male'), isNull);
    });
  });

  group('validateProfileName (expects trimmed input)', () {
    test('empty -> required error', () {
      expect(validateProfileName(''), 'Enter your full name');
    });
    test('1 character -> too short', () {
      expect(validateProfileName('A'), contains('at least 2'));
    });
    test('2 and 100 characters -> valid', () {
      expect(validateProfileName('Al'), isNull);
      expect(validateProfileName('a' * 100), isNull);
    });
    test('101 characters -> too long (never truncated)', () {
      expect(validateProfileName('a' * 101), contains('100 characters'));
    });
    test('counts code points, not UTF-16 units', () {
      // 50 emoji = 100 UTF-16 units but only 50 characters.
      expect(validateProfileName('😀' * 50), isNull);
      expect(validateProfileName('😀'), contains('at least 2'));
    });
  });

  group('validateProfilePhoto', () {
    for (final name in ['a.jpg', 'a.jpeg', 'a.png', 'a.webp', 'A.JPG']) {
      test('$name accepted', () {
        expect(validateProfilePhoto(_photo(name)), isNull);
      });
    }
    for (final name in ['a.gif', 'a.heic', 'a.pdf', 'noextension']) {
      test('$name rejected', () {
        expect(validateProfilePhoto(_photo(name)), contains('JPG, PNG or WEBP'));
      });
    }
    test('exactly 5 MB accepted, 1 byte over rejected', () {
      expect(validateProfilePhoto(_photo('a.png', size: 5 * 1024 * 1024)), isNull);
      expect(
        validateProfilePhoto(_photo('a.png', size: 5 * 1024 * 1024 + 1)),
        contains('5 MB'),
      );
    });
    test('MIME type follows the extension', () {
      expect(_photo('a.jpg').mimeType, 'image/jpeg');
      expect(_photo('a.jpeg').mimeType, 'image/jpeg');
      expect(_photo('a.png').mimeType, 'image/png');
      expect(_photo('a.webp').mimeType, 'image/webp');
    });
  });

  group('ProfileUpdateRequest.toFields', () {
    test('sends exact API field names and enum values', () {
      const request = ProfileUpdateRequest(
        name: 'Asha Verma',
        ageGroup: ProfileAgeGroup.senior,
        gender: ProfileGender.female,
        relationship: ProfileRelationship.grandmother,
      );
      expect(request.toFields(), {
        'name': 'Asha Verma',
        'age_group': 'senior',
        'gender': 'female',
        'relationship': 'grandmother',
      });
    });

    test('omits gender entirely when not chosen', () {
      const request = ProfileUpdateRequest(
        name: 'Asha',
        ageGroup: ProfileAgeGroup.adult,
        relationship: ProfileRelationship.guardian,
      );
      expect(request.toFields().containsKey('gender'), isFalse);
    });
  });
}
