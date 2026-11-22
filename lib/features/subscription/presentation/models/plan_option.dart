import 'package:flutter/material.dart';

import '../../domain/plan_checkout.dart';

/// TEMPORARY, client-side plan data for the Choose Plan screen.
///
/// Mirrors the two plans on https://eyye24.com/pricing exactly (name,
/// price, duration, users, description, features). [checkoutPlan] is what
/// the (local demo) payment and the saved subscription use. Replace this
/// list with the backend-driven plans once a plans API exists — never add
/// plans, prices, discounts, GST or renewal terms here that the website
/// doesn't show.
class PlanOption {
  const PlanOption({
    required this.id,
    required this.name,
    required this.priceRupees,
    required this.durationDays,
    required this.totalUsers,
    required this.description,
    required this.features,
    required this.icon,
  });

  /// Stable key for selection and widget keys ("trial", "family_2").
  final String id;
  final String name;
  final int priceRupees;
  final int durationDays;
  final int totalUsers;
  final String description;
  final List<String> features;
  final IconData icon;

  /// "15 Days".
  String get durationLabel => '$durationDays Days';

  /// "1 User" / "2 Users".
  String get usersLabel => totalUsers == 1 ? '1 User' : '$totalUsers Users';

  /// What the payment gateway and the saved subscription need.
  CheckoutPlan get checkoutPlan => CheckoutPlan(
    id: id,
    name: name,
    amountPaise: priceRupees * 100,
    durationDays: durationDays,
    totalUsers: totalUsers,
  );
}

const trialPlanOption = PlanOption(
  id: 'trial',
  name: 'Trial',
  priceRupees: 1,
  durationDays: 15,
  totalUsers: 1,
  description:
      'Single users and small families looking for essential family safety '
      'features.',
  features: [
    'Real-Time Location Tracking',
    'SOS Emergency Alerts',
    'Lost Phone Tracking',
    'Safety Reminders',
    'WhatsApp & Calling Access',
    'Secure Account Protection',
  ],
  icon: Icons.verified_user_rounded,
);

const familyTwoMemberPlanOption = PlanOption(
  id: 'family_2',
  name: 'Family Plan – 2 Member',
  priceRupees: 199,
  durationDays: 30,
  totalUsers: 2,
  description:
      'Families who want centralized safety monitoring and emergency '
      'communication for multiple members.',
  features: [
    '2 Members',
    'Family Group Management',
    'Live Tracking Access',
    'Emergency SOS Alerts',
    'Special Emergency Ring',
    'Device Protection Features',
    'Priority Family Notifications',
  ],
  icon: Icons.groups_rounded,
);

/// The plans shown on Choose Plan, in website order.
const planOptions = [trialPlanOption, familyTwoMemberPlanOption];
