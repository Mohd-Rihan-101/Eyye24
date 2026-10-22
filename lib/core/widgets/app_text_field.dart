import 'package:flutter/material.dart';

/// Themed text input field.
///
/// Appearance (white fill, hairline outline, red/coral focus ring) comes
/// entirely from the global `InputDecorationTheme`, so every field in the
/// app looks the same without per-screen styling.
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.label,
    this.hintText,
    this.obscureText = false,
    this.keyboardType,
    this.validator,
    this.enabled = true,
    this.errorText,
    this.onChanged,
    this.prefixIcon,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hintText;
  final bool obscureText;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final bool enabled;

  /// Server/async-driven error message, shown alongside any [validator]
  /// error (e.g. "This number is already registered").
  final String? errorText;

  final ValueChanged<String>? onChanged;

  /// Optional leading icon.
  final IconData? prefixIcon;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      validator: validator,
      enabled: enabled,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        errorText: errorText,
        prefixIcon: prefixIcon != null ? Icon(prefixIcon) : null,
      ),
    );
  }
}
