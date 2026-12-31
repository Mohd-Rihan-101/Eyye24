import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shows [child] with a [container] the test created, and disposes it with
/// the widget tree, as `ProviderScope` does in the app. Without this, the
/// timer of a provider still in use when the test ends (e.g. the refresh of an
/// open SOS alert) is reported as pending.
class ContainerOwner extends StatefulWidget {
  const ContainerOwner({
    super.key,
    required this.container,
    required this.child,
  });

  final ProviderContainer container;
  final Widget child;

  @override
  State<ContainerOwner> createState() => _ContainerOwnerState();
}

class _ContainerOwnerState extends State<ContainerOwner> {
  @override
  void dispose() {
    widget.container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: widget.container,
    child: widget.child,
  );
}
