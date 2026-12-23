import 'dart:async';
import 'dart:math' as math;

import 'package:app/label_scan/auto_capture.dart';
import 'package:app/label_scan/label_camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter/widgets.dart' show Rect, Size;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Android는 YUV420의 밝기 평면, iOS는 BGRA8888 평면.
typedef LabelFrame = ({
  Uint8List bytes,
  int width,
  int height,
  int bytesPerRow
});

/// 문자 인식용 프레임만 흑백 NV21로 만든다. 촬영한 사진에는 적용하지 않는다.
Uint8List grayscaleNv21(LabelFrame frame) {
  final (:bytes, :width, :height, :bytesPerRow) = frame;
  if (width <= 0 ||
      height <= 0 ||
      width.isOdd ||
      height.isOdd ||
      bytesPerRow < width ||
      bytes.length < bytesPerRow * (height - 1) + width) {
    throw const FormatException('Invalid Y plane');
  }
  final pixels = width * height;
  final output = Uint8List(pixels + pixels ~/ 2);
  if (bytesPerRow == width) {
    output.setRange(0, pixels, bytes);
  } else {
    for (var row = 0; row < height; row++) {
      output.setRange(row * width, (row + 1) * width, bytes, row * bytesPerRow);
    }
  }
  // U와 V의 중간값은 무채색이다.
  output.fillRange(pixels, output.length, 128);
  return output;
}

const _deviceRotationDegrees = {
  DeviceOrientation.portraitUp: 0,
  DeviceOrientation.landscapeLeft: 90,
  DeviceOrientation.portraitDown: 180,
  DeviceOrientation.landscapeRight: 270,
};

/// 후면 카메라 프레임을 화면 방향으로 세우는 데 필요한 시계 방향 각도.
int calculateFrameRotation(
  int sensorOrientation,
  DeviceOrientation deviceOrientation,
) =>
    (sensorOrientation - _deviceRotationDegrees[deviceOrientation]! + 360) %
    360;

Size calculateUprightSize(Size frameSize, int rotation) =>
    rotation % 180 == 0 ? frameSize : frameSize.flipped;

/// 바로 세운 프레임의 좌표를 가이드 기준 0~1 좌표로 바꾼다.
/// 미리보기가 화면을 가득 채우며 잘린 만큼(BoxFit.cover)을 함께 보정한다.
Rect normalizeToGuide(
  Rect box, {
  required Size uprightSize,
  required Size viewport,
}) {
  final scale = math.max(
    viewport.width / uprightSize.width,
    viewport.height / uprightSize.height,
  );
  final offsetX = (viewport.width - uprightSize.width * scale) / 2;
  final offsetY = (viewport.height - uprightSize.height * scale) / 2;
  final guide = labelGuide(viewport);
  return Rect.fromLTRB(
    (box.left * scale + offsetX - guide.left) / guide.width,
    (box.top * scale + offsetY - guide.top) / guide.height,
    (box.right * scale + offsetX - guide.left) / guide.width,
    (box.bottom * scale + offsetY - guide.top) / guide.height,
  );
}

/// 카메라 프레임에서 글자 줄을 찾는다. ML Kit은 이 파일에서만 쓴다.
class LabelTextDetector {
  LabelTextDetector({
    required this.sensorOrientation,
    required this.onLines,
    required this.onUnavailable,
    @visibleForTesting Duration Function()? readElapsed,
  }) {
    final clock = Stopwatch()..start();
    _readElapsed = readElapsed ?? () => clock.elapsed;
  }

  static const _recognitionTimeout = Duration(seconds: 5);

  final int sensorOrientation;
  final ScanLinesCallback onLines;
  final VoidCallback onUnavailable;

  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  late final Duration Function() _readElapsed;
  Duration? _lastFrameAt;
  Future<void>? _recognition;
  bool _closed = false;

  static bool get isSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// 인식 중이거나 간격이 짧은 프레임은 쌓아 두지 않고 버린다.
  void addFrame(
    LabelFrame frame, {
    required DeviceOrientation deviceOrientation,
    required Size viewport,
  }) {
    if (_closed || _recognition != null || viewport.isEmpty) return;
    final elapsed = _readElapsed();
    final last = _lastFrameAt;
    if (last != null && elapsed - last < AutoCapture.interval) return;
    _lastFrameAt = elapsed;
    _recognition = _recognize(frame, deviceOrientation, viewport, elapsed)
        .whenComplete(() {
      _recognition = null;
    });
  }

  /// 진행 중인 인식의 결과는 버리고, 인식이 끝난 뒤 ML Kit을 해제한다.
  void close() {
    if (_closed) return;
    _closed = true;
    unawaited((_recognition ?? Future<void>.value()).then((_) async {
      try {
        await _recognizer.close();
      } catch (_) {
        // 인식기를 만들지 못한 기기에서는 해제할 것이 없다.
      }
    }));
  }

  Future<void> _recognize(
    LabelFrame frame,
    DeviceOrientation deviceOrientation,
    Size viewport,
    Duration elapsed,
  ) async {
    final List<ScanLine> lines;
    try {
      lines = await _readLines(frame, deviceOrientation, viewport);
    } catch (_) {
      if (!_closed) onUnavailable();
      return;
    }
    if (!_closed) onLines(lines, elapsed);
  }

  Future<List<ScanLine>> _readLines(
    LabelFrame frame,
    DeviceOrientation deviceOrientation,
    Size viewport,
  ) async {
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    if (!isAndroid && frame.bytes.length < frame.bytesPerRow * frame.height) {
      throw const FormatException('Unexpected camera frame format');
    }

    // iOS 카메라 플러그인은 이미 바로 세운 프레임을 준다.
    final rotation = isAndroid
        ? calculateFrameRotation(sensorOrientation, deviceOrientation)
        : 0;
    final frameSize = Size(frame.width.toDouble(), frame.height.toDouble());
    final uprightSize = calculateUprightSize(frameSize, rotation);
    // 기기를 돌리는 동안에는 프레임과 화면의 방향이 달라 좌표를 맞출 수 없다.
    if ((uprightSize.width > uprightSize.height) !=
        (viewport.width > viewport.height)) {
      return const [];
    }

    final result = await _recognizer
        .processImage(InputImage.fromBytes(
          bytes: isAndroid ? grayscaleNv21(frame) : frame.bytes,
          metadata: InputImageMetadata(
            size: frameSize,
            rotation: InputImageRotationValue.fromRawValue(rotation)!,
            format:
                isAndroid ? InputImageFormat.nv21 : InputImageFormat.bgra8888,
            bytesPerRow: isAndroid ? frame.width : frame.bytesPerRow,
          ),
        ))
        .timeout(_recognitionTimeout);
    return [
      for (final block in result.blocks)
        for (final line in block.lines)
          (
            text: line.text,
            bounds: normalizeToGuide(
              line.boundingBox,
              uprightSize: uprightSize,
              viewport: viewport,
            ),
          ),
    ];
  }
}
