/// How the user wants to reach a family member.
enum ContactAction { call, whatsapp }

/// A family member as shown on the Call Family / Message Family screens.
class FamilyContact {
  const FamilyContact({
    required this.id,
    required this.name,
    required this.relationship,
    required this.mobileNumber,
  });

  final String id;
  final String name;
  final String relationship;

  /// Display-formatted number including country code.
  final String mobileNumber;

  String get initial => name.isEmpty ? '?' : name[0].toUpperCase();
}

/// The contacts to show, and whether they are sample data.
class FamilyContacts {
  const FamilyContacts({required this.contacts, this.isSample = false});

  final List<FamilyContact> contacts;
  final bool isSample;
}
