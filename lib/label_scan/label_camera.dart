import 'dart:math' as math;
import 'package:flutter/material.dart';

/// The preview and the detector use this same rectangle in viewport coordinates.
Rect labelGuide(Size size) {
  final width = math.min(size.width * .82, size.height * .53);
  return Rect.fromCenter(
      center: Offset(size.width / 2, size.height * .46),
      width: width,
      height: width * .90);
}

class LabelCamera extends StatelessWidget {
  const LabelCamera({
    super.key,
    required this.preview,
    required this.remaining,
    required this.onClose,
    required this.onAlbum,
    required this.onCapture,
    required this.onToggleTorch,
    this.torchOn = false,
    this.automatic = true,
    this.captured = false,
  });

  final Widget preview;
  final int remaining;
  final VoidCallback onClose, onAlbum, onCapture;
  final VoidCallback? onToggleTorch;
  final bool torchOn, automatic, captured;

  @override
  Widget build(BuildContext context) {
    final canCapture = !captured && remaining > 0;
    final hint = captured
        ? (automatic ? '라벨을 찾았어요' : '사진을 준비하고 있어요')
        : remaining <= 0
            ? '오늘 남은 횟수가 없어요'
            : automatic
                ? '앞면 라벨을 맞추면 자동으로 찍혀요'
                : '앞면 라벨을 맞춰 주세요';
    return Material(
        color: const Color(0xff100e0c),
        child: LayoutBuilder(builder: (context, constraints) {
          final guide = labelGuide(constraints.biggest);
          return Stack(fit: StackFit.expand, children: [
            preview,
            IgnorePointer(child: CustomPaint(painter: _Guide(captured))),
            SafeArea(
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Align(
                        alignment: Alignment.topCenter,
                        child: Row(children: [
                          IconButton(
                              tooltip: '닫기',
                              onPressed: onClose,
                              color: Colors.white,
                              icon: const Icon(Icons.close)),
                          Expanded(
                              child: Text('라벨 스캔  ·  $remaining장 남음',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 16))),
                          if (onToggleTorch != null)
                            IconButton(
                                tooltip: '조명',
                                onPressed: canCapture ? onToggleTorch : null,
                                color: Colors.white,
                                icon: Icon(
                                    torchOn ? Icons.flash_on : Icons.flash_off))
                          else
                            const SizedBox(width: 48),
                        ])))),
            Positioned(
                left: 12,
                right: 12,
                top: guide.bottom + 16,
                child: Column(children: [
                  Text(hint,
                      textAlign: TextAlign.center,
                      semanticsLabel: hint,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600)),
                  if (canCapture)
                    const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('촬영한 사진 한 장만 검색에 사용해요',
                            style:
                                TextStyle(fontSize: 13, color: Colors.white70)))
                ])),
            if (canCapture)
              Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                      top: false,
                      minimum: const EdgeInsets.only(bottom: 22),
                      child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                SizedBox(
                                    width: 72,
                                    child: TextButton(
                                        onPressed: onAlbum,
                                        child: const Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.photo_library_outlined,
                                                  color: Colors.white,
                                                  size: 26),
                                              SizedBox(height: 5),
                                              Text('앨범',
                                                  style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 13))
                                            ]))),
                                Semantics(
                                    button: true,
                                    label: '직접 촬영',
                                    child: InkResponse(
                                        onTap: onCapture,
                                        radius: 40,
                                        child: Container(
                                            width: 72,
                                            height: 72,
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                    color: Colors.white,
                                                    width: 3)),
                                            child: const DecoratedBox(
                                                decoration: BoxDecoration(
                                                    color: Colors.white,
                                                    shape: BoxShape.circle))))),
                                const SizedBox(width: 72),
                              ])))),
          ]);
        }));
  }
}

class _Guide extends CustomPainter {
  const _Guide(this.captured);
  final bool captured;

  @override
  void paint(Canvas canvas, Size size) {
    final box = labelGuide(size);
    final window = RRect.fromRectAndRadius(box, const Radius.circular(20));
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(window);
    canvas.drawPath(path, Paint()..color = const Color(0x8a100e0c));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3
      ..color = captured ? const Color(0xff8df0bd) : Colors.white;
    if (captured) {
      canvas.drawRRect(window, paint);
      return;
    }
    for (final x in [-1, 1]) {
      for (final y in [-1, 1]) {
        canvas.save();
        canvas.translate(box.center.dx, box.center.dy);
        canvas.scale(x.toDouble(), y.toDouble());
        final left = -box.width / 2, top = -box.height / 2;
        canvas.drawPath(
            Path()
              ..moveTo(left, top + 37)
              ..lineTo(left, top + 20)
              ..quadraticBezierTo(left, top, left + 20, top)
              ..lineTo(left + 37, top),
            paint);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_Guide oldDelegate) => captured != oldDelegate.captured;
}
