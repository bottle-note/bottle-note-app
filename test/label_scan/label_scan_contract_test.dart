import 'dart:convert';
import 'dart:typed_data';

import 'package:app/bridge/bridge_setup_script.dart';
import 'package:app/label_scan/label_scan_contract.dart';
import 'package:app/label_scan/label_scan_photo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const request = {
    'remaining': 3,
    'resetsAt': '2026-12-24T00:00:00+09:00',
    'source': 'camera',
  };

  Uint8List photo(List<int> header) =>
      Uint8List.fromList([...header, ...List.filled(12, 0)]);

  test('웹이 호출하는 채널을 등록한다', () {
    expect(BridgeSetupScript.script, contains("_setupChannel('scanLabel')"));
  });

  test('웹 요청을 읽는다', () {
    final parsed = LabelScanRequest.parse([request])!;
    expect(parsed.remaining, 3);
    expect(parsed.resetsAt, DateTime.utc(2026, 12, 23, 15));
    expect(parsed.source, LabelScanSource.camera);
    expect(
      LabelScanRequest.parse([
        {...request, 'remaining': 2.0, 'source': 'album'}
      ])!
          .source,
      LabelScanSource.album,
    );
  });

  test('계약과 다른 요청은 거절한다', () {
    for (final arguments in [
      [],
      ['camera'],
      [
        {...request, 'remaining': 0}
      ],
      [
        {...request, 'resetsAt': 'tomorrow'}
      ],
      [
        {...request, 'source': 'video'}
      ],
    ]) {
      expect(LabelScanRequest.parse(arguments), isNull, reason: '$arguments');
    }
  });

  test('파일 내용으로 MIME 유형을 정한다', () {
    final cases = {
      'image/jpeg': [0xff, 0xd8, 0xff],
      'image/png': [0x89, ...ascii.encode('PNG')],
      'image/heic': [0, 0, 0, 24, ...ascii.encode('ftypheic')],
      'image/heif': [0, 0, 0, 24, ...ascii.encode('ftypmif1')],
    };
    cases.forEach((mimeType, header) {
      expect(encodeLabelPhoto(photo(header)), {
        'status': 'success',
        'mimeType': mimeType,
        'base64': base64Encode(photo(header)),
      });
    });
  });

  test('알 수 없는 형식과 4 MiB를 넘는 사진을 구분한다', () {
    expect(encodeLabelPhoto(photo([1, 2, 3])), labelScanError('PHOTO_FAILED'));
    expect(encodeLabelPhoto(Uint8List(maxLabelPhotoBytes + 1)),
        labelScanError('PHOTO_TOO_LARGE'));
  });
}
