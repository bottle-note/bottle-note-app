import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:app/label_scan/label_scan_contract.dart';
import 'package:image_picker/image_picker.dart';

const int maxLabelPhotoBytes = 4 * 1024 * 1024;

const _heicBrands = {'heic', 'heix', 'hevc', 'hevx', 'heim', 'heis'};
const _heifBrands = {'mif1', 'msf1'};

/// 확장자는 실제 인코딩과 다를 수 있어 파일의 첫 바이트로 형식을 확인한다.
String? detectPhotoMimeType(Uint8List bytes) {
  if (bytes.length < 12) return null;
  if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
    return 'image/jpeg';
  }
  if (bytes[0] == 0x89 && latin1.decode(bytes.sublist(1, 4)) == 'PNG') {
    return 'image/png';
  }
  if (latin1.decode(bytes.sublist(4, 8)) != 'ftyp') return null;
  final brand = latin1.decode(bytes.sublist(8, 12));
  if (_heicBrands.contains(brand)) return 'image/heic';
  if (_heifBrands.contains(brand)) return 'image/heif';
  return null;
}

LabelScanResult encodeLabelPhoto(Uint8List bytes) {
  if (bytes.length > maxLabelPhotoBytes) {
    return labelScanError('PHOTO_TOO_LARGE');
  }
  final mimeType = detectPhotoMimeType(bytes);
  if (mimeType == null) return labelScanError('PHOTO_FAILED');
  return labelScanSuccess(mimeType: mimeType, base64: base64Encode(bytes));
}

Future<LabelScanResult> readLabelPhoto(XFile photo) async {
  try {
    return encodeLabelPhoto(await photo.readAsBytes());
  } catch (_) {
    return labelScanError('PHOTO_FAILED');
  } finally {
    await _deleteTemporaryPhoto(photo);
  }
}

/// 플러그인이 만든 임시 복사본만 지운다. 앨범의 원본에는 영향이 없다.
Future<void> _deleteTemporaryPhoto(XFile photo) async {
  if (photo.path.isEmpty) return;
  try {
    await File(photo.path).delete();
  } on FileSystemException {
    // 이미 지워졌으면 할 일이 없다.
  }
}
