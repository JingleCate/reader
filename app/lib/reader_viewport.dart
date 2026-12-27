import 'package:flutter/material.dart';

class ReaderViewport extends StatelessWidget {
  final bool controls;
  final Widget menu, body;
  final VoidCallback? onDismiss;
  const ReaderViewport(
    this.controls,
    this.menu,
    this.body, {
    this.onDismiss,
    super.key,
  });
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      body,
      if (controls)
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
          ),
        ),
      Positioned.fill(
        child: IgnorePointer(
          ignoring: !controls,
          child: AnimatedOpacity(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 170),
            opacity: controls ? 1 : 0,
            child: menu,
          ),
        ),
      ),
    ],
  );
}
