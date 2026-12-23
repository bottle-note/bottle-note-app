import 'dart:ui' show Rect, Offset;

/// One OCR line, normalized to the guide rectangle after rotation.
typedef ScanLine = ({String text, Rect bounds});

/// elapsed is when the frame arrived, not when recognition finished.
typedef ScanLinesCallback = void Function(
    List<ScanLine> lines, Duration elapsed);

/// The camera controller supplies frames at this interval. No ML SDK types cross
/// this boundary. Manual capture is independent of the detector.
class AutoCapture {
  static const interval = Duration(milliseconds: 300);
  static const _maxGap = Duration(milliseconds: 900);
  static const _minHeight = .04;
  static const _minWidth = .12;
  static final _letterOrDigit = RegExp(r'[\p{L}\p{Nd}]', unicode: true);

  bool _inCenter(Offset point) =>
      point.dx >= .2 && point.dx <= .8 && point.dy >= .2 && point.dy <= .8;

  Duration? _previous;
  Rect? _anchor;
  int _count = 0;

  bool _eligible(ScanLine line) =>
      line.bounds.height >= _minHeight - 1e-9 &&
      line.bounds.width >= _minWidth - 1e-9 &&
      _inCenter(line.bounds.center) &&
      _letterOrDigit.allMatches(line.text).take(2).length >= 2;

  bool _stable(Rect old, Rect next) {
    final shift = next.center - old.center;
    final ratio = next.height / old.height;
    return shift.dx.abs() < .08 &&
        shift.dy.abs() < .08 &&
        ratio >= .60 &&
        ratio <= 1.65;
  }

  /// Create a new instance for each scan. elapsed uses a monotonic clock.
  bool observe(List<ScanLine> lines, Duration elapsed) {
    final gap = _previous == null ? null : elapsed - _previous!;
    if (_count == 3 || (gap != null && gap < interval)) return false;
    _previous = elapsed;
    final candidates =
        lines.where(_eligible).map((line) => line.bounds).toList();
    final anchor = _anchor;
    if (anchor != null &&
        gap != null &&
        gap <= _maxGap &&
        candidates.any((box) => _stable(anchor, box))) {
      _count++;
    } else {
      _anchor = candidates.isEmpty
          ? null
          : candidates.reduce((a, b) => a.height >= b.height ? a : b);
      _count = _anchor == null ? 0 : 1;
    }
    return _count == 3;
  }
}
