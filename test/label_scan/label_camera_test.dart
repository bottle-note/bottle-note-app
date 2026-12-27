import 'package:app/label_scan/camera_permission.dart';
import 'package:app/label_scan/auto_capture.dart';
import 'package:app/label_scan/label_camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ScanLine line(double width, double height) => (
        text: 'Oak',
        bounds: Rect.fromCenter(
            center: const Offset(.5, .5), width: width, height: height)
      );
  test('영역 높이 4%, 너비 12% 경계에서 세 번 감지하면 한 번만 포착한다', () {
    final gate = AutoCapture();
    final frames = [
      line(.119, .08),
      line(.2, .039),
      line(.12, .04),
      line(.12, .04),
      line(.12, .04),
      line(.12, .04)
    ];
    for (int i = 0; i < frames.length; i++) {
      expect(gate.observe([frames[i]], AutoCapture.interval * i), i == 4);
    }
  });
  test('빠른 프레임, 빈 화면과 긴 간격은 연속 세 번으로 세지 않는다', () {
    final gate = AutoCapture();
    for (final ms in [0, 10, 300, 600, 900, 2000]) {
      expect(
          gate.observe(
              ms == 600 ? [] : [line(.2, .08)], Duration(milliseconds: ms)),
          isFalse);
    }
  });
  testWidgets('320px에서 촬영 안내는 한 줄이고 마지막 한 장만 알린다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Widget screen(int remaining) => MaterialApp(
        home: LabelCamera(
            preview: const SizedBox(),
            remaining: remaining,
            onClose: () {},
            onAlbum: () {},
            onCapture: () {},
            onToggleTorch: () {}));
    await tester.pumpWidget(screen(3));
    expect(find.text('라벨 스캔'), findsOneWidget);
    expect(find.byType(Text), findsNWidgets(3));
    final hint = find.text('라벨을 맞추면 자동으로 찍혀요');
    expect(tester.widget<Text>(hint).softWrap, isFalse);
    expect(tester.getSize(hint).height, lessThan(30));
    await tester.pumpWidget(screen(1));
    expect(find.text('오늘 1장 남았어요'), findsOneWidget);
    expect(find.text('라벨 스캔'), findsNothing);
    await tester.pumpWidget(screen(0));
    expect(find.text('오늘 1장 남았어요'), findsNothing);
    expect(find.bySemanticsLabel('직접 촬영'), findsNothing);
  });

  testWidgets('직접 촬영과 앨범을 제공하고 포착한 뒤에는 중복 입력을 막는다', (tester) async {
    var taps = 0;
    Widget screen(bool captured) => MaterialApp(
        home: LabelCamera(
            preview: const SizedBox(),
            remaining: 3,
            onClose: () {},
            onAlbum: () => taps++,
            onCapture: () => taps++,
            onToggleTorch: null,
            captured: captured));
    await tester.pumpWidget(screen(false));
    await tester.tap(find.text('앨범'));
    await tester.tap(find.bySemanticsLabel('직접 촬영'));
    expect(taps, 2);
    await tester.pumpWidget(screen(true));
    expect(find.text('앨범'), findsNothing);
    expect(find.bySemanticsLabel('직접 촬영'), findsNothing);
  });

  test('중앙 밖의 글자와 기호는 제외하고 한글도 글자로 센다', () {
    final gate = AutoCapture();
    for (int i = 0; i < 6; i++) {
      expect(
          gate.observe([
            (text: 'Oak', bounds: const Rect.fromLTWH(.02, .45, .14, .08)),
            (text: '1!', bounds: const Rect.fromLTWH(.4, .45, .2, .08)),
            if (i >= 3)
              (text: '위스키', bounds: const Rect.fromLTWH(.4, .45, .2, .08))
          ], AutoCapture.interval * i),
          i == 5);
    }
  });
  testWidgets('카메라 권한을 거부해도 앨범을 열 수 있다', (tester) async {
    var album = false;
    await tester.pumpWidget(MaterialApp(
        home: CameraPermission(
            onSettings: () {}, onClose: () {}, onAlbum: () => album = true)));
    expect(find.text('카메라 권한이 필요해요'), findsOneWidget);
    expect(find.text('설정 열기'), findsOneWidget);
    await tester.tap(find.text('앨범에서 선택'));
    expect(album, isTrue);
  });
}
