/// Legal pages listed in docs/UI_UX_PLAN.md (Settings: Privacy Policy,
/// Terms & Conditions, Disclaimer).
///
/// The client has not supplied the final legal text. What is shown is a
/// clearly labelled outline of the topics each document will cover, written
/// from the product requirements — it is NOT the binding document and makes
/// no legal commitments on the client's behalf.
enum LegalDocument {
  terms(
    'Terms of Service',
    [
      (
        'Using EYYE24',
        'EYYE24 is a family safety app. An account is created with a '
            'verified mobile number and is meant for personal, family use.',
      ),
      (
        'Safe Circles',
        'A Safe Circle is created by one member, who invites others and '
            'sets what each member is allowed to see.',
      ),
      (
        'Emergency features',
        'SOS alerts, Special Ring and Lost Phone are aids for families. '
            'They do not replace emergency services and depend on network, '
            'battery and device permissions.',
      ),
      (
        'Subscriptions',
        'Paid plans, billing periods, renewal and cancellation terms will '
            'be set out here.',
      ),
      (
        'Ending your account',
        'How an account is deactivated, including the guardian '
            'verification step, will be described here.',
      ),
    ],
  ),
  privacy(
    'Privacy Policy',
    [
      (
        'What we collect',
        'Your mobile number, profile details (name, age group, gender, '
            'relationship, optional photo), your Safe Circle memberships '
            'and, once location sharing is on or while an SOS you raised is '
            'active, your device location.',
      ),
      (
        'Location data',
        'With normal location sharing, your location is shared only with '
            'members of your Safe Circle, according to the tracking mode '
            'you choose. The requirements specify that the location history '
            'of normal sharing is kept for 12 hours.',
      ),
      (
        'Location during an SOS',
        'While an SOS you raised is active, your phone shares its live '
            'location with the Safe Circle you alerted, even if normal '
            'location sharing is off, for up to 24 hours at a time. During '
            'the active SOS it is visible only to members of that Safe '
            'Circle. You can stop sharing in the alert at any time without '
            'ending the SOS.',
      ),
      (
        'Notifications',
        'A device token is used to deliver family invitations and '
            'emergency alerts to this device, and is removed when you log '
            'out.',
      ),
      (
        'Guardian contacts',
        'The two guardian numbers you provide are used only to verify '
            'uninstall or critical-setting requests.',
      ),
      (
        'Your choices',
        'How to change permissions, stop sharing, and request deletion of '
            'your data will be described here.',
      ),
    ],
  ),
  disclaimer(
    'Disclaimer',
    [
      (
        'Not an emergency service',
        'EYYE24 helps families stay connected. Always contact local '
            'emergency services directly in an emergency.',
      ),
      (
        'Accuracy',
        'Location and device status depend on GPS, network coverage and '
            'device settings, and may be delayed or unavailable.',
      ),
    ],
  );

  const LegalDocument(this.title, this.sections);

  final String title;
  final List<(String heading, String body)> sections;

  static LegalDocument? fromName(String? name) =>
      values.where((document) => document.name == name).firstOrNull;
}
