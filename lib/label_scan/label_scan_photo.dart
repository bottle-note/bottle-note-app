import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app/label_scan/label_scan_contract.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

const _maxEdge = 1920;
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

ui.TargetImageSize _targetSize(int width, int height) {
  if (width <= _maxEdge && height <= _maxEdge) {
    return const ui.TargetImageSize();
  }
  return width >= height
      ? const ui.TargetImageSize(width: _maxEdge)
      : const ui.TargetImageSize(height: _maxEdge);
}

typedef _Pixels = ({int width, int height, ByteData rgba});

Future<_Pixels> _decodePhoto(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: _targetSize,
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final rgba =
          await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (rgba == null) throw const FormatException();
      return (width: image.width, height: image.height, rgba: rgba);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

Uint8List? compressLabelPhoto({
  required int width,
  required int height,
  required ByteData rgba,
  int maxBytes = maxLabelPhotoBytes,
}) {
  // JPEG 인코더가 투명 픽셀을 흰색과 합치므로 매번 같은 원본에서 시작한다.
  for (final quality in [85, 75, 65, 55]) {
    final image = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
    );
    final jpeg = img.encodeJpg(image, quality: quality);
    if (jpeg.length <= maxBytes) return jpeg;
  }
  return null;
}

LabelScanResult _encodePixels(_Pixels pixels) {
  final jpeg = compressLabelPhoto(
    width: pixels.width,
    height: pixels.height,
    rgba: pixels.rgba,
  );
  return jpeg == null
      ? labelScanError('PHOTO_TOO_LARGE')
      : encodeLabelPhoto(jpeg);
}

Future<LabelScanResult> readLabelPhoto(XFile photo) async {
  try {
    final bytes = await photo.readAsBytes();
    final mime = detectPhotoMimeType(bytes);
    if (mime == null) return labelScanError('PHOTO_FAILED');
    late final _Pixels pixels;
    try {
      pixels = await _decodePhoto(bytes);
    } catch (_) {
      // HEIC를 디코딩하지 못하는 기기에서도 서버가 받는 원본은 보낼 수 있다.
      if (mime == 'image/heic' || mime == 'image/heif') {
        return encodeLabelPhoto(bytes);
      }
      rethrow;
    }
    return await compute(_encodePixels, pixels);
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
