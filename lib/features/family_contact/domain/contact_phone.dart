/// What a member's stored phone number can be used for.
enum ContactPhoneKind {
  /// `+` and country code: the dialer and WhatsApp both work.
  international,

  /// Digits without a country code. The dialer gets them exactly as stored;
  /// WhatsApp needs a country code, and one is never guessed.
  withoutCountryCode,

  /// The backend sent no number.
  missing,

  /// Something that is not a phone number (letters, `*`, `#`, bad length).
  invalid,
}

/// The only place a member's phone number is interpreted for calling,
/// WhatsApp and recognising the same person in two circles.
///
/// Deliberately not `toE164Mobile` (the invite form), which adds +91 to a
/// bare number: here that would be a guess.
class ContactPhone {
  const ContactPhone._(this.kind, this.display, this._number);

  factory ContactPhone.parse(String? stored) {
    final display = stored?.trim() ?? '';
    if (display.isEmpty) {
      return const ContactPhone._(ContactPhoneKind.missing, '', '');
    }
    final compact = display.replaceAll(RegExp(r'[\s\-().]'), '');
    if (RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(compact)) {
      return ContactPhone._(ContactPhoneKind.international, display, compact);
    }
    if (RegExp(r'^[0-9]{7,15}$').hasMatch(compact)) {
      return ContactPhone._(
        ContactPhoneKind.withoutCountryCode,
        display,
        compact,
      );
    }
    return const ContactPhone._(ContactPhoneKind.invalid, '', '');
  }

  final ContactPhoneKind kind;

  /// The number as the backend sent it; empty when missing or invalid.
  final String display;

  /// `+` (when stored) and digits only.
  final String _number;

  /// The complete number when it has a country code, else null. Two equal
  /// values are the same phone.
  String? get international =>
      kind == ContactPhoneKind.international ? _number : null;

  /// Opens the dialer with the number filled in. Null when there is nothing
  /// to dial.
  Uri? get dialUri => switch (kind) {
    ContactPhoneKind.international ||
    ContactPhoneKind.withoutCountryCode => Uri(scheme: 'tel', path: _number),
    _ => null,
  };

  /// Opens a WhatsApp chat: `https://wa.me/<country code and number>`,
  /// digits only. Null without a country code.
  Uri? get whatsAppUri => kind == ContactPhoneKind.international
      ? Uri.https('wa.me', '/${_number.substring(1)}')
      : null;
}
