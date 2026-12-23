import 'package:flutter/material.dart';

class CameraPermission extends StatelessWidget {
  const CameraPermission({
    super.key,
    required this.onSettings,
    required this.onAlbum,
    required this.onClose,
  });

  final VoidCallback onSettings, onAlbum, onClose;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xffe58257);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = dark ? Colors.white : const Color(0xff26221f);
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    return Material(
      color: dark ? const Color(0xff211c19) : Colors.white,
      child: SafeArea(
          child: Column(children: [
        SizedBox(
            height: 52,
            child: Stack(alignment: Alignment.center, children: [
              Text('라벨 스캔',
                  style: TextStyle(
                      color: foreground,
                      fontSize: 16,
                      fontWeight: FontWeight.bold)),
              Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: IconButton(
                          tooltip: '닫기',
                          icon: const Icon(Icons.close),
                          color: foreground,
                          onPressed: onClose)))
            ])),
        Expanded(
            child: Center(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(children: [
                      const CircleAvatar(
                          radius: 40,
                          backgroundColor: Color(0x18e58257),
                          child: Icon(Icons.no_photography_outlined,
                              size: 36, color: accent)),
                      const SizedBox(height: 24),
                      Text('카메라 권한이 필요해요',
                          style: TextStyle(
                              color: foreground,
                              fontSize: 21,
                              fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      Text('설정에서 카메라를 허용하거나\n앨범에서 사진을 선택해 주세요.',
                          style: TextStyle(
                              color: foreground, fontSize: 15, height: 1.5),
                          textAlign: TextAlign.center),
                    ])))),
        Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                      style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 52),
                          shape: shape),
                      onPressed: onSettings,
                      child: const Text('설정 열기',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold))),
                  const SizedBox(height: 8),
                  TextButton(
                      style: TextButton.styleFrom(
                          foregroundColor: foreground,
                          minimumSize: const Size(0, 52),
                          shape: shape),
                      onPressed: onAlbum,
                      child: const Text('앨범에서 선택',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.bold)))
                ]))
      ])),
    );
  }
}
