import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class ThreeDeviceController {
  WebViewController? _web;
  Completer<Uint8List>? _pendingFrame;
  bool _ready = false;

  bool get isReady => _ready;

  Future<void> _attach(WebViewController web) async {
    _web = web;
    // Halaman selesai dimuat belum berarti three.js berhasil dimuat
    final result = await web.runJavaScriptReturningResult(
      "typeof window.captureFrame === 'function'",
    );
    _ready = result.toString() == 'true';
  }

  void _handleFrameMessage(String dataUrl) {
    if (_pendingFrame == null || _pendingFrame!.isCompleted) return;
    final commaIdx = dataUrl.indexOf(',');
    if (commaIdx == -1) {
      _pendingFrame!.completeError(Exception('Format PNG 3D tidak valid.'));
      return;
    }
    try {
      final bytes = base64Decode(dataUrl.substring(commaIdx + 1));
      _pendingFrame!.complete(bytes);
    } catch (e) {
      _pendingFrame!.completeError(e);
    }
  }

  Future<void> setPhoneColor(Color color) async {
    if (!_ready || _web == null) return;
    final hex = '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    await _web!.runJavaScript("window.setPhoneColor && window.setPhoneColor('$hex');");
  }

  Future<void> setBackground(Color from, Color to, String direction) async {
    if (!_ready || _web == null) return;
    String hex(Color c) =>
        '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    await _web!.runJavaScript(
      "window.setBackground && window.setBackground('${hex(from)}', '${hex(to)}', '$direction');",
    );
  }

  Future<void> setModel(String model) async {
    if (!_ready || _web == null) return;
    await _web!.runJavaScript("window.setModel && window.setModel('$model');");
  }

  Future<void> setMode(String mode) async {
    if (!_ready || _web == null) return;
    await _web!.runJavaScript("window.setMode && window.setMode('$mode');");
  }

  Future<void> setScreenImageFile(String? path) async {
    if (!_ready || _web == null || path == null || path.isEmpty) return;
    final file = File(path);
    if (!file.existsSync()) return;

    final bytes = await file.readAsBytes();
    final lower = path.toLowerCase();
    final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
    final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
    await _web!.runJavaScript(
      "window.setScreenImage && window.setScreenImage('$dataUrl');",
    );
  }

  /// Menangkap 1 frame 3D di waktu t (0.0 .. 1.0) menjadi bytes PNG
  Future<Uint8List> captureFrame(double t) async {
    if (!_ready || _web == null) {
      throw Exception('Engine 3D belum siap.');
    }
    _pendingFrame = Completer<Uint8List>();
    final clamped = t.clamp(0.0, 1.0).toStringAsFixed(4);
    await _web!.runJavaScript('window.captureFrame && window.captureFrame($clamped);');
    return _pendingFrame!.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => throw Exception('Timeout menangkap frame 3D pada t=$clamped'),
    );
  }

  Future<void> resumePreview() async {
    if (!_ready || _web == null) return;
    await _web!.runJavaScript('window.resumePreview && window.resumePreview();');
  }
}

class ThreeDeviceView extends StatefulWidget {
  final ThreeDeviceController controller;
  final String? screenImagePath;
  final Color phoneColor;
  final String mode; // 'spin3d' | 'heroTilt'
  final String model; // 'samsung' | 'iphone' | 'laptop' | 'macbook'
  final Color bgFrom;
  final Color bgTo;
  final String bgDirection; // 'diagonal' | 'vertical' | 'horizontal'

  const ThreeDeviceView({
    super.key,
    required this.controller,
    this.screenImagePath,
    this.phoneColor = const Color(0xFF1C212B),
    this.mode = 'spin3d',
    this.model = 'samsung',
    required this.bgFrom,
    required this.bgTo,
    required this.bgDirection,
  });

  @override
  State<ThreeDeviceView> createState() => _ThreeDeviceViewState();
}

class _ThreeDeviceViewState extends State<ThreeDeviceView> {
  late final WebViewController _webController;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'FrameChannel',
        onMessageReceived: (msg) {
          widget.controller._handleFrameMessage(msg.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            await widget.controller._attach(_webController);
            _loaded = true;
            await _syncProps();
          },
        ),
      )
      ..loadFlutterAsset('assets/three_mockup.html');
  }

  Future<void> _syncProps() async {
    if (!_loaded) return;
    await widget.controller.setPhoneColor(widget.phoneColor);
    await widget.controller.setMode(widget.mode);
    await widget.controller.setModel(widget.model);
    await _syncBackground();
    await widget.controller.setScreenImageFile(widget.screenImagePath);
  }

  Future<void> _syncBackground() => widget.controller.setBackground(
        widget.bgFrom,
        widget.bgTo,
        widget.bgDirection,
      );

  @override
  void didUpdateWidget(covariant ThreeDeviceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phoneColor != widget.phoneColor) {
      widget.controller.setPhoneColor(widget.phoneColor);
    }
    if (oldWidget.model != widget.model) {
      widget.controller.setModel(widget.model);
    }
    if (oldWidget.mode != widget.mode) {
      widget.controller.setMode(widget.mode);
    }
    if (oldWidget.bgFrom != widget.bgFrom ||
        oldWidget.bgTo != widget.bgTo ||
        oldWidget.bgDirection != widget.bgDirection) {
      _syncBackground();
    }
    if (oldWidget.screenImagePath != widget.screenImagePath) {
      widget.controller.setScreenImageFile(widget.screenImagePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _webController);
  }
}
