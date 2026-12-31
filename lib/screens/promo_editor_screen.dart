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
  static const String _draftKey = 'promo_video_studio_draft_v2';

  final GlobalKey _previewBoundaryKey = GlobalKey();
  late final AnimationController _controller;
  late final TextEditingController _headlineController;
  late final TextEditingController _subheadlineController;

  PromoConfig _config = const PromoConfig();
  int _selectedSceneIndex = 0;
  bool _playAllScenes = true;
  bool _isExporting = false;
  double _exportProgress = 0.0;
  String _exportStatus = '';

  PromoScene get _activeScene =>
      _config.scenes[_selectedSceneIndex.clamp(0, _config.scenes.length - 1)];

  bool get _isLandscape =>
      _config.aspectRatio == VideoAspectRatio.landscape16x9;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _config.durationMs),
    )..repeat();

    _headlineController = TextEditingController(text: _activeScene.headline);
    _subheadlineController =
        TextEditingController(text: _activeScene.subheadline);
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
        _selectedSceneIndex = 0;
        _syncSceneControllers();
      });
      _syncControllerDuration();
    } catch (_) {}
  }

  Future<void> _saveDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_draftKey, _config.toJson());
    } catch (_) {}
  }

  void _syncSceneControllers() {
    _headlineController.text = _activeScene.headline;
    _subheadlineController.text = _activeScene.subheadline;
  }

  void _syncControllerDuration() {
    final ms = _playAllScenes
        ? _config.durationMs
        : (_activeScene.durationSec * 1000);
    _controller.duration = Duration(milliseconds: ms.clamp(1000, 60000));
    if (!_isExporting) {
      _controller.repeat();
    }
  }

  void _updateConfig(PromoConfig updated, {bool updateDuration = false}) {
    setState(() => _config = updated);
    if (updateDuration) {
      _syncControllerDuration();
    }
    _saveDraft();
  }

  void _updateActiveScene(PromoScene updatedScene,
      {bool updateDuration = false}) {
    final list = List<PromoScene>.from(_config.scenes);
    list[_selectedSceneIndex] = updatedScene;
    _updateConfig(_config.copyWith(scenes: list),
        updateDuration: updateDuration);
  }

  void _selectScene(int index) {
    setState(() {
      _selectedSceneIndex = index.clamp(0, _config.scenes.length - 1);
      _syncSceneControllers();
    });
    if (!_playAllScenes) {
      _syncControllerDuration();
      _controller.forward(from: 0);
    }
  }

  void _addScene() {
    if (_config.totalDurationSec >= 58) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Total durasi maksimal 60 detik per video.'),
        ),
      );
      return;
    }
    final newIndex = _config.scenes.length + 1;
    final remaining = (60 - _config.totalDurationSec).clamp(2, 5);
    final newScene = PromoScene(
      id: 'scene_${DateTime.now().millisecondsSinceEpoch}',
      headline: 'Fitur Unggulan $newIndex',
      subheadline: 'Jelaskan keunggulan aplikasi di layar ini',
      durationSec: remaining,
    );
    final list = [..._config.scenes, newScene];
    setState(() {
      _config = _config.copyWith(scenes: list);
      _selectedSceneIndex = list.length - 1;
      _syncSceneControllers();
    });
    _syncControllerDuration();
    _saveDraft();
  }

  void _duplicateScene() {
    if (_config.totalDurationSec >= 58) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Total durasi maksimal 60 detik per video.'),
        ),
      );
      return;
    }
    final src = _activeScene;
    final remaining = (60 - _config.totalDurationSec).clamp(2, src.durationSec);
    final copy = src.copyWith(
      id: 'scene_${DateTime.now().millisecondsSinceEpoch}',
      headline: '${src.headline} (Salinan)',
      durationSec: remaining,
    );
    final list = List<PromoScene>.from(_config.scenes);
    list.insert(_selectedSceneIndex + 1, copy);
    setState(() {
      _config = _config.copyWith(scenes: list);
      _selectedSceneIndex += 1;
      _syncSceneControllers();
    });
    _syncControllerDuration();
    _saveDraft();
  }

  void _deleteScene(int index) {
    if (_config.scenes.length <= 1) return;
    final list = List<PromoScene>.from(_config.scenes)..removeAt(index);
    setState(() {
      _config = _config.copyWith(scenes: list);
      _selectedSceneIndex = _selectedSceneIndex.clamp(0, list.length - 1);
      _syncSceneControllers();
    });
    _syncControllerDuration();
    _saveDraft();
  }

  Future<void> _pickScreenshot() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    _updateActiveScene(_activeScene.copyWith(localImagePath: file.path));
  }

  void _replayAnimation() {
    _controller
      ..reset()
      ..repeat();
  }

  Future<void> _exportVideo() async {
    if (_isExporting) return;

    final prevPlayAll = _playAllScenes;
    setState(() {
      _isExporting = true;
      _playAllScenes = true;
      _exportProgress = 0.0;
      _exportStatus = 'Menyiapkan render ${_config.scenes.length} scene...';
    });
    _controller.duration = Duration(milliseconds: _config.durationMs);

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
        isLandscape: _isLandscape,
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
      setState(() => _playAllScenes = prevPlayAll);
      _syncControllerDuration();

      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Berhasil!'),
          content: Text(
            'Video MP4 Full HD (${_config.scenes.length} scene, ${_config.totalDurationSec} dtk) sudah tersimpan di Galeri HP.',
          ),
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
      setState(() => _playAllScenes = prevPlayAll);
      _syncControllerDuration();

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

  (int index, PromoScene scene, double localT) _resolveSceneAt(double globalT) {
    if (!_playAllScenes || _config.scenes.length == 1) {
      return (_selectedSceneIndex, _activeScene, globalT);
    }

    final totalSec = _config.totalDurationSec.toDouble();
    double targetSec = globalT * totalSec;
    double elapsed = 0;

    for (int i = 0; i < _config.scenes.length; i++) {
      final scene = _config.scenes[i];
      final dur = scene.durationSec.toDouble();
      if (targetSec <= elapsed + dur || i == _config.scenes.length - 1) {
        final localT = ((targetSec - elapsed) / dur).clamp(0.0, 1.0);
        return (i, scene, localT);
      }
      elapsed += dur;
    }
    return (0, _config.scenes.first, globalT);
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

  String _layoutLabel(SceneLayout layout) => switch (layout) {
        SceneLayout.autoAlternate => 'Auto Kiri/Kanan',
        SceneLayout.textLeft => 'Teks Kiri',
        SceneLayout.textRight => 'Teks Kanan',
        SceneLayout.textTop => 'Teks Atas',
      };

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Promo Video Studio'),
          actions: [
            IconButton(
              tooltip: 'Replay animasi',
              onPressed: _replayAnimation,
              icon: const Icon(Icons.replay_rounded),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                onPressed: _isExporting ? null : _exportVideo,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Export'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            // Area Preview Canvas
            Expanded(
              flex: _isLandscape ? 4 : 5,
              child: Container(
                width: double.infinity,
                color: Colors.black,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: AspectRatio(
                  aspectRatio: _config.numericAspectRatio,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: RepaintBoundary(
                      key: _previewBoundaryKey,
                      child: _buildCanvas(),
                    ),
                  ),
                ),
              ),
            ),

            // Bar Timeline Multi-Scene
            _buildSceneTimeline(),

            // Tab Menu Kontrol yang Rapi
            const Material(
              child: TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.movie_edit, size: 18), text: 'Scene'),
                  Tab(icon: Icon(Icons.phone_android, size: 18), text: 'Mockup'),
                  Tab(icon: Icon(Icons.palette_outlined, size: 18), text: 'Gaya'),
                  Tab(icon: Icon(Icons.tune_rounded, size: 18), text: 'Export'),
                ],
              ),
            ),

            Expanded(
              flex: 6,
              child: TabBarView(
                children: [
                  _buildSceneTab(),
                  _buildMockupTab(),
                  _buildStyleTab(),
                  _buildExportTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSceneTimeline() {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: 0.25),
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton.filledTonal(
            tooltip: _playAllScenes
                ? 'Mode: Putar Semua Scene'
                : 'Mode: Fokus Scene Aktif',
            onPressed: () {
              setState(() => _playAllScenes = !_playAllScenes);
              _syncControllerDuration();
            },
            icon: Icon(
              _playAllScenes ? Icons.playlist_play_rounded : Icons.looks_one_rounded,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _config.scenes.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                if (index == _config.scenes.length) {
                  return ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Tambah'),
                    onPressed: _addScene,
                  );
                }

                final scene = _config.scenes[index];
                final selected = index == _selectedSceneIndex;
                final hasImg = scene.localImagePath != null &&
                    File(scene.localImagePath!).existsSync();

                return InkWell(
                  onTap: () => _selectScene(index),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: selected
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).dividerColor.withValues(alpha: 0.4),
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: SizedBox(
                            width: 24,
                            height: 36,
                            child: hasImg
                                ? Image.file(
                                    File(scene.localImagePath!),
                                    fit: BoxFit.cover,
                                  )
                                : Container(
                                    color: Colors.grey.shade800,
                                    child: const Icon(
                                      Icons.image_outlined,
                                      size: 14,
                                      color: Colors.white54,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Scene ${index + 1}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${scene.durationSec} dtk',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSceneTab() {
    final scene = _activeScene;
    final maxForThisScene =
        (60 - (_config.totalDurationSec - scene.durationSec)).clamp(2, 30);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Edit Scene ${_selectedSceneIndex + 1} dari ${_config.scenes.length}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
            ),
            IconButton(
              tooltip: 'Duplikat scene',
              onPressed: _duplicateScene,
              icon: const Icon(Icons.copy_rounded, size: 20),
            ),
            if (_config.scenes.length > 1)
              IconButton(
                tooltip: 'Hapus scene',
                onPressed: () => _deleteScene(_selectedSceneIndex),
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: _pickScreenshot,
          icon: const Icon(Icons.photo_library_outlined),
          label: Text(
            scene.localImagePath == null
                ? 'Pilih Screenshot Scene ${_selectedSceneIndex + 1}'
                : 'Ganti Screenshot Scene ${_selectedSceneIndex + 1}',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _headlineController,
          decoration: const InputDecoration(
            labelText: 'Headline Scene',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => _updateActiveScene(scene.copyWith(headline: v)),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _subheadlineController,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Subheadline Scene',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => _updateActiveScene(scene.copyWith(subheadline: v)),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              'Durasi Scene: ${scene.durationSec} dtk',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const Spacer(),
            Text(
              'Total: ${_config.totalDurationSec}/60 dtk',
              style: TextStyle(fontSize: 12, color: Colors.grey[500]),
            ),
          ],
        ),
        Slider(
          value: scene.durationSec.toDouble().clamp(2, maxForThisScene.toDouble()),
          min: 2,
          max: maxForThisScene.toDouble(),
          divisions: math.max(1, maxForThisScene - 2),
          label: '${scene.durationSec} dtk',
          onChanged: (sec) {
            _updateActiveScene(
              scene.copyWith(durationSec: sec.round()),
              updateDuration: true,
            );
          },
        ),
      ],
    );
  }

  Widget _buildMockupTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Posisi Teks & HP',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: SceneLayout.values.map((layout) {
            return ChoiceChip(
              label: Text(_layoutLabel(layout)),
              selected: _config.sceneLayout == layout,
              onSelected: (_) =>
                  _updateConfig(_config.copyWith(sceneLayout: layout)),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        const Text(
          'Model Mockup HP',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: MockupType.values.map((type) {
            return ChoiceChip(
              label: Text(_mockupLabel(type)),
              selected: _config.mockupType == type,
              onSelected: (_) =>
                  _updateConfig(_config.copyWith(mockupType: type)),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<MockupAnimation>(
          initialValue: _config.mockupAnimation,
          decoration: const InputDecoration(
            labelText: 'Animasi HP',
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
        const SizedBox(height: 12),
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
      ],
    );
  }

  Widget _buildStyleTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Background Gradasi'),
          value: _config.bgType == BgType.gradient,
          onChanged: (val) => _updateConfig(
            _config.copyWith(bgType: val ? BgType.gradient : BgType.solid),
          ),
        ),
        if (_config.bgType == BgType.gradient) ...[
          Wrap(
            spacing: 8,
            children: BgDirection.values.map((d) {
              return ChoiceChip(
                label: Text(_bgDirLabel(d)),
                selected: _config.bgDirection == d,
                onSelected: (_) =>
                    _updateConfig(_config.copyWith(bgDirection: d)),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
        ],
        const Text('Warna', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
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
                onSelected: (c) => _updateConfig(_config.copyWith(bgColor: c)),
              ),
            ),
            if (_config.bgType == BgType.gradient)
              _colorChip(
                label: 'BG Akhir',
                color: _config.bgColorEnd,
                onTap: () => _pickColor(
                  title: 'Pilih BG Akhir',
                  current: _config.bgColorEnd,
                  onSelected: (c) =>
                      _updateConfig(_config.copyWith(bgColorEnd: c)),
                ),
              ),
            _colorChip(
              label: 'Frame HP',
              color: _config.deviceColor,
              onTap: () => _pickColor(
                title: 'Pilih Warna Frame HP',
                current: _config.deviceColor,
                onSelected: (c) =>
                    _updateConfig(_config.copyWith(deviceColor: c)),
              ),
            ),
            _colorChip(
              label: 'Teks',
              color: _config.textColor,
              onTap: () => _pickColor(
                title: 'Pilih Warna Teks',
                current: _config.textColor,
                onSelected: (c) =>
                    _updateConfig(_config.copyWith(textColor: c)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildExportTab() {
    final (resW, resH) = _config.targetResolution;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Rasio Video', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('16:9 Landscape (YouTube/Web)'),
              selected: _isLandscape,
              onSelected: (_) => _updateConfig(
                _config.copyWith(aspectRatio: VideoAspectRatio.landscape16x9),
              ),
            ),
            ChoiceChip(
              label: const Text('9:16 Vertikal (Reels/TikTok)'),
              selected: !_isLandscape,
              onSelected: (_) => _updateConfig(
                _config.copyWith(aspectRatio: VideoAspectRatio.portrait9x16),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Frame Rate', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('30fps (Disarankan)'),
              selected: _config.fps == 30,
              onSelected: (_) => _updateConfig(_config.copyWith(fps: 30)),
            ),
            ChoiceChip(
              label: const Text('60fps (Sangat Halus)'),
              selected: _config.fps == 60,
              onSelected: (_) => _updateConfig(_config.copyWith(fps: 60)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ringkasan Export',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Text('Jumlah Scene: ${_config.scenes.length} scene'),
                Text('Total Durasi: ${_config.totalDurationSec} detik'),
                Text('Resolusi Output: ${resW}x$resH @ ${_config.fps}fps'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _isExporting ? null : _exportVideo,
          icon: const Icon(Icons.movie_creation_rounded),
          label: const Text('Export Semua Scene ke MP4'),
        ),
      ],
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
            final (sceneIdx, scene, localT) =
                _resolveSceneAt(_controller.value);

            final effectiveLayout = switch (_config.sceneLayout) {
              SceneLayout.autoAlternate => _isLandscape
                  ? (sceneIdx.isEven
                      ? SceneLayout.textLeft
                      : SceneLayout.textRight)
                  : SceneLayout.textTop,
              _ => _config.sceneLayout,
            };

            final isSideBySide = effectiveLayout == SceneLayout.textLeft ||
                effectiveLayout == SceneLayout.textRight;
            final textOnLeft = effectiveLayout == SceneLayout.textLeft;

            // Kemiringan 3D menghadap ke arah teks
            final baseTiltDirection = textOnLeft ? -1.0 : 1.0;

            return Container(
              width: w,
              height: h,
              decoration: _config.backgroundDecoration,
              padding: EdgeInsets.symmetric(
                horizontal: w * (isSideBySide ? 0.06 : 0.08),
                vertical: h * 0.06,
              ),
              child: isSideBySide
                  ? Row(
                      children: textOnLeft
                          ? [
                              Expanded(
                                flex: 5,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _buildAnimatedText(
                                    scene,
                                    localT,
                                    w,
                                    TextAlign.left,
                                  ),
                                ),
                              ),
                              SizedBox(width: w * 0.04),
                              Expanded(
                                flex: 4,
                                child: Center(
                                  child: _buildAnimatedDevice(
                                    scene,
                                    localT,
                                    baseTiltDirection,
                                  ),
                                ),
                              ),
                            ]
                          : [
                              Expanded(
                                flex: 4,
                                child: Center(
                                  child: _buildAnimatedDevice(
                                    scene,
                                    localT,
                                    baseTiltDirection,
                                  ),
                                ),
                              ),
                              SizedBox(width: w * 0.04),
                              Expanded(
                                flex: 5,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: _buildAnimatedText(
                                    scene,
                                    localT,
                                    w,
                                    TextAlign.right,
                                  ),
                                ),
                              ),
                            ],
                    )
                  : Column(
                      children: [
                        _buildAnimatedText(scene, localT, w, TextAlign.center),
                        SizedBox(height: h * 0.035),
                        Expanded(
                          child: Center(
                            child: _buildAnimatedDevice(scene, localT, -1.0),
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

  Widget _buildAnimatedText(
    PromoScene scene,
    double t,
    double canvasWidth,
    TextAlign align,
  ) {
    final textColor = _config.textColor;
    final headline = scene.headline;
    final subheadline = scene.subheadline;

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
        offsetY = (1 - enterT) * 18;
        break;
      case TextAnimation.pop:
        opacity = enterT;
        scale = 0.88 + (enterT * 0.12);
        break;
      case TextAnimation.typewriter:
        final chars =
            (headline.length * enterT).round().clamp(0, headline.length);
        shownHeadline = headline.substring(0, chars);
        break;
    }

    final headlineSize =
        (canvasWidth * (_isLandscape ? 0.052 : 0.070)).clamp(11.0, 84.0);
    final subheadlineSize = (headlineSize * 0.50).clamp(7.0, 42.0);
    final crossAlign = switch (align) {
      TextAlign.left => CrossAxisAlignment.start,
      TextAlign.right => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };

    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(0, offsetY),
        child: Transform.scale(
          scale: scale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: crossAlign,
            children: [
              Text(
                shownHeadline,
                textAlign: align,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textColor,
                  fontSize: headlineSize,
                  height: 1.12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (subheadline.isNotEmpty) ...[
                SizedBox(height: headlineSize * 0.30),
                Text(
                  subheadline,
                  textAlign: align,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor.withValues(alpha: 0.82),
                    fontSize: subheadlineSize,
                    height: 1.25,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedDevice(
    PromoScene scene,
    double t,
    double tiltDirection,
  ) {
    final enterT = Curves.easeOutCubic.transform((t / 0.28).clamp(0.0, 1.0));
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
        offsetY = (1 - enterT) * 28;
        break;
      case MockupAnimation.zoom:
        opacity = enterT;
        scale = 0.85 + (enterT * 0.15);
        break;
      case MockupAnimation.floatIdle:
        offsetY = math.sin(t * math.pi * 2) * 8;
        break;
      case MockupAnimation.tilt3d:
        opacity = enterT;
        offsetY = (1 - enterT) * 18 + math.sin(t * math.pi * 2) * 4;
        tiltY = tiltDirection * (0.20 + math.sin(t * math.pi * 2) * 0.05);
        break;
    }

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0014)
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
            child: _buildDeviceMockup(scene),
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceMockup(PromoScene scene) {
    final frameColor = _config.deviceColor;
    final hasImage = scene.localImagePath != null &&
        File(scene.localImagePath!).existsSync();

    final screenContent = hasImage
        ? Container(
            color: Colors.black,
            width: double.infinity,
            height: double.infinity,
            child: Image.file(
              File(scene.localImagePath!),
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
                      color: Colors.black.withValues(alpha: 0.48),
                      blurRadius: pw * 0.18,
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
