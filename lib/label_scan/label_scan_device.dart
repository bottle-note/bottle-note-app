import 'package:camera/camera.dart';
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
  Future<void> setTorch(bool on);
  Future<XFile> takePhoto();
  Future<XFile?> pickFromAlbum();
}

class NativeLabelScanDevice implements LabelScanDevice {
  static const double _maxAlbumPhotoEdge = 2400;
  static const int _albumPhotoQuality = 85;

  CameraController? _controller;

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
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
  }

  @override
  Widget buildPreview() {
    final controller = _controller;
    final previewSize = controller?.value.previewSize;
    if (controller == null || previewSize == null) return const SizedBox();

    return OrientationBuilder(builder: (context, orientation) {
      // previewSize는 기기 방향과 관계없이 센서의 가로 방향 기준이다.
      final size = orientation == Orientation.portrait
          ? previewSize.flipped
          : previewSize;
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
