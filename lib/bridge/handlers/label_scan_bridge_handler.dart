import 'package:app/bridge/handlers/bridge_handler_base.dart';
import 'package:app/label_scan/label_scan_contract.dart';
import 'package:app/label_scan/label_scan_device.dart';
import 'package:app/label_scan/label_scan_photo.dart';
import 'package:app/label_scan/label_scan_screen.dart';
import 'package:app/main.dart';
import 'package:flutter/material.dart';

/// 라벨 스캔 브릿지 핸들러. 요청 하나에 결과를 한 번만 돌려준다.
mixin LabelScanBridgeHandler on BridgeHandlerBase {
  // WebView를 다시 만들면 핸들러도 새로 생기지만 열린 카메라는 그대로 남는다.
  static bool _isScanning = false;

  Future<LabelScanResult> scanLabel(List<dynamic> arguments) async {
    final request = LabelScanRequest.parse(arguments);
    if (request == null) return labelScanError('INVALID_REQUEST');
    if (_isScanning) return labelScanError('BUSY');

    _isScanning = true;
    try {
      final device = NativeLabelScanDevice();
      return request.source == LabelScanSource.album
          ? await _pickLabelFromAlbum(device)
          : await _openLabelCamera(device, request);
    } catch (e) {
      logger.e('라벨 스캔 실패: ${e.runtimeType}');
      return labelScanError('PHOTO_FAILED');
    } finally {
      _isScanning = false;
    }
  }

  Future<LabelScanResult> _pickLabelFromAlbum(LabelScanDevice device) async {
    final photo = await device.pickFromAlbum();
    return photo == null ? labelScanCancelled : readLabelPhoto(photo);
  }

  Future<LabelScanResult> _openLabelCamera(
    LabelScanDevice device,
    LabelScanRequest request,
  ) async {
    final navigator = navigatorKey.currentState;
    if (navigator == null) return labelScanError('CAMERA_UNAVAILABLE');

    final result = await navigator.push<LabelScanResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => LabelScanScreen(
          device: device,
          remaining: request.remaining,
        ),
      ),
    );
    // 시스템 뒤로 가기는 결과 없이 화면을 닫는다.
    return result ?? labelScanCancelled;
  }
}
