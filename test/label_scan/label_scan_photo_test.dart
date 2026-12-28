import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:app/label_scan/label_scan_contract.dart';
import 'package:app/label_scan/label_scan_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

img.Image noisyPhoto(int width, int height) {
  final random = Random(42);
  final photo = img.Image(width: width, height: height);
  final data = photo.toUint8List();
  for (var i = 0; i < data.length; i++) {
    data[i] = random.nextInt(256);
  }
  return photo;
}

Future<img.Image> readJpeg(Uint8List bytes) async {
  final result = await readLabelPhoto(XFile.fromData(bytes));
  expect(result['status'], 'success', reason: result['code']?.toString());
  expect(result['mimeType'], 'image/jpeg');
  final compressed = base64Decode(result['base64'] as String);
  expect(compressed.length, lessThanOrEqualTo(maxLabelPhotoBytes));
  return img.decodeJpg(compressed)!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('4 MiB를 넘는 촬영 사진도 용량 검사 전에 축소한다', () async {
    final original = img.encodeJpg(noisyPhoto(2048, 1024), quality: 100);
    expect(original.length, greaterThan(maxLabelPhotoBytes));
    final photo = await readJpeg(original);
    expect((photo.width, photo.height), (1920, 960));
  });

  test('세로 앨범 사진은 비율을 유지하고 긴 변만 기준으로 삼는다', () async {
    final photo =
        await readJpeg(img.encodePng(img.Image(width: 500, height: 2500)));
    expect((photo.width, photo.height), (384, 1920));
  });

  test('촬영 방향을 픽셀에 반영해 JPEG로 바꾼 뒤에도 세로로 보인다', () async {
    final original = img.Image(width: 120, height: 80);
    original.exif.imageIfd.orientation = 6;
    final photo = await readJpeg(img.encodeJpg(original));
    expect((photo.width, photo.height), (80, 120));
    expect(photo.exif.imageIfd.orientation, isNull);
  });

  test('작은 PNG는 확대하지 않고 투명 영역을 흰색으로 바꾼다', () async {
    final photo = await readJpeg(
        img.encodePng(img.Image(width: 32, height: 16, numChannels: 4)));
    expect((photo.width, photo.height), (32, 16));
    expect(photo.getPixel(0, 0).r, greaterThan(250));
  });

  test('품질 85부터 시작하고 한도를 넘을 때만 원본에서 다시 압축한다', () {
    final image = noisyPhoto(64, 64);
    final rgba = image.getBytes(order: img.ChannelOrder.rgba);
    Uint8List? compress(int limit) => compressLabelPhoto(
          width: image.width,
          height: image.height,
          rgba: ByteData.sublistView(rgba),
          maxBytes: limit,
        );
    final first = img.encodeJpg(image, quality: 85);
    final second = img.encodeJpg(image, quality: 75);
    expect(first.length, greaterThan(second.length));
    expect(compress(first.length), first);
    expect(compress(second.length), second);
    expect(compress(1), isNull);
  });

  test('손상된 사진은 오류를 반환하고 임시 파일을 지운다', () async {
    final directory = await Directory.systemTemp.createTemp('label-photo-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/broken.jpg');
    await file.writeAsBytes([0xff, 0xd8, 0xff, ...List.filled(12, 0)]);
    expect(
        await readLabelPhoto(XFile(file.path)), labelScanError('PHOTO_FAILED'));
    expect(await file.exists(), isFalse);
  });
}
