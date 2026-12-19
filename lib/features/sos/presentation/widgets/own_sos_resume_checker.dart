import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/own_active_sos_controller.dart';

/// Keeps the sender's own active SOS ([ownActiveSosProvider]) alive and
/// checks it again with the server when the app returns to the foreground
/// (at most once per [OwnActiveSosController.recheckInterval]). The first
/// check, at app start, runs when it is restored.
///
/// Mounted on Home, which stays in the tree for the whole signed-in
/// session (the shell keeps its tabs alive).
class OwnSosResumeChecker extends ConsumerStatefulWidget {
  const OwnSosResumeChecker({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OwnSosResumeChecker> createState() =>
      _OwnSosResumeCheckerState();
}

class _OwnSosResumeCheckerState extends ConsumerState<OwnSosResumeChecker> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(ownActiveSosProvider.notifier).recheck(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(ownActiveSosProvider);
    return widget.child;
  }
}
