import 'dart:async';

import 'package:app/label_scan/camera_permission.dart';
import 'package:app/label_scan/label_camera.dart';
import 'package:app/label_scan/label_scan_contract.dart';
import 'package:app/label_scan/label_scan_device.dart';
import 'package:app/label_scan/label_scan_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show XFile;

/// 사진 한 장을 골라 [LabelScanResult]로 닫히는 촬영 화면.
class LabelScanScreen extends StatefulWidget {
  const LabelScanScreen({
    super.key,
    required this.device,
    required this.remaining,
  });

  final LabelScanDevice device;
  final int remaining;

  @override
  State<LabelScanScreen> createState() => _LabelScanScreenState();
}

class _LabelScanScreenState extends State<LabelScanScreen>
    with WidgetsBindingObserver {
  // 열기·촬영·닫기가 겹치면 플러그인이 실패하므로 순서대로 실행한다.
  Future<void> _cameraTasks = Future<void>.value();

  bool _cameraOpen = false;
  bool _permissionDenied = false;
  bool _permissionRequested = false;
  bool _inForeground = true;
  bool _selecting = false;
  bool _photoTaken = false;
  bool _finished = false;
  bool _torchOn = false;
  bool _torchAvailable = true;

  LabelScanDevice get _device => widget.device;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _runCameraTask(_device.closeCamera);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _inForeground = true;
        _startCamera();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _inForeground = false;
        _stopCamera();
      // 권한 안내처럼 화면 일부만 가려질 때는 카메라를 유지한다.
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _runCameraTask(Future<void> Function() task) {
    // 앞선 작업의 실패는 그 작업을 요청한 쪽에서 처리한다.
    final next = _cameraTasks.then((_) => task());
    _cameraTasks = next.catchError((_) {});
    return _cameraTasks;
  }

  bool get _canStartCamera =>
      mounted && !_finished && _inForeground && !_selecting && !_cameraOpen;

  Future<bool> _checkPermission() {
    // 복귀할 때마다 다시 요청하면 거부한 사용자에게 권한 창이 반복된다.
    if (_permissionRequested) return _device.hasCameraPermission();
    _permissionRequested = true;
    return _device.requestCameraPermission();
  }

  Future<void> _startCamera() => _runCameraTask(() async {
        if (!_canStartCamera) return;
        try {
          final granted = await _checkPermission();
          if (!mounted) return;
          setState(() => _permissionDenied = !granted);
          if (!granted || !_canStartCamera) return;

          await _device.openCamera();
          _cameraOpen = true;
          if (mounted) setState(() => _torchOn = false);
        } catch (_) {
          // 여는 도중 앱이 가려지면 실패할 수 있다. 복귀할 때 다시 연다.
          if (_inForeground) _finish(labelScanError('CAMERA_UNAVAILABLE'));
        }
      });

  Future<void> _stopCamera() => _runCameraTask(() async {
        if (!_cameraOpen) return;
        _cameraOpen = false;
        if (mounted) setState(() => _torchOn = false);
        await _device.closeCamera();
      });

  void _finish(LabelScanResult result) {
    if (_finished || !mounted) return;
    _finished = true;
    Navigator.of(context).pop(result);
  }

  void _close() => _finish(labelScanCancelled);

  Future<void> _finishWithPhoto(XFile photo) async {
    if (mounted) setState(() => _photoTaken = true);
    _finish(await readLabelPhoto(photo));
  }

  Future<void> _capture() async {
    if (_selecting || _finished || !_cameraOpen) return;
    setState(() {
      _selecting = true;
      _photoTaken = true;
    });
    await _runCameraTask(() async {
      try {
        await _finishWithPhoto(await _device.takePhoto());
      } catch (_) {
        _finish(labelScanError('PHOTO_FAILED'));
      }
    });
  }

  Future<void> _pickFromAlbum() async {
    if (_selecting || _finished) return;
    _selecting = true;
    try {
      final photo = await _device.pickFromAlbum();
      if (photo != null) {
        await _finishWithPhoto(photo);
        return;
      }
    } catch (_) {
      _finish(labelScanError('PHOTO_FAILED'));
      return;
    }
    _selecting = false;
    await _startCamera();
  }

  Future<void> _toggleTorch() => _runCameraTask(() async {
        if (!_cameraOpen) return;
        final next = !_torchOn;
        try {
          await _device.setTorch(next);
          if (mounted) setState(() => _torchOn = next);
        } catch (_) {
          if (mounted) setState(() => _torchAvailable = false);
        }
      });

  Widget _buildContent() {
    if (_permissionDenied) {
      return CameraPermission(
        onSettings: _device.openPermissionSettings,
        onAlbum: _pickFromAlbum,
        onClose: _close,
      );
    }
    if (!_cameraOpen && !_photoTaken) return _Preparing(onClose: _close);
    return LabelCamera(
      preview: _cameraOpen ? _device.buildPreview() : const SizedBox(),
      remaining: widget.remaining,
      automatic: false,
      captured: _photoTaken,
      torchOn: _torchOn,
      onToggleTorch: _torchAvailable ? _toggleTorch : null,
      onCapture: _capture,
      onAlbum: _pickFromAlbum,
      onClose: _close,
    );
  }

  @override
  Widget build(BuildContext context) {
    final onLightBackground =
        _permissionDenied && Theme.of(context).brightness == Brightness.light;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: onLightBackground
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: _buildContent(),
    );
  }
}

class _Preparing extends StatelessWidget {
  const _Preparing({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xff100e0c),
        child: SafeArea(
          child: Stack(children: [
            const Center(child: CircularProgressIndicator(color: Colors.white)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: IconButton(
                tooltip: '닫기',
                onPressed: onClose,
                color: Colors.white,
                icon: const Icon(Icons.close),
              ),
            ),
          ]),
        ),
      );
}
