import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

/// Network-change hints for the offline queue.
///
/// Only a TRIGGER to try syncing sooner: "connected to Wi-Fi / mobile" does
/// not mean the backend is reachable (captive portals, DNS failures, a
/// down server). Whether events were delivered is decided only by the
/// server's answer.
abstract class ConnectivitySignal {
  /// Emits true when the phone gains a network connection, false when it
  /// loses every connection.
  Stream<bool> get onChanged;
}

class PlusConnectivitySignal implements ConnectivitySignal {
  PlusConnectivitySignal([Connectivity? connectivity])
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Stream<bool> get onChanged => _connectivity.onConnectivityChanged
      .map((results) => results.any((r) => r != ConnectivityResult.none))
      .distinct()
      // A platform without the plugin (tests, desktop) just never signals.
      .handleError((Object _) {});
}
