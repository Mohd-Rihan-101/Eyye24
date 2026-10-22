/// Subscription plans offered on the Choose Plan screen.
///
/// Prices are static client-side values for this UI phase. Only the
/// Individual prices are confirmed (reference design: ₹49 / Month,
/// ₹499 / Year). Family pricing has NOT been provided, so it is left null
/// and the Family plan cannot proceed to payment until it is configured —
/// never fill it with a guessed figure.
library;

enum BillingCycle {
  monthly('Monthly', 'Month'),
  yearly('Yearly', 'Year');

  const BillingCycle(this.label, this.periodLabel);

  /// "Monthly" / "Yearly" — the billing-cycle name.
  final String label;

  /// "Month" / "Year" — used in "₹49 / Month".
  final String periodLabel;
}

enum PlanType {
  individual(
    label: 'Individual',
    planName: 'Individual Plan',
    prices: {BillingCycle.monthly: 49, BillingCycle.yearly: 499},
    features: [
      'Real-time location tracking',
      'Emergency alerts',
      'Family management',
      'Priority support',
    ],
  ),

  /// Pricing and plan details not provided yet — see the library comment.
  family(
    label: 'Family',
    planName: 'Family Plan',
    prices: {BillingCycle.monthly: null, BillingCycle.yearly: null},
    features: [],
  );

  const PlanType({
    required this.label,
    required this.planName,
    required this.prices,
    required this.features,
  });

  /// Short selector label ("Individual" / "Family").
  final String label;

  /// Full name shown in summaries ("Individual Plan").
  final String planName;

  /// Whole-rupee price per [BillingCycle]; null = not configured yet.
  final Map<BillingCycle, int?> prices;

  final List<String> features;

  int? priceFor(BillingCycle cycle) => prices[cycle];

  bool get isPurchasable => prices.values.every((price) => price != null);

  /// Whole-percent saving of the yearly price versus 12 monthly payments
  /// (e.g. ₹499 vs 12 × ₹49 = ₹588 → 15%). Null if either price is unset.
  int? get yearlySavingsPercent {
    final monthly = priceFor(BillingCycle.monthly);
    final yearly = priceFor(BillingCycle.yearly);
    if (monthly == null || yearly == null || monthly <= 0) return null;
    final fullYear = monthly * 12;
    if (yearly >= fullYear) return null;
    return ((fullYear - yearly) * 100 / fullYear).round();
  }
}

/// "₹49" — whole rupees, no decimals (all configured prices are whole).
String formatRupees(int rupees) => '₹$rupees';
