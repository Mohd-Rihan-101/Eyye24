import 'package:flutter/material.dart';

/// Shows [message] as the only snackbar — used for the result of a Family
/// action, which is only ever reported after the backend has answered.
void showFamilySnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
