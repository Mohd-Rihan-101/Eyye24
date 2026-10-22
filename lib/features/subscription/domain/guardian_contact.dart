/// A guardian number for Uninstall Protection. Guardians — not the user —
/// receive the OTP when the app is uninstalled or critical settings change
/// (docs/UI_UX_PLAN.md, "Guardian Contacts Setup").
class GuardianContact {
  const GuardianContact({required this.countryCode, required this.number});

  /// "+91", "+1", ... (from the shared country-code list).
  final String countryCode;

  /// National number, digits only.
  final String number;

  /// E.164, e.g. `+919876543210` — the same format the auth API uses.
  String get e164 => '$countryCode$number';
}

/// Format check for a guardian mobile number — the same rule as the Login
/// screen's number check (exactly 10 digits for +91, 7–15 digits for other
/// country codes), worded for a guardian rather than the user.
String? validateGuardianNumber(String countryCode, String number) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return 'Enter a mobile number';
  if (countryCode == '+91') {
    if (digits.length != 10) return 'Enter a valid 10-digit mobile number';
  } else if (digits.length < 7 || digits.length > 15) {
    return 'Enter a valid mobile number';
  }
  return null;
}

/// Validates both guardians together: each must be a valid number, the two
/// must differ, and neither may be the user's own number — the whole point
/// is that the OTP goes to someone else's phone.
({String? first, String? second}) validateGuardianPair({
  required GuardianContact first,
  required GuardianContact second,
  String? ownMobileE164,
}) {
  String? check(GuardianContact contact) =>
      validateGuardianNumber(contact.countryCode, contact.number) ??
      (ownMobileE164 != null && contact.e164 == ownMobileE164
          ? 'Enter a guardian’s number, not your own'
          : null);

  final firstError = check(first);
  var secondError = check(second);
  if (firstError == null && secondError == null && first.e164 == second.e164) {
    secondError = 'Guardian numbers must be different';
  }
  return (first: firstError, second: secondError);
}
