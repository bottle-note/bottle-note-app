import 'dart:async';

import 'package:app/label_scan/label_camera.dart';
import 'package:app/label_scan/label_text_detector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('좌표 변환', () {
    test('센서와 기기 방향으로 프레임 회전을 계산한다', () {
      expect(calculateFrameRotation(90, DeviceOrientation.portraitUp), 90);
      expect(calculateFrameRotation(90, DeviceOrientation.landscapeLeft), 0);
      expect(calculateFrameRotation(90, DeviceOrientation.portraitDown), 270);
      expect(calculateFrameRotation(90, DeviceOrientation.landscapeRight), 180);
      expect(calculateFrameRotation(270, DeviceOrientation.portraitUp), 270);
    });

    test('90도와 270도 회전만 가로와 세로를 바꾼다', () {
      const frame = Size(1920, 1080);
      expect(calculateUprightSize(frame, 0), frame);
      expect(calculateUprightSize(frame, 180), frame);
      expect(calculateUprightSize(frame, 90), const Size(1080, 1920));
      expect(calculateUprightSize(frame, 270), const Size(1080, 1920));
    });

    for (final (name, viewport, scale, cropped) in [
      ('좌우', const Size(400, 960), .5, const Offset(70, 0)),
      ('위아래', const Size(1080, 1600), 1.0, const Offset(0, 160)),
    ]) {
      test('$name가 잘린 미리보기에서도 가이드와 같은 영역은 0~1이 된다', () {
        final guide = labelGuide(viewport);
        final inFrame = Rect.fromLTRB(
          (guide.left + cropped.dx) / scale,
          (guide.top + cropped.dy) / scale,
          (guide.right + cropped.dx) / scale,
          (guide.bottom + cropped.dy) / scale,
        );
        final normalized = normalizeToGuide(
          inFrame,
          uprightSize: const Size(1080, 1920),
          viewport: viewport,
        );
        expect(normalized.left, closeTo(0, 1e-9));
        expect(normalized.top, closeTo(0, 1e-9));
        expect(normalized.right, closeTo(1, 1e-9));
        expect(normalized.bottom, closeTo(1, 1e-9));
      });
    }
  });

  test('Android 밝기 평면의 행 여백은 빼고 마지막 행 뒤의 여백은 읽지 않는다', () {
    final bytes = Uint8List.fromList([1, 2, 99, 99, 3, 4]);
    expect(grayscaleNv21((bytes: bytes, width: 2, height: 2, bytesPerRow: 4)),
        [1, 2, 3, 4, 128, 128]);
    expect(bytes, [1, 2, 99, 99, 3, 4]);
  });

  test('잘린 밝기 평면은 변환하지 않는다', () {
    expect(
        () => grayscaleNv21(
            (bytes: Uint8List(3), width: 2, height: 2, bytesPerRow: 2)),
        throwsFormatException);
  });

  group('프레임 인식', () {
    const channel = MethodChannel('google_mlkit_text_recognizer');
    const emptyResult = {'text': '', 'blocks': <Object>[]};
    final LabelFrame frame = (
      bytes: Uint8List(160 * 90),
      width: 160,
      height: 90,
      bytesPerRow: 160,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    late List<MethodCall> calls;
    late Completer<Object?> response;
    late Duration elapsed;
    late List<Duration> readings;
    late int failures;
    late LabelTextDetector detector;

    setUp(() {
      calls = [];
      response = Completer();
      elapsed = Duration.zero;
      readings = [];
      failures = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'vision#startTextRecognizer'
            ? response.future
            : null;
      });
      detector = LabelTextDetector(
        sensorOrientation: 90,
        onLines: (_, at) => readings.add(at),
        onUnavailable: () => failures++,
        readElapsed: () => elapsed,
      );
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    void addFrameAt(int milliseconds) {
      elapsed = Duration(milliseconds: milliseconds);
      detector.addFrame(
        frame,
        deviceOrientation: DeviceOrientation.portraitUp,
        viewport: const Size(90, 160),
      );
    }

    test('인식 중이거나 300ms가 지나지 않은 프레임은 요청하지 않는다', () async {
      addFrameAt(0);
      addFrameAt(400);
      await pumpEventQueue();
      expect(calls, hasLength(1));
      final image = (calls.single.arguments as Map)['imageData'] as Map;
      expect((image['metadata'] as Map)['rotation'], 90);

      response.complete(emptyResult);
      await pumpEventQueue();
      addFrameAt(299);
      await pumpEventQueue();
      expect(calls, hasLength(1));

      addFrameAt(300);
      await pumpEventQueue();
      expect(calls, hasLength(2));
      expect(readings, [Duration.zero, const Duration(milliseconds: 300)]);
    });

    test('닫은 뒤 끝난 인식은 버리고 그다음 인식기를 해제한다', () async {
      addFrameAt(0);
      await pumpEventQueue();
      detector.close();
      await pumpEventQueue();
      expect(calls, hasLength(1));

      response.complete(emptyResult);
      await pumpEventQueue();
      expect(readings, isEmpty);
      expect(failures, 0);
      expect(calls.last.method, 'vision#closeTextRecognizer');
    });

    test('ML Kit이 실패하면 사용할 수 없다고 알린다', () async {
      addFrameAt(0);
      await pumpEventQueue();
      response.completeError(PlatformException(code: 'unavailable'));
      await pumpEventQueue();
      expect(failures, 1);
      expect(readings, isEmpty);
    });
  });
}
