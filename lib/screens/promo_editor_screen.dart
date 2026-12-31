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
        MockupType.iphonePro => 'iPhone Pro',
        MockupType.androidModern => 'Android Modern',
        MockupType.minimal => 'Minimal',
        MockupType.macbookPro => 'MacBook Pro',
        MockupType.desktopBrowser => 'Browser Desktop',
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
          // Area Live Preview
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

          // Area Kontrol Editor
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
                      label: const Text('9:16 (HP)'),
                      selected: !_isLandscape,
                      onSelected: (_) => _updateConfig(
                        _config.copyWith(
                          aspectRatio: VideoAspectRatio.portrait9x16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('16:9 (Desktop)'),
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
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: MockupType.values.map((type) {
                    return ChoiceChip(
                      label: Text(_mockupLabel(type)),
                      selected: _config.mockupType == type,
                      onSelected: (_) {
                        final autoDesktop = type == MockupType.macbookPro ||
                            type == MockupType.desktopBrowser;
                        _updateConfig(
                          _config.copyWith(
                            mockupType: type,
                            aspectRatio: autoDesktop
                                ? VideoAspectRatio.landscape16x9
                                : VideoAspectRatio.portrait9x16,
                          ),
                        );
                      },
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
                      label: 'Frame Device',
                      color: _config.deviceColor,
                      onTap: () => _pickColor(
                        title: 'Pilih Warna Frame',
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
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return Container(
          decoration: _config.backgroundDecoration,
          padding: EdgeInsets.symmetric(
            horizontal: _isLandscape ? 28 : 20,
            vertical: _isLandscape ? 20 : 28,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _buildAnimatedText(t),
              const SizedBox(height: 16),
              Expanded(child: Center(child: _buildAnimatedDevice(t))),
            ],
          ),
        );
      },
    );
  }

  Widget _buildAnimatedText(double t) {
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
        offsetY = (1 - enterT) * 20;
        break;
      case TextAnimation.pop:
        opacity = enterT;
        scale = 0.8 + (enterT * 0.2);
        break;
      case TextAnimation.typewriter:
        final chars =
            (headline.length * enterT).round().clamp(0, headline.length);
        shownHeadline = headline.substring(0, chars);
        break;
    }

    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(0, offsetY),
        child: Transform.scale(
          scale: scale,
          child: Column(
            children: [
              Text(
                shownHeadline,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor,
                  fontSize: _isLandscape ? 22 : 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (subheadline.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subheadline,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.85),
                    fontSize: _isLandscape ? 13 : 12,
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
    final screenContent = _config.localImagePath != null &&
            File(_config.localImagePath!).existsSync()
        ? Image.file(
            File(_config.localImagePath!),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          )
        : Container(
            color: Colors.grey.shade900,
            alignment: Alignment.center,
            child: const Icon(
              Icons.image_outlined,
              color: Colors.white54,
              size: 40,
            ),
          );

    if (_config.mockupType == MockupType.macbookPro) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: frameColor,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(10),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(
                    children: [
                      screenContent,
                      Align(
                        alignment: Alignment.topCenter,
                        child: Container(
                          width: 34,
                          height: 6,
                          decoration: BoxDecoration(
                            color: frameColor,
                            borderRadius: const BorderRadius.vertical(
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
          ),
          Container(
            height: 8,
            width: 240,
            decoration: BoxDecoration(
              color: frameColor.withValues(alpha: 0.9),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(6),
              ),
            ),
          ),
        ],
      );
    }

    if (_config.mockupType == MockupType.desktopBrowser) {
      return AspectRatio(
        aspectRatio: 16 / 10,
        child: Container(
          decoration: BoxDecoration(
            color: frameColor,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  children: [
                    CircleAvatar(radius: 4, backgroundColor: Colors.redAccent),
                    SizedBox(width: 5),
                    CircleAvatar(radius: 4, backgroundColor: Colors.amber),
                    SizedBox(width: 5),
                    CircleAvatar(radius: 4, backgroundColor: Colors.green),
                  ],
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(10),
                  ),
                  child: screenContent,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final double borderWidth = _config.mockupType == MockupType.minimal ? 3 : 6;
    final double radius =
        _config.mockupType == MockupType.androidModern ? 18 : 26;

    return AspectRatio(
      aspectRatio: 9 / 19.5,
      child: Container(
        padding: EdgeInsets.all(borderWidth),
        decoration: BoxDecoration(
          color: frameColor,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius - borderWidth),
          child: Stack(
            children: [
              screenContent,
              if (_config.mockupType == MockupType.iphonePro)
                Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    margin: const EdgeInsets.only(top: 6),
                    width: 44,
                    height: 11,
                    decoration: BoxDecoration(
                      color: frameColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
