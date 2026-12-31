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
  static const String _draftKey = 'promo_video_studio_draft_v1';

  final GlobalKey _previewBoundaryKey = GlobalKey();
  late final AnimationController _controller;
  late final TextEditingController _headlineController;
  late final TextEditingController _subheadlineController;

  PromoConfig _config = const PromoConfig();
  bool _isExporting = false;
  double _exportProgress = 0.0;
  String _exportStatus = '';

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _config.durationMs),
    )..repeat();

    _headlineController = TextEditingController(text: _config.headline);
    _subheadlineController = TextEditingController(text: _config.subheadline);
    _loadDraft();
  }

  Future<void> _loadDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_draftKey);
    if (raw == null || raw.isEmpty) return;

    try {
      final loaded = PromoConfig.fromJson(raw);
      if (!mounted) return;
      setState(() {
        _config = loaded;
        _headlineController.text = loaded.headline;
        _subheadlineController.text = loaded.subheadline;
      });
      _controller.duration = Duration(milliseconds: loaded.durationMs);
      _controller.repeat();
    } catch (_) {
      // Abaikan draft lama yang korup
    }
  }

  Future<void> _saveDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_draftKey, _config.toJson());
    } catch (_) {}
  }

  void _updateConfig(PromoConfig updated) {
    setState(() => _config = updated);
    _saveDraft();
  }

  Future<void> _pickScreenshot() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    _updateConfig(_config.copyWith(localImagePath: file.path));
  }

  void _replayAnimation() {
    _controller
      ..reset()
      ..repeat();
  }

  Future<void> _exportVideo() async {
    if (_isExporting) return;

    setState(() {
      _isExporting = true;
      _exportProgress = 0.0;
      _exportStatus = 'Menyiapkan render...';
    });

    StateSetter? dialogSetState;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) {
          dialogSetState = setDialogState;
          return AlertDialog(
            title: const Text('Export Video MP4'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: _exportProgress),
                const SizedBox(height: 12),
                Text(
                  '${(_exportProgress * 100).toStringAsFixed(0)}% — $_exportStatus',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          );
        },
      ),
    );

    try {
      final mp4Path = await VideoExportService.exportPromoVideo(
        boundaryKey: _previewBoundaryKey,
        controller: _controller,
        durationMs: _config.durationMs,
        fps: _config.fps,
        isLandscape: _config.aspectRatio == VideoAspectRatio.landscape16x9,
        onProgress: (progress, status) {
          if (!mounted) return;
          _exportProgress = progress;
          _exportStatus = status;
          dialogSetState?.call(() {});
        },
      );

      await Gal.putVideo(mp4Path);

      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _controller.repeat();

      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Berhasil!'),
          content: const Text('Video MP4 Full HD sudah disimpan ke Galeri HP.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup'),
            ),
            FilledButton.icon(
              onPressed: () => Share.shareXFiles([XFile(mp4Path)]),
              icon: const Icon(Icons.share),
              label: const Text('Share'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      _controller.repeat();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal export: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _pickColor({
    required String title,
    required Color current,
    required ValueChanged<Color> onSelected,
  }) async {
    Color temp = current;
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: temp,
            onColorChanged: (c) => temp = c,
            enableAlpha: false,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () {
              onSelected(temp);
              Navigator.pop(context);
            },
            child: const Text('Pilih'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _headlineController.dispose();
    _subheadlineController.dispose();
    super.dispose();
  }

  String _mockupLabel(MockupType type) => switch (type) {
        MockupType.iphonePro => 'iPhone 16 Pro',
        MockupType.galaxyUltra => 'Galaxy S25 Ultra',
        MockupType.pixelModern => 'Pixel / Android',
        MockupType.clayMatte => 'Clay Matte',
        MockupType.glassMinimal => 'Glass Minimal',
      };

  String _mockupAnimLabel(MockupAnimation anim) => switch (anim) {
        MockupAnimation.none => 'Diam',
        MockupAnimation.fade => 'Fade',
        MockupAnimation.slideUp => 'Slide Up',
        MockupAnimation.zoom => 'Zoom',
        MockupAnimation.floatIdle => 'Floating',
        MockupAnimation.tilt3d => '3D Tilt',
      };

  String _textAnimLabel(TextAnimation anim) => switch (anim) {
        TextAnimation.none => 'Diam',
        TextAnimation.fade => 'Fade',
        TextAnimation.slideUp => 'Slide Up',
        TextAnimation.pop => 'Pop',
        TextAnimation.typewriter => 'Typewriter',
      };

  String _bgDirLabel(BgDirection dir) => switch (dir) {
        BgDirection.diagonal => 'Diagonal',
        BgDirection.vertical => 'Vertikal',
        BgDirection.horizontal => 'Horizontal',
      };

  bool get _isLandscape =>
      _config.aspectRatio == VideoAspectRatio.landscape16x9;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Promo Video Studio'),
        actions: [
          IconButton(
            tooltip: 'Replay animasi',
            onPressed: _replayAnimation,
            icon: const Icon(Icons.replay),
          ),
          IconButton(
            tooltip: 'Export MP4',
            onPressed: _isExporting ? null : _exportVideo,
            icon: const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: Container(
              width: double.infinity,
              color: Colors.black87,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(16),
              child: AspectRatio(
                aspectRatio: _config.numericAspectRatio,
                child: RepaintBoundary(
                  key: _previewBoundaryKey,
                  child: _buildCanvas(),
                ),
              ),
            ),
          ),
          Expanded(
            flex: 6,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _headlineController,
                  decoration: const InputDecoration(
                    labelText: 'Headline',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => _updateConfig(_config.copyWith(headline: v)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _subheadlineController,
                  decoration: const InputDecoration(
                    labelText: 'Subheadline',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) =>
                      _updateConfig(_config.copyWith(subheadline: v)),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: _pickScreenshot,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(
                    _config.localImagePath == null
                        ? 'Pilih Screenshot dari Galeri'
                        : 'Ganti Screenshot',
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Text(
                      'Rasio:',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('9:16 (Vertikal)'),
                      selected: !_isLandscape,
                      onSelected: (_) => _updateConfig(
                        _config.copyWith(
                          aspectRatio: VideoAspectRatio.portrait9x16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('16:9 (Landscape)'),
                      selected: _isLandscape,
                      onSelected: (_) => _updateConfig(
                        _config.copyWith(
                          aspectRatio: VideoAspectRatio.landscape16x9,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'Mockup HP:',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: MockupType.values.map((type) {
                    return ChoiceChip(
                      label: Text(_mockupLabel(type)),
                      selected: _config.mockupType == type,
                      onSelected: (_) => _updateConfig(
                        _config.copyWith(mockupType: type),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<MockupAnimation>(
                  initialValue: _config.mockupAnimation,
                  decoration: const InputDecoration(
                    labelText: 'Animasi Device',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: MockupAnimation.values
                      .map((a) => DropdownMenuItem(
                            value: a,
                            child: Text(_mockupAnimLabel(a)),
                          ))
                      .toList(),
                  onChanged: (a) {
                    if (a != null) {
                      _updateConfig(_config.copyWith(mockupAnimation: a));
                      _replayAnimation();
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<TextAnimation>(
                  initialValue: _config.textAnimation,
                  decoration: const InputDecoration(
                    labelText: 'Animasi Teks',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: TextAnimation.values
                      .map((a) => DropdownMenuItem(
                            value: a,
                            child: Text(_textAnimLabel(a)),
                          ))
                      .toList(),
                  onChanged: (a) {
                    if (a != null) {
                      _updateConfig(_config.copyWith(textAnimation: a));
                      _replayAnimation();
                    }
                  },
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Background Gradasi'),
                  value: _config.bgType == BgType.gradient,
                  onChanged: (val) => _updateConfig(
                    _config.copyWith(
                      bgType: val ? BgType.gradient : BgType.solid,
                    ),
                  ),
                ),
                if (_config.bgType == BgType.gradient)
                  Wrap(
                    spacing: 6,
                    children: BgDirection.values.map((d) {
                      return ChoiceChip(
                        label: Text(_bgDirLabel(d)),
                        selected: _config.bgDirection == d,
                        onSelected: (_) => _updateConfig(
                          _config.copyWith(bgDirection: d),
                        ),
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _colorChip(
                      label: 'BG Awal',
                      color: _config.bgColor,
                      onTap: () => _pickColor(
                        title: 'Pilih BG Awal',
                        current: _config.bgColor,
                        onSelected: (c) => _updateConfig(
                          _config.copyWith(bgColor: c),
                        ),
                      ),
                    ),
                    if (_config.bgType == BgType.gradient)
                      _colorChip(
                        label: 'BG Akhir',
                        color: _config.bgColorEnd,
                        onTap: () => _pickColor(
                          title: 'Pilih BG Akhir',
                          current: _config.bgColorEnd,
                          onSelected: (c) => _updateConfig(
                            _config.copyWith(bgColorEnd: c),
                          ),
                        ),
                      ),
                    _colorChip(
                      label: 'Frame HP',
                      color: _config.deviceColor,
                      onTap: () => _pickColor(
                        title: 'Pilih Warna Frame HP',
                        current: _config.deviceColor,
                        onSelected: (c) => _updateConfig(
                          _config.copyWith(deviceColor: c),
                        ),
                      ),
                    ),
                    _colorChip(
                      label: 'Teks',
                      color: _config.textColor,
                      onTap: () => _pickColor(
                        title: 'Pilih Warna Teks',
                        current: _config.textColor,
                        onSelected: (c) => _updateConfig(
                          _config.copyWith(textColor: c),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      'Durasi: ${(_config.durationMs / 1000).toStringAsFixed(0)} dtk',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: (_config.durationMs / 1000).clamp(2, 60),
                        min: 2,
                        max: 60,
                        divisions: 58,
                        label: '${(_config.durationMs / 1000).round()} dtk',
                        onChanged: (sec) {
                          final newMs = sec.round() * 1000;
                          _updateConfig(_config.copyWith(durationMs: newMs));
                          _controller.duration = Duration(milliseconds: newMs);
                          _controller.repeat();
                        },
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('30fps'),
                      selected: _config.fps == 30,
                      onSelected: (_) =>
                          _updateConfig(_config.copyWith(fps: 30)),
                    ),
                    const SizedBox(width: 4),
                    ChoiceChip(
                      label: const Text('60fps'),
                      selected: _config.fps == 60,
                      onSelected: (_) =>
                          _updateConfig(_config.copyWith(fps: 60)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Tips: Untuk durasi 30–60 detik, disarankan pakai 30fps agar render lebih cepat dan hemat ruang penyimpanan sementara.',
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _colorChip({
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      avatar: CircleAvatar(backgroundColor: color, radius: 10),
      label: Text(label),
      onPressed: onTap,
    );
  }

  Widget _buildCanvas() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value;
            return Container(
              width: w,
              height: h,
              decoration: _config.backgroundDecoration,
              padding: EdgeInsets.symmetric(
                horizontal: w * 0.08,
                vertical: h * 0.05,
              ),
              child: Column(
                children: [
                  _buildAnimatedText(t, w),
                  SizedBox(height: h * 0.035),
                  Expanded(
                    child: Center(
                      child: _buildAnimatedDevice(t),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildAnimatedText(double t, double canvasWidth) {
    final textColor = _config.textColor;
    final headline = _config.headline;
    final subheadline = _config.subheadline;

    double opacity = 1.0;
    double offsetY = 0.0;
    double scale = 1.0;
    String shownHeadline = headline;

    final enterT = Curves.easeOutCubic.transform((t / 0.25).clamp(0.0, 1.0));

    switch (_config.textAnimation) {
      case TextAnimation.none:
        break;
      case TextAnimation.fade:
        opacity = enterT;
        break;
      case TextAnimation.slideUp:
        opacity = enterT;
        offsetY = (1 - enterT) * 16;
        break;
      case TextAnimation.pop:
        opacity = enterT;
        scale = 0.85 + (enterT * 0.15);
        break;
      case TextAnimation.typewriter:
        final chars =
            (headline.length * enterT).round().clamp(0, headline.length);
        shownHeadline = headline.substring(0, chars);
        break;
    }

    final headlineSize =
        (canvasWidth * (_isLandscape ? 0.048 : 0.072)).clamp(10.0, 72.0);
    final subheadlineSize = (headlineSize * 0.55).clamp(7.0, 36.0);

    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(0, offsetY),
        child: Transform.scale(
          scale: scale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                shownHeadline,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textColor,
                  fontSize: headlineSize,
                  height: 1.15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (subheadline.isNotEmpty) ...[
                SizedBox(height: headlineSize * 0.25),
                Text(
                  subheadline,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.85),
                    fontSize: subheadlineSize,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedDevice(double t) {
    final enterT = Curves.easeOutCubic.transform((t / 0.3).clamp(0.0, 1.0));
    double opacity = 1.0;
    double offsetY = 0.0;
    double scale = 1.0;
    double tiltY = 0.0;

    switch (_config.mockupAnimation) {
      case MockupAnimation.none:
        break;
      case MockupAnimation.fade:
        opacity = enterT;
        break;
      case MockupAnimation.slideUp:
        opacity = enterT;
        offsetY = (1 - enterT) * 32;
        break;
      case MockupAnimation.zoom:
        opacity = enterT;
        scale = 0.82 + (enterT * 0.18);
        break;
      case MockupAnimation.floatIdle:
        offsetY = math.sin(t * math.pi * 2) * 8;
        break;
      case MockupAnimation.tilt3d:
        tiltY = math.sin(t * math.pi * 2) * 0.18;
        break;
    }

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.001)
      ..rotateY(tiltY);

    return Opacity(
      opacity: opacity,
      child: Transform(
        alignment: Alignment.center,
        transform: matrix,
        child: Transform.translate(
          offset: Offset(0, offsetY),
          child: Transform.scale(
            scale: scale,
            child: _buildDeviceMockup(),
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceMockup() {
    final frameColor = _config.deviceColor;
    final hasImage = _config.localImagePath != null &&
        File(_config.localImagePath!).existsSync();

    final screenContent = hasImage
        ? Container(
            color: Colors.black,
            width: double.infinity,
            height: double.infinity,
            child: Image.file(
              File(_config.localImagePath!),
              fit: BoxFit.contain,
              alignment: Alignment.center,
            ),
          )
        : Container(
            color: Colors.grey.shade900,
            alignment: Alignment.center,
            child: const Icon(
              Icons.phone_android_rounded,
              color: Colors.white54,
              size: 32,
            ),
          );

    return AspectRatio(
      aspectRatio: 9 / 19.5,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pw = constraints.maxWidth;
          final ph = constraints.maxHeight;

          final (double borderFactor, double radiusFactor, bool showButtons) =
              switch (_config.mockupType) {
            MockupType.iphonePro => (0.042, 0.16, true),
            MockupType.galaxyUltra => (0.032, 0.055, true),
            MockupType.pixelModern => (0.038, 0.12, true),
            MockupType.clayMatte => (0.055, 0.15, false),
            MockupType.glassMinimal => (0.018, 0.13, false),
          };

          final borderWidth = pw * borderFactor;
          final outerRadius = pw * radiusFactor;
          final innerRadius = math.max(2.0, outerRadius - borderWidth);
          final isGlass = _config.mockupType == MockupType.glassMinimal;
          final btnWidth = pw * 0.018;

          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (showButtons) ...[
                Positioned(
                  left: -btnWidth,
                  top: ph * 0.18,
                  child: Container(
                    width: btnWidth,
                    height: ph * 0.06,
                    decoration: BoxDecoration(
                      color: frameColor.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(btnWidth),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: -btnWidth,
                  top: ph * 0.26,
                  child: Container(
                    width: btnWidth,
                    height: ph * 0.06,
                    decoration: BoxDecoration(
                      color: frameColor.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.horizontal(
                        left: Radius.circular(btnWidth),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -btnWidth,
                  top: ph * 0.22,
                  child: Container(
                    width: btnWidth,
                    height: ph * 0.09,
                    decoration: BoxDecoration(
                      color: frameColor.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.horizontal(
                        right: Radius.circular(btnWidth),
                      ),
                    ),
                  ),
                ),
              ],
              Container(
                padding: EdgeInsets.all(borderWidth),
                decoration: BoxDecoration(
                  color:
                      isGlass ? frameColor.withValues(alpha: 0.45) : frameColor,
                  borderRadius: BorderRadius.circular(outerRadius),
                  border: isGlass
                      ? Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                          width: math.max(0.8, pw * 0.008),
                        )
                      : null,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: pw * 0.16,
                      offset: Offset(0, pw * 0.08),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(innerRadius),
                  child: Stack(
                    children: [
                      screenContent,
                      if (_config.mockupType == MockupType.iphonePro)
                        Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            margin: EdgeInsets.only(top: ph * 0.02),
                            width: pw * 0.30,
                            height: ph * 0.032,
                            decoration: BoxDecoration(
                              color: Colors.black,
                              borderRadius: BorderRadius.circular(pw * 0.05),
                            ),
                          ),
                        ),
                      if (_config.mockupType == MockupType.galaxyUltra ||
                          _config.mockupType == MockupType.pixelModern)
                        Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            margin: EdgeInsets.only(top: ph * 0.018),
                            width: pw * 0.045,
                            height: pw * 0.045,
                            decoration: const BoxDecoration(
                              color: Colors.black,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
