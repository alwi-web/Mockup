import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/promo_config.dart';
import '../services/video_export_service.dart';

class PromoEditorScreen extends StatefulWidget {
  const PromoEditorScreen({super.key});

  @override
  State<PromoEditorScreen> createState() => _PromoEditorScreenState();
}

class _PromoEditorScreenState extends State<PromoEditorScreen>
    with SingleTickerProviderStateMixin {
  static const _draftKey = 'promo_video_studio_draft_v1';

  PromoConfig _config = const PromoConfig();
  late final AnimationController _controller;
  final GlobalKey _canvasKey = GlobalKey();
  final _headlineCtrl = TextEditingController();
  final _subCtrl = TextEditingController();
  bool _isSaving = false;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _headlineCtrl.text = _config.headline;
    _subCtrl.text = _config.subheadline;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _config.durationMs),
    )..repeat();
    _loadLocalDraft();
  }

  @override
  void dispose() {
    _controller.dispose();
    _headlineCtrl.dispose();
    _subCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLocalDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey);
    if (raw == null) return;

    try {
      final loaded = PromoConfig.fromJson(raw);
      String? validImagePath = loaded.localImagePath;
      if (validImagePath != null && !await File(validImagePath).exists()) {
        validImagePath = null;
      }
      if (!mounted) return;
      setState(() {
        _config = loaded.copyWith(localImagePath: validImagePath);
        _headlineCtrl.text = _config.headline;
        _subCtrl.text = _config.subheadline;
        _controller.duration = Duration(milliseconds: _config.durationMs);
        _controller.repeat();
      });
    } catch (_) {
      // Abaikan jika format draft lama tidak valid
    }
  }

  Future<void> _saveLocalDraft() async {
    setState(() => _isSaving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_draftKey, _config.toJson());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Draft tersimpan di HP!')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _pickScreenshot() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    setState(() => _config = _config.copyWith(localImagePath: file.path));
  }

  Future<void> _exportVideo() async {
    if (_isExporting) return;
    setState(() => _isExporting = true);

    final progressNotifier = ValueNotifier<double>(0);
    final statusNotifier = ValueNotifier<String>('Menyiapkan render...');
    final (targetW, targetH) = _config.targetResolution;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: Text('Export MP4 (${targetW}x$targetH)'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: progressNotifier,
              builder: (_, val, __) => LinearProgressIndicator(value: val),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<String>(
              valueListenable: statusNotifier,
              builder: (_, text, __) =>
                  Text(text, style: const TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
    );

    try {
      final mp4Path = await VideoExportService.exportCanvasToMp4(
        canvasKey: _canvasKey,
        controller: _controller,
        durationMs: _config.durationMs,
        fps: _config.fps,
        targetWidth: targetW,
        targetHeight: targetH,
        onProgress: (p, msg) {
          progressNotifier.value = p;
          statusNotifier.value = msg;
        },
      );

      if (!mounted) return;
      Navigator.of(context).pop();

      await Gal.putVideo(mp4Path);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('MP4 ${targetW}x$targetH tersimpan di Galeri!'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => Share.shareXFiles([XFile(mp4Path)]),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal export: $e')),
        );
      }
    } finally {
      progressNotifier.dispose();
      statusNotifier.dispose();
      if (mounted) setState(() => _isExporting = false);
    }
  }

  void _pickColor(String title, Color current, ValueChanged<Color> onPick) {
    Color temp = current;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: current,
            onColorChanged: (c) => temp = c,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              onPick(temp);
              Navigator.pop(context);
            },
            child: const Text('Pilih'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Promo Video Studio'),
        actions: [
          IconButton(
            onPressed: () => _controller.forward(from: 0),
            tooltip: 'Replay Animasi',
            icon: const Icon(Icons.replay_rounded),
          ),
          IconButton(
            onPressed: _isSaving ? null : _saveLocalDraft,
            tooltip: 'Simpan Draft di HP',
            icon: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
          ),
          IconButton(
            onPressed: _isExporting ? null : _exportVideo,
            tooltip: 'Export MP4',
            icon: const Icon(Icons.file_download_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: AspectRatio(
                  aspectRatio: _config.numericAspectRatio,
                  child: RepaintBoundary(
                    key: _canvasKey,
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (_, __) => _buildCanvas(_controller.value),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            height: MediaQuery.of(context).size.height * 0.44,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _headlineCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Headline',
                            isDense: true,
                          ),
                          onChanged: (v) => setState(
                            () => _config = _config.copyWith(headline: v),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _pickScreenshot,
                        icon: const Icon(Icons.image_outlined, size: 18),
                        label: const Text('Screenshot'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _subCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Subheadline',
                      isDense: true,
                    ),
                    onChanged: (v) => setState(
                      () => _config = _config.copyWith(subheadline: v),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SegmentedButton<VideoAspectRatio>(
                        segments: const [
                          ButtonSegment(
                            value: VideoAspectRatio.portrait9x16,
                            icon: Icon(Icons.stay_current_portrait, size: 16),
                            label: Text('9:16'),
                          ),
                          ButtonSegment(
                            value: VideoAspectRatio.landscape16x9,
                            icon: Icon(Icons.stay_current_landscape, size: 16),
                            label: Text('16:9'),
                          ),
                        ],
                        selected: {_config.aspectRatio},
                        onSelectionChanged: (sel) => setState(
                          () => _config = _config.copyWith(aspectRatio: sel.first),
                        ),
                      ),
                      DropdownMenu<MockupType>(
                        initialSelection: _config.mockupType,
                        label: const Text('Mockup Device'),
                        dropdownMenuEntries: const [
                          DropdownMenuEntry(
                            value: MockupType.iphonePro,
                            label: 'HP: iPhone Pro',
                          ),
                          DropdownMenuEntry(
                            value: MockupType.androidModern,
                            label: 'HP: Android',
                          ),
                          DropdownMenuEntry(
                            value: MockupType.minimal,
                            label: 'HP: Minimal',
                          ),
                          DropdownMenuEntry(
                            value: MockupType.macbookPro,
                            label: 'Desktop: MacBook Pro',
                          ),
                          DropdownMenuEntry(
                            value: MockupType.desktopBrowser,
                            label: 'Desktop: Browser Window',
                          ),
                        ],
                        onSelected: (v) {
                          if (v != null) {
                            setState(() {
                              final autoRatio = (v == MockupType.macbookPro ||
                                      v == MockupType.desktopBrowser)
                                  ? VideoAspectRatio.landscape16x9
                                  : VideoAspectRatio.portrait9x16;
                              _config = _config.copyWith(
                                mockupType: v,
                                aspectRatio: autoRatio,
                              );
                            });
                          }
                        },
                      ),
                      DropdownMenu<MockupAnimation>(
                        initialSelection: _config.mockupAnimation,
                        label: const Text('Animasi Device'),
                        dropdownMenuEntries: const [
                          DropdownMenuEntry(value: MockupAnimation.none, label: 'Diam'),
                          DropdownMenuEntry(value: MockupAnimation.fade, label: 'Fade'),
                          DropdownMenuEntry(value: MockupAnimation.slideUp, label: 'Slide Up'),
                          DropdownMenuEntry(value: MockupAnimation.zoom, label: 'Zoom'),
                          DropdownMenuEntry(value: MockupAnimation.floatIdle, label: 'Floating'),
                          DropdownMenuEntry(value: MockupAnimation.tilt3d, label: '3D Tilt'),
                        ],
                        onSelected: (v) {
                          if (v != null) {
                            setState(() => _config = _config.copyWith(mockupAnimation: v));
                            _controller.repeat();
                          }
                        },
                      ),
                      DropdownMenu<TextAnimation>(
                        initialSelection: _config.textAnimation,
                        label: const Text('Animasi Teks'),
                        dropdownMenuEntries: const [
                          DropdownMenuEntry(value: TextAnimation.none, label: 'Diam'),
                          DropdownMenuEntry(value: TextAnimation.fade, label: 'Fade'),
                          DropdownMenuEntry(value: TextAnimation.slideUp, label: 'Slide Up'),
                          DropdownMenuEntry(value: TextAnimation.pop, label: 'Pop'),
                          DropdownMenuEntry(value: TextAnimation.typewriter, label: 'Typewriter'),
                        ],
                        onSelected: (v) {
                          if (v != null) {
                            setState(() => _config = _config.copyWith(textAnimation: v));
                            _controller.repeat();
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Text(
                        'Durasi: ${(_config.durationMs / 1000).toStringAsFixed(0)} dtk',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Expanded(
                        child: Slider(
                          value: (_config.durationMs / 1000).clamp(2, 10),
                          min: 2,
                          max: 10,
                          divisions: 8,
                          label: '${(_config.durationMs / 1000).round()} dtk',
                          onChanged: (sec) {
                            final newMs = sec.round() * 1000;
                            setState(() => _config = _config.copyWith(durationMs: newMs));
                            _controller.duration = Duration(milliseconds: newMs);
                            _controller.repeat();
                          },
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('30fps'),
                        selected: _config.fps == 30,
                        onSelected: (_) =>
                            setState(() => _config = _config.copyWith(fps: 30)),
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        label: const Text('60fps'),
                        selected: _config.fps == 60,
                        onSelected: (_) =>
                            setState(() => _config = _config.copyWith(fps: 60)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SegmentedButton<BgType>(
                        segments: const [
                          ButtonSegment(value: BgType.solid, label: Text('Solid')),
                          ButtonSegment(value: BgType.gradient, label: Text('Gradasi')),
                        ],
                        selected: {_config.bgType},
                        onSelectionChanged: (sel) => setState(
                          () => _config = _config.copyWith(bgType: sel.first),
                        ),
                      ),
                      if (_config.bgType == BgType.gradient)
                        DropdownMenu<BgDirection>(
                          initialSelection: _config.bgDirection,
                          label: const Text('Arah'),
                          dropdownMenuEntries: const [
                            DropdownMenuEntry(value: BgDirection.diagonal, label: 'Diagonal'),
                            DropdownMenuEntry(value: BgDirection.vertical, label: 'Vertikal'),
                            DropdownMenuEntry(value: BgDirection.horizontal, label: 'Horizontal'),
                          ],
                          onSelected: (v) {
                            if (v != null) {
                              setState(
                                () => _config = _config.copyWith(bgDirection: v),
                              );
                            }
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _ColorChip(
                        label: _config.bgType == BgType.gradient ? 'BG Awal' : 'Background',
                        color: _config.bgColor,
                        onTap: () => _pickColor(
                          'Warna Background Utama',
                          _config.bgColor,
                          (c) => setState(() => _config = _config.copyWith(bgColor: c)),
                        ),
                      ),
                      if (_config.bgType == BgType.gradient)
                        _ColorChip(
                          label: 'BG Akhir',
                          color: _config.bgColorEnd,
                          onTap: () => _pickColor(
                            'Warna Gradasi Akhir',
                            _config.bgColorEnd,
                            (c) => setState(() => _config = _config.copyWith(bgColorEnd: c)),
                          ),
                        ),
                      _ColorChip(
                        label: 'Warna Device',
                        color: _config.deviceColor,
                        onTap: () => _pickColor(
                          'Warna Frame Device',
                          _config.deviceColor,
                          (c) => setState(() => _config = _config.copyWith(deviceColor: c)),
                        ),
                      ),
                      _ColorChip(
                        label: 'Warna Teks',
                        color: _config.textColor,
                        onTap: () => _pickColor(
                          'Warna Teks',
                          _config.textColor,
                          (c) => setState(() => _config = _config.copyWith(textColor: c)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvas(double t) {
    final enterT = Curves.easeOutCubic.transform((t / 0.35).clamp(0.0, 1.0));
    final textT = Curves.easeOutBack.transform(((t - 0.1) / 0.35).clamp(0.0, 1.0));
    final isLandscape = _config.aspectRatio == VideoAspectRatio.landscape16x9;

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: _config.backgroundDecoration,
        padding: EdgeInsets.symmetric(
          horizontal: isLandscape ? 20 : 18,
          vertical: isLandscape ? 14 : 24,
        ),
        child: Column(
          children: [
            _buildAnimatedText(textT, t, compact: isLandscape),
            SizedBox(height: isLandscape ? 10 : 18),
            Expanded(
              child: Center(child: _buildAnimatedDevice(enterT, t)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnimatedText(double textT, double rawT, {bool compact = false}) {
    final clampedOpacity = textT.clamp(0.0, 1.0);
    String displayHeadline = _config.headline;

    if (_config.textAnimation == TextAnimation.typewriter) {
      final progress = (rawT / 0.45).clamp(0.0, 1.0);
      final count = (displayHeadline.length * progress).floor();
      displayHeadline = displayHeadline.substring(0, count);
    }

    final textBlock = Column(
      children: [
        Text(
          displayHeadline,
          textAlign: TextAlign.center,
          maxLines: compact ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: _config.textColor,
            fontSize: compact ? 14 : 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          _config.subheadline,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: _config.textColor.withValues(alpha: 0.8),
            fontSize: compact ? 9 : 10,
          ),
        ),
      ],
    );

    return switch (_config.textAnimation) {
      TextAnimation.none || TextAnimation.typewriter => textBlock,
      TextAnimation.fade => Opacity(opacity: clampedOpacity, child: textBlock),
      TextAnimation.slideUp => Opacity(
          opacity: clampedOpacity,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - clampedOpacity)),
            child: textBlock,
          ),
        ),
      TextAnimation.pop => Transform.scale(scale: 0.6 + 0.4 * textT, child: textBlock),
    };
  }

  Widget _buildAnimatedDevice(double enterT, double rawT) {
    final frame = switch (_config.mockupType) {
      MockupType.macbookPro => _buildMacbookFrame(),
      MockupType.desktopBrowser => _buildDesktopBrowserFrame(),
      _ => _buildPhoneFrame(),
    };

    return switch (_config.mockupAnimation) {
      MockupAnimation.none => frame,
      MockupAnimation.fade => Opacity(opacity: enterT, child: frame),
      MockupAnimation.slideUp => Opacity(
          opacity: enterT,
          child: Transform.translate(
            offset: Offset(0, 36 * (1 - enterT)),
            child: frame,
          ),
        ),
      MockupAnimation.zoom => Transform.scale(scale: 0.72 + 0.28 * enterT, child: frame),
      MockupAnimation.floatIdle => Transform.translate(
          offset: Offset(0, math.sin(rawT * 2 * math.pi) * 7),
          child: frame,
        ),
      MockupAnimation.tilt3d => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0015)
            ..rotateY(math.sin(rawT * 2 * math.pi) * (_config.isDesktopMockup ? 0.18 : 0.28))
            ..rotateX(0.06),
          child: frame,
        ),
    };
  }

  Widget _buildScreenshotContent({required bool isDesktop}) {
    if (_config.localImagePath != null) {
      return Image.file(
        File(_config.localImagePath!),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
      );
    }

    return Container(
      color: Colors.white.withValues(alpha: 0.08),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isDesktop ? Icons.laptop_mac_rounded : Icons.phone_android_rounded,
            color: Colors.white54,
            size: 32,
          ),
          const SizedBox(height: 4),
          Text(
            isDesktop ? 'Upload Screenshot Web/Desktop' : 'Upload Screenshot HP',
            style: const TextStyle(color: Colors.white54, fontSize: 9),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneFrame() {
    final radius = switch (_config.mockupType) {
      MockupType.iphonePro => 26.0,
      MockupType.androidModern => 16.0,
      _ => 10.0,
    };

    return AspectRatio(
      aspectRatio: 9 / 19.5,
      child: Container(
        padding: EdgeInsets.all(_config.mockupType == MockupType.minimal ? 3 : 7),
        decoration: BoxDecoration(
          color: _config.deviceColor,
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(radius - 5),
              child: _buildScreenshotContent(isDesktop: false),
            ),
            if (_config.mockupType == MockupType.iphonePro)
              Align(
                alignment: Alignment.topCenter,
                child: Container(
                  margin: const EdgeInsets.only(top: 6),
                  width: 38,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMacbookFrame() {
    return AspectRatio(
      aspectRatio: 16 / 10.4,
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: _config.deviceColor,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.15),
                    width: 0.8,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: _buildScreenshotContent(isDesktop: true),
                    ),
                    Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        width: 24,
                        height: 5,
                        decoration: const BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.vertical(
                            bottom: Radius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: Color.lerp(_config.deviceColor, Colors.white, 0.22),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(2),
                bottom: Radius.circular(8),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Center(
              child: Container(
                width: 34,
                height: 3,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopBrowserFrame() {
    return AspectRatio(
      aspectRatio: 16 / 10,
      child: Container(
        decoration: BoxDecoration(
          color: _config.deviceColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Column(
            children: [
              Container(
                height: 16,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                color: _config.deviceColor,
                child: Row(
                  children: [
                    const _TrafficDot(Color(0xFFFF5F56)),
                    const SizedBox(width: 4),
                    const _TrafficDot(Color(0xFFFFBD2E)),
                    const SizedBox(width: 4),
                    const _TrafficDot(Color(0xFF27C93F)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildScreenshotContent(isDesktop: true)),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrafficDot extends StatelessWidget {
  final Color color;
  const _TrafficDot(this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5,
      height: 5,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _ColorChip extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ColorChip({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).dividerColor),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(radius: 9, backgroundColor: color),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
