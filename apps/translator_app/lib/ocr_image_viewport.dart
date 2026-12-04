import 'package:flutter/widgets.dart';

class OcrImageViewport extends StatelessWidget {
  const OcrImageViewport({
    super.key,
    required this.controller,
    required this.captureKey,
    required this.child,
    this.original,
    this.originalFraction = 0,
  });

  final TransformationController controller;
  final GlobalKey captureKey;
  final Widget child;
  final Widget? original;
  final double originalFraction;

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: controller,
    maxScale: 5,
    child: Stack(
      alignment: Alignment.topLeft,
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: captureKey, child: child),
        if (original != null && originalFraction > 0)
          ClipRect(
            clipper: _OriginalClip(originalFraction),
            child: AbsorbPointer(child: original),
          ),
      ],
    ),
  );
}

class _OriginalClip extends CustomClipper<Rect> {
  const _OriginalClip(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_OriginalClip oldClipper) =>
      oldClipper.fraction != fraction;
}
