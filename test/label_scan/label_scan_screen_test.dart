import 'dart:async';
import 'dart:typed_data';

import 'package:app/label_scan/label_scan_contract.dart';
import 'package:app/label_scan/label_scan_device.dart';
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
  final shutter = Completer<XFile>();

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
    return shutter.future;
  }

  @override
  Future<XFile?> pickFromAlbum() async => albumPhoto;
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
                builder: (_) => LabelScanScreen(device: device, remaining: 3),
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
