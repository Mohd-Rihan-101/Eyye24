import 'plan_checkout.dart';

/// One plan offered on Choose Plan, exactly as `GET /plans` returns it.
///
/// Nothing here is hardcoded: name, price, duration, member count,
/// description and features are the backend's text, shown as they are.
/// [id] is the backend's plan ID and is what `POST /create-order` sends.
class PlanOption {
  const PlanOption({
    required this.id,
    required this.name,
    required this.pricePaise,
    required this.durationDays,
    required this.totalUsers,
    required this.description,
    required this.features,
  });

  /// One element of `GET /plans` `data`. Throws [FormatException] when a
  /// required value is missing or unreadable — a plan is never guessed.
  ///
  /// `{id: 1, name: "Trial", price: "1.00", duration_days: 15,
  ///   total_users: 1, short_description: "...", status: "1",
  ///   items: [{description: "..."}]}`
  factory PlanOption.fromJson(Map<String, dynamic> json) {
    final id = _wholeNumber(json['id']);
    if (id == null || id <= 0) {
      throw const FormatException('Plan has no valid "id".');
    }
    final name = json['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('Plan has no "name".');
    }
    final pricePaise = parseRupeesToPaise(json['price']);
    if (pricePaise == null || pricePaise <= 0) {
      throw const FormatException('Plan has no valid "price".');
    }
    final durationDays = _wholeNumber(json['duration_days']);
    if (durationDays == null || durationDays <= 0) {
      throw const FormatException('Plan has no valid "duration_days".');
    }
    final totalUsers = _wholeNumber(json['total_users']);
    if (totalUsers == null || totalUsers <= 0) {
      throw const FormatException('Plan has no valid "total_users".');
    }
    final description = json['short_description'];
    final items = json['items'];
    return PlanOption(
      id: id,
      name: name.trim(),
      pricePaise: pricePaise,
      durationDays: durationDays,
      totalUsers: totalUsers,
      description: description is String ? description.trim() : '',
      features: [
        if (items is List)
          for (final item in items)
            if (item is Map && item['description'] is String)
              if ((item['description'] as String).trim().isNotEmpty)
                (item['description'] as String).trim(),
      ],
    );
  }

  /// The backend's plan ID — sent as `plan_id` to `POST /create-order`.
  final int id;
  final String name;

  /// Smallest currency unit (₹1 = 100). Never a double.
  final int pricePaise;
  final int durationDays;
  final int totalUsers;

  /// `short_description` (may be empty).
  final String description;

  /// `items[].description`, in the backend's order.
  final List<String> features;

  /// "₹1", "₹199" ("₹1.50" if the backend ever sends paise).
  String get priceLabel => formatPaise(pricePaise);

  /// "15 Days" ("1 Day").
  String get durationLabel =>
      durationDays == 1 ? '1 Day' : '$durationDays Days';

  /// "1 User" / "2 Users".
  String get usersLabel => totalUsers == 1 ? '1 User' : '$totalUsers Users';

  /// What the payment gateway and a demo subscription need.
  CheckoutPlan get checkoutPlan => CheckoutPlan(
    planId: id,
    name: name,
    amountPaise: pricePaise,
    durationDays: durationDays,
    totalUsers: totalUsers,
  );
}

/// `data` of `GET /plans`: only `status == "1"` (active) plans, in the
/// backend's order. One malformed plan is skipped rather than failing the
/// whole list; a `data` that is not a list is a [FormatException].
List<PlanOption> parsePlans(Object? data) {
  if (data is! List) throw const FormatException('Plans must be a list.');
  final plans = <PlanOption>[];
  for (final item in data) {
    if (item is! Map) continue;
    final json = item.cast<String, dynamic>();
    if (!_isActiveStatus(json['status'])) continue;
    try {
      plans.add(PlanOption.fromJson(json));
    } on FormatException {
      continue;
    }
  }
  return plans;
}

/// The backend sends `status` as the string "1"; an integer 1 is accepted
/// too. Anything else (including a missing status) is not offered.
bool _isActiveStatus(Object? status) =>
    status == '1' || (status is int && status == 1);

/// "1.00" / "199" / "199.5" / 199 -> paise, without ever using a double for
/// the arithmetic. Null for anything else (negative, more than two decimal
/// places, non-numeric).
int? parseRupeesToPaise(Object? value) {
  final String text;
  if (value is String) {
    text = value.trim();
  } else if (value is int) {
    text = '$value';
  } else if (value is double && value.isFinite) {
    // A JSON number such as 199.0; its shortest string form is exact enough
    // for two decimal places.
    text = value.toString();
  } else {
    return null;
  }
  final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(text);
  if (match == null) return null;
  final rupees = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  return rupees * 100 + int.parse(fraction);
}

/// "₹1", "₹199", or "₹1.50" when there are paise. Integer arithmetic only.
String formatPaise(int paise) {
  final rupees = paise ~/ 100;
  final rest = paise % 100;
  return rest == 0 ? '₹$rupees' : '₹$rupees.${rest.toString().padLeft(2, '0')}';
}

int? _wholeNumber(Object? value) => switch (value) {
  int i => i,
  double d when d.isFinite && d == d.roundToDouble() => d.toInt(),
  String s => int.tryParse(s.trim()),
  _ => null,
};
