import 'dart:async';
import 'dart:typed_data';

import 'package:app/label_scan/auto_capture.dart';
import 'package:app/label_scan/label_scan_contract.dart';
import 'package:app/label_scan/label_scan_device.dart';
import 'package:app/label_scan/label_scan_photo.dart';
import 'package:app/label_scan/label_scan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show XFile;

final _photo = XFile.fromData(
    Uint8List.fromList([0xff, 0xd8, 0xff, ...List.filled(12, 0)]));

class _FakeDevice implements LabelScanDevice {
  bool granted = true;
  bool cameraFails = false;
  XFile? albumPhoto;
  int permissionRequests = 0, opened = 0, closed = 0, taken = 0;

  /// setUp에서 만든 Completer는 FakeAsync 밖에 묶여 pump로 완료되지 않으므로,
  /// 테스트 본문에서 처음 쓸 때 만든다.
  late final shutter = Completer<XFile>();

  bool detectorAvailable = false;
  final events = <String>[];
  final detections =
      <({ScanLinesCallback onLines, VoidCallback onUnavailable})>[];

  /// 기본은 마지막에 시작한 인식이며, 이전 인식의 늦은 결과도 흉내 낼 수 있다.
  void emitReadings(int count, {int? detection, int from = 0}) {
    final target = detections[detection ?? detections.length - 1];
    for (var i = from; i < from + count; i++) {
      target.onLines([
        (text: 'Oak', bounds: const Rect.fromLTWH(.4, .45, .2, .08)),
      ], AutoCapture.interval * i);
    }
  }

  @override
  Future<bool> startLabelDetection({
    required ScanLinesCallback onLines,
    required VoidCallback onUnavailable,
  }) async {
    if (!detectorAvailable) return false;
    events.add('start');
    detections.add((onLines: onLines, onUnavailable: onUnavailable));
    return true;
  }

  @override
  Future<void> stopLabelDetection() async => events.add('stop');

  @override
  Future<bool> requestCameraPermission() async {
    permissionRequests++;
    return granted;
  }

  @override
  Future<bool> hasCameraPermission() async => granted;
  @override
  Future<void> openPermissionSettings() async {}
  @override
  Future<void> openCamera() async {
    if (cameraFails) throw StateError('camera');
    opened++;
  }

  @override
  Future<void> closeCamera() async => closed++;
  @override
  Widget buildPreview() => const SizedBox();
  @override
  Future<void> setTorch(bool on) async {}
  @override
  Future<XFile> takePhoto() {
    taken++;
    events.add('photo');
    return shutter.future;
  }

  @override
  Future<XFile?> pickFromAlbum() async {
    events.add('album');
    return albumPhoto;
  }
}

void main() {
  late List<LabelScanResult?> results;

  Future<void> openScreen(WidgetTester tester, _FakeDevice device) async {
    results = [];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(
            await Navigator.of(context).push<LabelScanResult>(
              MaterialPageRoute(
                builder: (_) => LabelScanScreen(
                  device: device,
                  remaining: 3,
                  readPhoto: (photo) async =>
                      encodeLabelPhoto(await photo.readAsBytes()),
                ),
              ),
            ),
          ),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  testWidgets('셔터를 연달아 눌러도 사진 한 장으로 한 번만 닫힌다', (tester) async {
    final device = _FakeDevice();
    await openScreen(tester, device);
    expect(find.text('앞면 라벨을 맞춰 주세요'), findsOneWidget);

    final shutter = find.bySemanticsLabel('직접 촬영');
    await tester.tap(shutter);
    await tester.tap(shutter);
    await tester.pump();
    device.shutter.complete(_photo);
    await tester.pumpAndSettle();

    expect(device.taken, 1);
    expect(device.closed, 1);
    expect(results.single!['status'], 'success');
    expect(results.single!['mimeType'], 'image/jpeg');
  });

  testWidgets('닫으면 취소를 돌려주고 카메라를 끈다', (tester) async {
    final device = _FakeDevice();
    await openScreen(tester, device);
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();

    expect(results, [labelScanCancelled]);
    expect(device.closed, 1);
  });

  testWidgets('앨범 선택을 취소하면 촬영 화면을 유지한다', (tester) async {
    final device = _FakeDevice();
    await openScreen(tester, device);
    await tester.tap(find.text('앨범'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);

    device.albumPhoto = _photo;
    await tester.tap(find.text('앨범'));
    await tester.pumpAndSettle();
    expect(results.single!['status'], 'success');
    expect(device.taken, 0);
  });

  testWidgets('권한을 거부해도 앨범을 쓰고, 설정에서 허용하면 카메라를 연다', (tester) async {
    final device = _FakeDevice()..granted = false;
    await openScreen(tester, device);
    expect(find.text('카메라 권한이 필요해요'), findsOneWidget);
    await tester.tap(find.text('앨범에서 선택'));
    await tester.pumpAndSettle();
    expect(results, isEmpty);

    device.granted = true;
    _moveToBackgroundAndBack(tester);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('직접 촬영'), findsOneWidget);
    expect(device.permissionRequests, 1);
  });

  testWidgets('앱이 가려지면 카메라를 끄고 복귀하면 다시 연다', (tester) async {
    final device = _FakeDevice();
    await openScreen(tester, device);
    _moveToBackgroundAndBack(tester);
    await tester.pumpAndSettle();

    expect(device.closed, 1);
    expect(device.opened, 2);
    expect(results, isEmpty);
  });

  testWidgets('카메라를 열지 못하면 사진 실패와 다른 오류를 돌려준다', (tester) async {
    await openScreen(tester, _FakeDevice()..cameraFails = true);
    expect(results, [labelScanError('CAMERA_UNAVAILABLE')]);
  });

  group('자동 촬영', () {
    const automaticHint = '라벨을 맞추면 자동으로 찍혀요';
    const manualHint = '앞면 라벨을 맞춰 주세요';
    late _FakeDevice device;

    setUp(() => device = _FakeDevice()..detectorAvailable = true);

    testWidgets('세 번 감지하면 스트림을 멈춘 뒤 사진 한 장만 찍는다', (tester) async {
      await openScreen(tester, device);
      expect(find.text(automaticHint), findsOneWidget);

      device.emitReadings(2);
      await tester.pump();
      expect(device.taken, 0);

      device.emitReadings(1, from: 2);
      // 화면이 다시 그려지기 전에 셔터를 눌러도 겹쳐 찍지 않는다.
      await tester.tap(find.bySemanticsLabel('직접 촬영'));
      device.emitReadings(3, from: 3);
      await tester.pump();
      expect(find.text('라벨을 찾았어요'), findsOneWidget);
      expect(device.events, ['start', 'stop', 'photo']);

      device.shutter.complete(_photo);
      await tester.pumpAndSettle();
      expect(device.taken, 1);
      expect(results.single!['status'], 'success');
    });

    testWidgets('직접 찍은 뒤 도착한 인식 결과는 무시한다', (tester) async {
      await openScreen(tester, device);
      device.emitReadings(2);
      await tester.tap(find.bySemanticsLabel('직접 촬영'));
      device.emitReadings(1, from: 2);
      await tester.pump();
      expect(find.text('사진을 준비하고 있어요'), findsOneWidget);

      device.shutter.complete(_photo);
      await tester.pumpAndSettle();
      expect(device.events.take(3), ['start', 'stop', 'photo']);
      expect(device.taken, 1);
      expect(results, hasLength(1));
    });

    testWidgets('인식이 실패하면 직접 촬영으로 바꾼다', (tester) async {
      await openScreen(tester, device);
      device.detections.single.onUnavailable();
      device.detections.single.onUnavailable();
      device.emitReadings(3);
      await tester.pumpAndSettle();
      expect(find.text(manualHint), findsOneWidget);
      expect(device.events, ['start', 'stop']);

      await tester.tap(find.bySemanticsLabel('직접 촬영'));
      device.shutter.complete(_photo);
      await tester.pumpAndSettle();
      expect(device.taken, 1);
      expect(results.single!['status'], 'success');
    });

    testWidgets('앨범을 열기 전에 멈추고 취소하면 새로 인식한다', (tester) async {
      await openScreen(tester, device);
      device.emitReadings(2);
      await tester.tap(find.text('앨범'));
      await tester.pumpAndSettle();
      expect(device.events, ['start', 'stop', 'album', 'start']);
      expect(find.text(automaticHint), findsOneWidget);

      device.emitReadings(3, detection: 0);
      device.emitReadings(1, from: 2);
      await tester.pumpAndSettle();
      expect(device.taken, 0);
    });

    testWidgets('앱이 가려지면 이전 인식을 버리고 복귀하면 새로 인식한다', (tester) async {
      await openScreen(tester, device);
      device.emitReadings(2);
      _moveToBackgroundAndBack(tester);
      device.emitReadings(3, detection: 0);
      await tester.pumpAndSettle();
      expect(device.taken, 0);
      expect(device.detections, hasLength(2));

      device.emitReadings(3);
      await tester.pump();
      expect(device.taken, 1);
    });

    testWidgets('앱이 비활성인 동안에는 자동으로 찍지 않는다', (tester) async {
      await openScreen(tester, device);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      device.emitReadings(3);
      await tester.pump();
      expect(device.taken, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(device.detections, hasLength(1));
    });

    testWidgets('시스템 뒤로 가기로 닫는 중에는 찍지 않는다', (tester) async {
      await openScreen(tester, device);
      await tester.binding.handlePopRoute();
      await tester.pump();
      device.emitReadings(3);
      await tester.pumpAndSettle();

      expect(device.taken, 0);
      expect(device.events, ['start', 'stop']);
      expect(results, [null]);
      expect(find.text('열기'), findsOneWidget);
    });
  });
}

void _moveToBackgroundAndBack(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}
