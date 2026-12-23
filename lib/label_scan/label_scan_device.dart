import 'package:app/label_scan/auto_capture.dart';
import 'package:app/label_scan/label_text_detector.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:permission_handler/permission_handler.dart';

/// 촬영 화면이 쓰는 기기 기능. 화면은 플러그인을 직접 쓰지 않는다.
abstract interface class LabelScanDevice {
  Future<bool> requestCameraPermission();
  Future<bool> hasCameraPermission();
  Future<void> openPermissionSettings();
  Future<void> openCamera();
  Future<void> closeCamera();
  Widget buildPreview();

  /// 자동 인식을 쓸 수 없으면 false를 돌려준다. 시작한 뒤 인식이 실패하면
  /// [onUnavailable]을 부르며, 여러 번 부를 수 있다.
  Future<bool> startLabelDetection({
    required ScanLinesCallback onLines,
    required VoidCallback onUnavailable,
  });
  Future<void> stopLabelDetection();
  Future<void> setTorch(bool on);
  Future<XFile> takePhoto();
  Future<XFile?> pickFromAlbum();
}

class NativeLabelScanDevice implements LabelScanDevice {
  static const double _maxAlbumPhotoEdge = 2400;
  static const int _albumPhotoQuality = 85;

  CameraController? _controller;
  LabelTextDetector? _detector;
  Size _viewport = Size.zero;

  @override
  Future<bool> requestCameraPermission() async =>
      (await Permission.camera.request()).isGranted;

  @override
  Future<bool> hasCameraPermission() => Permission.camera.isGranted;

  @override
  Future<void> openPermissionSettings() async {
    await openAppSettings();
  }

  @override
  Future<void> openCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw CameraException('NoCamera', 'No camera is available');
    }
    final controller = CameraController(
      cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      ),
      // 1080p 사진은 라벨 글자를 읽을 수 있으면서 4 MiB를 넘지 않는다.
      ResolutionPreset.veryHigh,
      enableAudio: false,
      // CameraX의 NV21 변환은 일부 기기에서 UV 버퍼 범위를 벗어난다.
      imageFormatGroup: defaultTargetPlatform == TargetPlatform.android
          ? ImageFormatGroup.yuv420
          : ImageFormatGroup.bgra8888,
    );
    try {
      await controller.initialize();
    } catch (_) {
      await controller.dispose();
      rethrow;
    }
    _controller = controller;
    try {
      await controller.setFlashMode(FlashMode.off);
    } on CameraException {
      // 플래시가 없는 기기도 촬영할 수 있다.
    }
  }

  @override
  Future<void> closeCamera() async {
    try {
      await stopLabelDetection();
    } catch (_) {
      // 스트림을 멈추지 못해도 카메라는 반드시 해제한다.
    }
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
  }

  @override
  Future<bool> startLabelDetection({
    required ScanLinesCallback onLines,
    required VoidCallback onUnavailable,
  }) async {
    final controller = _controller;
    // 전면 카메라는 미리보기가 좌우로 뒤집혀 가이드 좌표와 맞지 않는다.
    if (controller == null ||
        controller.description.lensDirection != CameraLensDirection.back ||
        !LabelTextDetector.isSupportedPlatform) {
      return false;
    }
    final detector = LabelTextDetector(
      sensorOrientation: controller.description.sensorOrientation,
      onLines: onLines,
      onUnavailable: onUnavailable,
    );
    _detector = detector;
    try {
      await controller.startImageStream((image) {
        if (_detector != detector) return;
        final android = defaultTargetPlatform == TargetPlatform.android;
        if (image.planes.isEmpty ||
            (android && image.planes.first.bytesPerPixel != 1) ||
            (!android && image.planes.length != 1)) {
          onUnavailable();
          return;
        }
        final plane = image.planes.first;
        detector.addFrame(
          (
            bytes: plane.bytes,
            width: image.width,
            height: image.height,
            bytesPerRow: plane.bytesPerRow,
          ),
          deviceOrientation: controller.value.deviceOrientation,
          viewport: _viewport,
        );
      });
      return true;
    } catch (_) {
      await stopLabelDetection();
      return false;
    }
  }

  @override
  Future<void> stopLabelDetection() async {
    _detector?.close();
    _detector = null;
    final controller = _controller;
    if (controller != null && controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
  }

  @override
  Widget buildPreview() {
    final controller = _controller;
    final previewSize = controller?.value.previewSize;
    if (controller == null || previewSize == null) return const SizedBox();

    return LayoutBuilder(builder: (context, constraints) {
      _viewport = constraints.biggest;
      // previewSize는 기기 방향과 관계없이 센서의 가로 방향 기준이다.
      final size = _viewport.width > _viewport.height
          ? previewSize
          : previewSize.flipped;
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: CameraPreview(controller),
          ),
        ),
      );
    });
  }

  @override
  Future<void> setTorch(bool on) =>
      _controller!.setFlashMode(on ? FlashMode.torch : FlashMode.off);

  @override
  Future<XFile> takePhoto() => _controller!.takePicture();

  @override
  Future<XFile?> pickFromAlbum() => ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: _maxAlbumPhotoEdge,
        maxHeight: _maxAlbumPhotoEdge,
        imageQuality: _albumPhotoQuality,
        // 사진 정보를 요구하지 않으면 iOS에서 보관함 전체 권한 없이 고를 수 있다.
        requestFullMetadata: false,
      );
}
