import 'package:flutter/material.dart' hide Text;
import 'package:localization/localization.dart';

class OcrRegionEditor extends StatefulWidget {
  const OcrRegionEditor({
    super.key,
    required this.image,
    required this.aspectRatio,
    required this.angle,
    required this.original,
    required this.initial,
    this.selectForRecognition = false,
  });

  final Widget image;
  final double aspectRatio;
  final double angle;
  final Rect original;
  final Rect initial;
  final bool selectForRecognition;

  @override
  State<OcrRegionEditor> createState() => _OcrRegionEditorState();
}

class _OcrRegionEditorState extends State<OcrRegionEditor> {
  static const _minimum = 0.01;
  late Rect _region = _withinImage(widget.initial);

  Rect _withinImage(Rect rect) {
    final width = rect.width.clamp(_minimum, 1.0);
    final height = rect.height.clamp(_minimum, 1.0);
    return Rect.fromLTWH(
      rect.left.clamp(0.0, 1.0 - width),
      rect.top.clamp(0.0, 1.0 - height),
      width,
      height,
    );
  }

  void _setRegion(Rect region) =>
      setState(() => _region = _withinImage(region));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.selectForRecognition ? '选择识别区域' : '调整译文区域'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: widget.aspectRatio,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        widget.image,
                        Positioned(
                          left: _region.left * size.width,
                          top: _region.top * size.height,
                          width: _region.width * size.width,
                          height: _region.height * size.height,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (event) => _setRegion(
                              _region.shift(
                                Offset(
                                  event.delta.dx / size.width,
                                  event.delta.dy / size.height,
                                ),
                              ),
                            ),
                            child: Transform.rotate(
                              angle: widget.angle,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    width: 2,
                                    color: theme.colorScheme.primary,
                                  ),
                                  color: theme.colorScheme.primaryContainer
                                      .withValues(alpha: 0.38),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              _slider(
                '水平位置',
                _region.left,
                0,
                1 - _region.width,
                (value) => _region.shift(Offset(value - _region.left, 0)),
              ),
              _slider(
                '垂直位置',
                _region.top,
                0,
                1 - _region.height,
                (value) => _region.shift(Offset(0, value - _region.top)),
              ),
              _slider(
                '宽度',
                _region.width,
                _minimum,
                1 - _region.left,
                (value) => Rect.fromLTWH(
                  _region.left,
                  _region.top,
                  value,
                  _region.height,
                ),
              ),
              _slider(
                '高度',
                _region.height,
                _minimum,
                1 - _region.top,
                (value) => Rect.fromLTWH(
                  _region.left,
                  _region.top,
                  _region.width,
                  value,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _setRegion(widget.original),
          child: Text(widget.selectForRecognition ? '重置选区' : '恢复原位置'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _region),
          child: Text(widget.selectForRecognition ? '翻译选区' : '应用调整'),
        ),
      ],
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    Rect Function(double) region,
  ) {
    final percent = '${(value * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label $percent'),
        Slider(
          min: min,
          max: max,
          value: value,
          semanticFormatterCallback: (value) =>
              '$label ${(value * 100).round()}%',
          onChanged: (value) => _setRegion(region(value)),
        ),
      ],
    );
  }
}
