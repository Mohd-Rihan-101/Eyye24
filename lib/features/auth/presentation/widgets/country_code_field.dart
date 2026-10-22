/// Existing supported country codes, shared by the mobile selector.
class CountryCodes {
  const CountryCodes._();
  static const List<({String code, String name})> options = [
    (code: '+91', name: 'India'),
    (code: '+1', name: 'USA/Canada'),
    (code: '+44', name: 'United Kingdom'),
    (code: '+971', name: 'UAE'),
    (code: '+61', name: 'Australia'),
  ];
}
