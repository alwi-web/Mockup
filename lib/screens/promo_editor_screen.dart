import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/promo_config.dart';
import '../services/video_export_service.dart';
import '../widgets/three_device_view.dart';

class PromoEditorScreen extends StatefulWidget {
  final String projectName;
  final PromoConfig initialConfig;
  final Future<void> Function(PromoConfig updated) onConfigChanged;

  const PromoEditorScreen({
    super.key,
    required this.projectName,
    required this.initialConfig,
    required this.onConfigChanged,
  });

  @override
  State<PromoEditorScreen> createState() => _PromoEditorScreenState();
}

class _PromoEditorScreenState extends State<PromoEditorScreen>
    with SingleTickerProviderStateMixin {
  final GlobalKey _previewBoundaryKey = GlobalKey();
  final FlutterTts _tts = FlutterTts();
  List<Map<String, String>> _voices = [];

  // Karakter suara: [kecepatan, nada]
  static const Map<String, List<double>> _voicePresets = {
    'Normal': [0.48, 1.0],
    'Pria berat': [0.45, 0.75],
    'Ceria': [0.55, 1.2],
    'Anak': [0.52, 1.4],
    'Iklan cepat': [0.65, 1.05],
    'Santai': [0.38, 0.95],
  };
  final AudioPlayer _sfxPlayer = AudioPlayer();
  final ThreeDeviceController _threeController = ThreeDeviceController();

  late final AnimationController _controller;
  late final TextEditingController _headlineController;
  late final TextEditingController _subheadlineController;
  late final TextEditingController _voiceTextController;

  late PromoConfig _config;
  int _selectedSceneIndex = 0;
  bool _playAllScenes = true;
  bool _useThreeDMode = false;
  String _threeDModel = 'samsung'; // 'samsung' | 'iphone' | 'laptop' | 'macbook'
  bool _isExporting = false;
  bool _draggingText = false;
  bool _draggingDevice = false;
  bool _isSpeaking = false;
  double _exportProgress = 0.0;
  String _exportStatus = '';

  PromoScene get _activeScene =>
      _config.scenes[_selectedSceneIndex.clamp(0, _config.scenes.length - 1)];

  bool get _isLandscape =>
      _config.aspectRatio == VideoAspectRatio.landscape16x9;

  @override
  void initState() {
    super.initState();
    _config = widget.initialConfig;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _config.durationMs),
    )..repeat();

    _headlineController = TextEditingController(text: _activeScene.headline);
    _subheadlineController =
        TextEditingController(text: _activeScene.subheadline);
    _voiceTextController =
        TextEditingController(text: _activeScene.customVoiceText);

    _initTts();
  }

  Future<void> _initTts() async {
    await _tts.awaitSpeakCompletion(true);
    await _tts.awaitSynthCompletion(true);
    _loadVoices();
    _tts.setCompletionHandler(() {
      if (mounted) setState(() => _isSpeaking = false);
    });
    _tts.setErrorHandler((_) {
      if (mounted) setState(() => _isSpeaking = false);
    });
  }

  Future<void> _loadVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List || !mounted) return;
      final list = raw
          .map((v) => Map<String, String>.from(
              (v as Map).map((k, val) => MapEntry('$k', '$val'))))
          .where((v) => v['network_required'] != '1')
          .toList()
        ..sort((a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''));
      setState(() => _voices = list);
    } catch (_) {
      // Daftar suara tidak tersedia: tetap pakai suara bawaan.
    }
  }

  List<Map<String, String>> _voicesFor(String language) {
    final code = language.split('-').first;
    return _voices
        .where((v) => (v['locale'] ?? '').split('-').first == code)
        .toList();
  }

  Future<void> _applyVoice(PromoScene scene) async {
    await _tts.setLanguage(scene.voiceLanguage);
    for (final v in _voicesFor(scene.voiceLanguage)) {
      if (v['name'] == scene.voiceName) {
        await _tts.setVoice({'name': v['name']!, 'locale': v['locale']!});
        break;
      }
    }
    await _tts.setSpeechRate(scene.voiceRate);
    await _tts.setPitch(scene.voicePitch);
  }

  Future<void> _importVoice() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Audio', mimeTypes: ['audio/*']),
    ]);
    if (file == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final ext = file.name.contains('.') ? file.name.split('.').last : 'm4a';
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await File(file.path).copy(path);
    if (!mounted) return;
    _updateActiveScene(_activeScene.copyWith(customVoicePath: path));
  }

  Future<void> _previewVoice() async {
    if (_isSpeaking) {
      await _tts.stop();
      await _sfxPlayer.stop();
      setState(() => _isSpeaking = false);
      return;
    }

    final own = _activeScene.customVoicePath;
    if (own.isNotEmpty && File(own).existsSync()) {
      await _sfxPlayer.stop();
      await _sfxPlayer.play(DeviceFileSource(own),
          volume: _activeScene.voiceVolume);
      return;
    }

    final text = _activeScene.effectiveVoiceText;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi teks scene dulu untuk tes suara.')),
      );
      return;
    }

    setState(() => _isSpeaking = true);
    await _applyVoice(_activeScene);
    await _tts.setVolume(_activeScene.voiceVolume);
    await _tts.speak(text);
  }

  Future<List<SceneAudioClip>> _generateSceneAudioClips(
    void Function(double progress, String status) onProgress,
  ) async {
    final clips = <SceneAudioClip>[];
    final hasAnyVoice = _config.scenes.any(
      (s) =>
          s.enableVoiceover &&
          (s.effectiveVoiceText.isNotEmpty || s.customVoicePath.isNotEmpty),
    );
    final hasAnySfx = _config.scenes.any((s) => s.sfx != 'none');
    if (!hasAnyVoice && !hasAnySfx) return clips;

    final tempDir = await getTemporaryDirectory();

    // 1) Siapkan semua voiceover dulu agar panjangnya diketahui.
    final voiceFiles = <int, String>{};
    for (int i = 0; i < _config.scenes.length; i++) {
      final scene = _config.scenes[i];
      if (!scene.enableVoiceover) continue;
      final own = scene.customVoicePath;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      if (own.isNotEmpty && File(own).existsSync()) {
        // Pakai salinan: file sementara dihapus setelah ekspor.
        final ext = own.split('.').last;
        final copy = '${tempDir.path}/promo_voice_${stamp}_$i.$ext';
        await File(own).copy(copy);
        voiceFiles[i] = copy;
      } else if (scene.effectiveVoiceText.isNotEmpty) {
        onProgress(0.05, 'Membuat suara Scene ${i + 1}...');
        await _applyVoice(scene);
        await _tts.setVolume(1.0);

        final fullPath = '${tempDir.path}/promo_tts_${stamp}_$i.wav';

        // true = simpan persis di fullPath, bukan di folder Musik.
        await _tts.synthesizeToFile(scene.effectiveVoiceText, fullPath, true);
        if (File(fullPath).existsSync()) voiceFiles[i] = fullPath;
      }
    }

    // 2) Panjangkan scene yang narasinya lebih lama dari durasinya.
    if (_config.autoDuration) {
      await _fitDurations(voiceFiles);
    }

    // 3) Susun jadwal suara.
    int elapsedMs = 0;
    for (int i = 0; i < _config.scenes.length; i++) {
      final scene = _config.scenes[i];
      final voice = voiceFiles[i];
      if (voice != null) {
        clips.add(SceneAudioClip(
          filePath: voice,
          startMs: elapsedMs,
          volume: scene.voiceVolume,
          isVoice: true,
        ));
      }
      if (scene.sfx != 'none') {
        final custom = scene.sfx == 'custom';
        final source = scene.customSfxPath;
        final ext = custom && source != null ? source.split('.').last : 'wav';
        final copy = File('${tempDir.path}/promo_sfx_$i.$ext');
        if (!custom) {
          final data = await rootBundle.load('assets/sfx/${scene.sfx}.wav');
          await copy.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        } else if (source != null && File(source).existsSync()) {
          await File(source).copy(copy.path);
        }
        if (copy.existsSync()) {
          clips.add(SceneAudioClip(
            filePath: copy.path,
            startMs: elapsedMs,
            volume: scene.sfxVolume,
          ));
        }
      }
      elapsedMs += scene.durationSec * 1000;
    }

    return clips;
  }

  Future<void> _fitDurations(Map<int, String> voiceFiles) async {
    final list = List<PromoScene>.from(_config.scenes);
    for (final entry in voiceFiles.entries) {
      final length = await VideoExportService.audioDuration(entry.value);
      if (length == null) continue;
      final needed = (length + 0.3).ceil();
      if (needed > 30) {
        throw Exception(
          'Narasi Scene ${entry.key + 1} $needed detik, batas per scene 30.',
        );
      }
      if (needed > list[entry.key].durationSec) {
        list[entry.key] = list[entry.key].copyWith(durationSec: needed);
      }
    }
    final total = list.fold<int>(0, (sum, s) => sum + s.durationSec);
    if (total > 60) {
      throw Exception(
        'Narasi butuh $total detik, batasnya 60. Pendekkan naskah.',
      );
    }
    if (!mounted) return;
    _updateConfig(_config.copyWith(scenes: list), updateDuration: true);
  }

  /// Warna '#rrggbb'; 0 = ikut warna teks global.
  String _cssColor(int argb) {
    final value = argb == 0 ? _config.textColor.toARGB32() : argb;
    return '#${value.toRadixString(16).padLeft(8, '0').substring(2)}';
  }

  List<int> get _sceneCutsMs {
    if (!_config.transition) return const [];
    final cuts = <int>[];
    var elapsed = 0;
    for (final scene in _config.scenes.take(_config.scenes.length - 1)) {
      elapsed += scene.durationSec * 1000;
      cuts.add(elapsed);
    }
    return cuts;
  }

  BackgroundMusic? get _backgroundMusic => _config.musicPath.isEmpty
      ? null
      : BackgroundMusic(
          filePath: _config.musicPath,
          volume: _config.musicVolume,
        );

  Future<void> _importMusic() async {
    final file = await openFile(acceptedTypeGroups: const [
      XTypeGroup(label: 'Audio', mimeTypes: ['audio/*']),
    ]);
    if (file == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final ext = file.name.contains('.') ? file.name.split('.').last : 'mp3';
    final path =
        '${dir.path}/music_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await File(file.path).copy(path);
    if (!mounted) return;
    _updateConfig(_config.copyWith(musicPath: path));
  }

  void _syncSceneControllers() {
    _headlineController.text = _activeScene.headline;
    _subheadlineController.text = _activeScene.subheadline;
    _voiceTextController.text = _activeScene.customVoiceText;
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
    widget.onConfigChanged(updated);
  }

  void _updateActiveScene(
    PromoScene updatedScene, {
    bool updateDuration = false,
  }) {
    final list = List<PromoScene>.from(_config.scenes);
    list[_selectedSceneIndex] = updatedScene;
    _updateConfig(
      _config.copyWith(scenes: list),
      updateDuration: updateDuration,
    );
  }

  /// Mulai menggeser: yang paling dekat dengan jari (tulisan atau mockup)
  /// dipilih, dan preview dikunci pada scene yang sedang terlihat.
  void _startDrag(Offset touch, Size size) {
    if (_isExporting) return;
    final index = _useThreeDMode
        ? _selectedSceneIndex.clamp(0, _config.scenes.length - 1)
        : _resolveSceneAt(_controller.value).$1;
    final moveDevice = _isNearDevice(index, touch, size);
    setState(() {
      _selectedSceneIndex = index;
      _playAllScenes = false;
      _draggingDevice = moveDevice;
      _draggingText = !moveDevice;
      _syncSceneControllers();
    });
    _syncControllerDuration();
  }

  bool _isNearDevice(int index, Offset touch, Size size) {
    final scene = _config.scenes[index];
    if (scene.hideDevice) return false;
    if (scene.headline.isEmpty && scene.subheadline.isEmpty) return true;

    final layout = switch (scene.sceneLayout) {
      SceneLayout.autoAlternate => _isLandscape
          ? (index.isEven ? SceneLayout.textLeft : SceneLayout.textRight)
          : SceneLayout.textTop,
      _ => scene.sceneLayout,
    };
    // Perkiraan titik tengah bawaan tiap layout.
    final (text, device) = switch (layout) {
      SceneLayout.textLeft => (const Offset(0.27, 0.5), const Offset(0.74, 0.5)),
      SceneLayout.textRight => (
          const Offset(0.73, 0.5),
          const Offset(0.26, 0.5)
        ),
      _ => (const Offset(0.5, 0.15), const Offset(0.5, 0.63)),
    };
    double distance(Offset center, double dx, double dy) => (touch -
            Offset((center.dx + dx) * size.width,
                (center.dy + dy) * size.height))
        .distance;
    return distance(device, scene.deviceDx, scene.deviceDy) <
        distance(text, scene.textDx, scene.textDy);
  }

  void _drag(Offset delta, Size size) {
    final scene = _activeScene;
    final dx = delta.dx / size.width;
    final dy = delta.dy / size.height;
    if (_draggingDevice) {
      _updateActiveScene(scene.copyWith(
        deviceDx: (scene.deviceDx + dx).clamp(-0.9, 0.9),
        deviceDy: (scene.deviceDy + dy).clamp(-0.9, 0.9),
      ));
    } else if (_draggingText) {
      _updateActiveScene(scene.copyWith(
        textDx: (scene.textDx + dx).clamp(-0.9, 0.9),
        textDy: (scene.textDy + dy).clamp(-0.9, 0.9),
      ));
    }
  }

  void _endDrag() {
    if (!mounted) return;
    setState(() {
      _draggingText = false;
      _draggingDevice = false;
    });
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
      sceneLayout: _config.scenes.length.isEven
          ? SceneLayout.textLeft
          : SceneLayout.textRight,
    );
    final list = [..._config.scenes, newScene];
    setState(() {
      _config = _config.copyWith(scenes: list);
      _selectedSceneIndex = list.length - 1;
      _syncSceneControllers();
    });
    _syncControllerDuration();
    widget.onConfigChanged(_config);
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
    widget.onConfigChanged(_config);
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
    widget.onConfigChanged(_config);
  }

  static const Map<String, List<String>> _sfxGroups = {
    'Dasar': [
      'none', 'whoosh', 'pop', 'klik', 'ding', 'naik', 'dentum', 'kilau',
      'notifikasi', 'sukses', 'ketik',
    ],
    'Video pendek': ['swipe', 'boing', 'glitch', 'rewind', 'shutter'],
    'Konten & promosi': ['subscribe', 'like', 'intro', 'drumroll'],
    'Chat': ['pesan', 'terkirim', 'gelembung', 'tritone'],
    'Sinematik': ['boom', 'riser', 'hantaman', 'braam'],
    'Game': ['koin', 'naik_level', 'laser', 'salah'],
    'Kasir & toko': ['kasir', 'scan', 'struk', 'bel_toko'],
  };

  String _sfxLabel(String name) {
    if (name == 'none') return 'Tanpa Suara';
    return name
        .split('_')
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  Future<void> _previewSfx([PromoScene? target]) async {
    final scene = target ?? _activeScene;
    await _sfxPlayer.stop();
    if (scene.sfx == 'none') return;
    final path = scene.customSfxPath;
    if (scene.sfx == 'custom' && (path == null || !File(path).existsSync())) {
      return;
    }
    await _sfxPlayer.play(
      scene.sfx == 'custom'
          ? DeviceFileSource(path!)
          : AssetSource('sfx/${scene.sfx}.wav'),
      volume: scene.sfxVolume,
    );
  }

  Future<void> _importSfx() async {
    final picked = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Audio', mimeTypes: ['audio/*']),
      ],
    );
    if (picked == null) return;
    // Simpan permanen agar project tetap bisa memakainya
    final dir = await getApplicationDocumentsDirectory();
    final ext = picked.name.contains('.') ? picked.name.split('.').last : 'mp3';
    final path =
        '${dir.path}/sfx_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await File(path).writeAsBytes(await picked.readAsBytes());
    if (!mounted) return;
    final updated = _activeScene.copyWith(sfx: 'custom', customSfxPath: path);
    _updateActiveScene(updated);
    await _previewSfx(updated);
  }

  Future<void> _pickScreenshot() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    _updateActiveScene(_activeScene.copyWith(localImagePath: file.path));
  }

  Future<String?> _pickAndKeepImage(String prefix) async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return null;
    final dir = await getApplicationDocumentsDirectory();
    final ext = file.name.contains('.') ? file.name.split('.').last : 'png';
    final path =
        '${dir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await File(file.path).copy(path);
    return mounted ? path : null;
  }

  Future<void> _pickExtra(int slot) async {
    final path = await _pickAndKeepImage('extra$slot');
    if (path == null) return;
    _updateActiveScene(slot == 1
        ? _activeScene.copyWith(extraImage1: path)
        : _activeScene.copyWith(extraImage2: path));
  }

  Future<void> _pickLogo() async {
    final path = await _pickAndKeepImage('logo');
    if (path == null) return;
    _updateConfig(_config.copyWith(logoPath: path));
  }

  void _replayAnimation() {
    _controller
      ..reset()
      ..repeat();
    if (_useThreeDMode) {
      _threeController.resumePreview();
    }
  }

  Future<void> _exportVideo() async {
    if (_isExporting) return;
    await _tts.stop();

    final prevPlayAll = _playAllScenes;
    setState(() {
      _isExporting = true;
      _isSpeaking = false;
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

    final generatedClips = <SceneAudioClip>[];
    try {
      generatedClips.addAll(
        await _generateSceneAudioClips((p, s) {
          if (!mounted) return;
          _exportProgress = p;
          _exportStatus = s;
          dialogSetState?.call(() {});
        }),
      );

      final mp4Path = await VideoExportService.exportPromoVideo(
        boundaryKey: _previewBoundaryKey,
        controller: _controller,
        durationMs: _config.durationMs,
        fps: _config.fps,
        isLandscape: _isLandscape,
        audioClips: generatedClips,
        music: _backgroundMusic,
        cutsMs: _sceneCutsMs,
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
      for (final c in generatedClips) {
        final f = File(c.filePath);
        if (f.existsSync()) {
          await f.delete();
        }
      }
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Map<String, dynamic> _threeSceneData(int index) {
    final scene = _config.scenes[index];
    final layout = scene.sceneLayout == SceneLayout.autoAlternate
        ? (_isLandscape
            ? (index.isEven ? SceneLayout.textLeft : SceneLayout.textRight)
            : SceneLayout.textTop)
        : scene.sceneLayout;
    final argb = _config.textColor.toARGB32();
    final (from, to, dir) = _config.backgroundFor(index);
    String hex(Color c) =>
        '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    return {
      'cta': index == _config.scenes.length - 1 ? _config.ctaText.trim() : '',
      'bg': {'from': hex(from), 'to': hex(to), 'dir': dir.name},
      'headline': scene.headline,
      'subheadline': scene.subheadline,
      'layout': layout.name,
      'textAnim': scene.textAnimation.name,
      'font': scene.fontFamily,
      'textFx': scene.textEffect.name,
      'textExit': scene.textExit.name,
      'deviceSize': scene.deviceSize,
      'textSize': scene.textSize,
      'hideDevice': scene.hideDevice,
      'headColor': _cssColor(scene.headColor),
      'subColor': _cssColor(scene.subColor),
      'textDx': scene.textDx,
      'textDy': scene.textDy,
      'dragging': _draggingText && !_isExporting,
      'deviceDx': scene.deviceDx,
      'deviceDy': scene.deviceDy,
      'draggingDevice': _draggingDevice && !_isExporting,
      'extra1': scene.extraImage1,
      'extra2': scene.extraImage2,
      'logo': _config.logoFor(index),
      'logoRight': _config.logoRight,
      'textColor': '#${argb.toRadixString(16).padLeft(8, '0').substring(2)}',
      'motion': scene.motion3d.name,
      'fx': scene.effect3d.name,
      'duration': scene.durationSec,
      'imageKey': scene.localImagePath ?? '',
    };
  }

  Future<void> _exportThreeDVideo() async {
    if (_isExporting) return;
    if (!_threeController.isReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Engine 3D belum siap. Cek koneksi internet, lalu matikan dan nyalakan lagi mode 3D.'),
        ),
      );
      return;
    }

    await _tts.stop();
    setState(() {
      _isExporting = true;
      _isSpeaking = false;
      _exportProgress = 0.0;
      _exportStatus = 'Menyiapkan render True 3D...';
    });

    StateSetter? dialogSetState;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) {
          dialogSetState = setDialogState;
          return AlertDialog(
            title: const Text('Export True 3D MP4'),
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

    final generatedClips = <SceneAudioClip>[];
    try {
      generatedClips.addAll(
        await _generateSceneAudioClips((p, s) {
          if (!mounted) return;
          _exportProgress = p;
          _exportStatus = s;
          dialogSetState?.call(() {});
        }),
      );

      final mp4Path = await VideoExportService.exportThreeDVideo(
        threeController: _threeController,
        scenes: [
          for (var i = 0; i < _config.scenes.length; i++) _threeSceneData(i),
        ],
        durationMs: _config.durationMs,
        fps: _config.fps,
        isLandscape: _isLandscape,
        audioClips: generatedClips,
        music: _backgroundMusic,
        cutsMs: _sceneCutsMs,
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

      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Berhasil!'),
          content: const Text(
            'Video True 3D MP4 sudah tersimpan di Galeri HP.',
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal export 3D: $e')),
      );
    } finally {
      for (final c in generatedClips) {
        final f = File(c.filePath);
        if (f.existsSync()) {
          await f.delete();
        }
      }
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
    final targetSec = globalT * totalSec;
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
    _sfxPlayer.dispose();
    _tts.stop();
    _controller.dispose();
    _headlineController.dispose();
    _subheadlineController.dispose();
    _voiceTextController.dispose();
    super.dispose();
  }

  String _mockupLabel(MockupType type) => switch (type) {
        MockupType.iphonePro => 'iPhone 16 Pro',
        MockupType.galaxyUltra => 'Galaxy S25 Ultra',
        MockupType.pixelModern => 'Pixel / Android',
        MockupType.clayMatte => 'Clay Matte',
        MockupType.glassMinimal => 'Glass Minimal',
        MockupType.laptop => 'Laptop',
        MockupType.macbook => 'MacBook',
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
        TextAnimation.slideLeft => 'Geser Samping',
        TextAnimation.zoomOut => 'Zoom Masuk',
        TextAnimation.bounce => 'Memantul',
        TextAnimation.blurIn => 'Dari Buram',
        TextAnimation.wordByWord => 'Kata per Kata',
        TextAnimation.flicker => 'Kedip Neon',
      };

  String _bgDirLabel(BgDirection dir) => switch (dir) {
        BgDirection.diagonal => 'Diagonal',
        BgDirection.vertical => 'Vertikal',
        BgDirection.horizontal => 'Horizontal',
        BgDirection.diagonalBalik => 'Diagonal Balik',
        BgDirection.bawahAtas => 'Bawah ke Atas',
        BgDirection.tengah => 'Dari Tengah',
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
          title: Text(
            widget.projectName,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: 'Replay animasi',
              onPressed: _replayAnimation,
              icon: const Icon(Icons.replay_rounded),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                onPressed: _isExporting
                    ? null
                    : (_useThreeDMode ? _exportThreeDVideo : _exportVideo),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text(_useThreeDMode ? 'Export 3D' : 'Export'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              flex: _isLandscape ? 4 : 5,
              child: Container(
                width: double.infinity,
                color: Colors.black,
                alignment: Alignment.center,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: AspectRatio(
                  aspectRatio: _config.numericAspectRatio,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LayoutBuilder(
                      builder: (context, box) => GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (d) =>
                            _startDrag(d.localPosition, box.biggest),
                        onPanUpdate: (d) => _drag(d.delta, box.biggest),
                        onPanEnd: (_) => _endDrag(),
                        onPanCancel: _endDrag,
                        child: IgnorePointer(
                          child: _useThreeDMode
                        ? Container(
                            decoration: _config.decorationFor(_selectedSceneIndex
                                .clamp(0, _config.scenes.length - 1)),
                            child: ThreeDeviceView(
                              controller: _threeController,
                              sceneData: _threeSceneData(_selectedSceneIndex
                                  .clamp(0, _config.scenes.length - 1)),
                              phoneColor: _config.deviceColor,
                              model: _threeDModel,
                              bgFrom: _config
                                  .backgroundFor(_selectedSceneIndex.clamp(
                                      0, _config.scenes.length - 1))
                                  .$1,
                              bgTo: _config
                                  .backgroundFor(_selectedSceneIndex.clamp(
                                      0, _config.scenes.length - 1))
                                  .$2,
                              bgDirection: _config
                                  .backgroundFor(_selectedSceneIndex.clamp(
                                      0, _config.scenes.length - 1))
                                  .$3
                                  .name,
                            ),
                          )
                        : RepaintBoundary(
                            key: _previewBoundaryKey,
                            child: _buildCanvas(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _buildSceneTimeline(),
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
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withValues(alpha: 0.45),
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
              _playAllScenes
                  ? Icons.playlist_play_rounded
                  : Icons.looks_one_rounded,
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: selected
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context)
                                .dividerColor
                                .withValues(alpha: 0.4),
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
                            Row(
                              children: [
                                Text(
                                  'Scene ${index + 1}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (scene.enableVoiceover) ...[
                                  const SizedBox(width: 3),
                                  const Icon(Icons.volume_up_rounded, size: 12),
                                ],
                              ],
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
                'Scene ${_selectedSceneIndex + 1} dari ${_config.scenes.length}',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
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
        const Text(
          'Posisi Teks & HP (Scene Ini)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: SceneLayout.values.map((layout) {
            return ChoiceChip(
              label: Text(_layoutLabel(layout)),
              selected: scene.sceneLayout == layout,
              onSelected: (_) =>
                  _updateActiveScene(scene.copyWith(sceneLayout: layout)),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<MockupAnimation>(
                initialValue: scene.mockupAnimation,
                decoration: const InputDecoration(
                  labelText: 'Animasi Mockup',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: MockupAnimation.values
                    .map(
                      (a) => DropdownMenuItem(
                        value: a,
                        child: Text(_mockupAnimLabel(a)),
                      ),
                    )
                    .toList(),
                onChanged: (a) {
                  if (a != null) {
                    _updateActiveScene(scene.copyWith(mockupAnimation: a));
                    _replayAnimation();
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<TextAnimation>(
                initialValue: scene.textAnimation,
                decoration: const InputDecoration(
                  labelText: 'Animasi Teks',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: TextAnimation.values
                    .map(
                      (a) => DropdownMenuItem(
                        value: a,
                        child: Text(_textAnimLabel(a)),
                      ),
                    )
                    .toList(),
                onChanged: (a) {
                  if (a != null) {
                    _updateActiveScene(scene.copyWith(textAnimation: a));
                    _replayAnimation();
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text('HP Tambahan (scene ini)',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.add_photo_alternate_rounded, size: 18),
              label: Text(
                  scene.extraImage1.isEmpty ? 'HP ke-2...' : 'HP ke-2 ✓'),
              onPressed: () => _pickExtra(1),
            ),
            ActionChip(
              avatar: const Icon(Icons.add_photo_alternate_rounded, size: 18),
              label: Text(
                  scene.extraImage2.isEmpty ? 'HP ke-3...' : 'HP ke-3 ✓'),
              onPressed: () => _pickExtra(2),
            ),
            if (scene.extraImage1.isNotEmpty || scene.extraImage2.isNotEmpty)
              ActionChip(
                label: const Text('Hapus tambahan'),
                onPressed: () => _updateActiveScene(
                    scene.copyWith(extraImage1: '', extraImage2: '')),
              ),
          ],
        ),
        const SizedBox(height: 14),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Sembunyikan mockup (hanya tulisan)'),
          value: scene.hideDevice,
          onChanged: (val) =>
              _updateActiveScene(scene.copyWith(hideDevice: val)),
        ),
        const Text('Warna Tulisan',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _colorChip(
              label: 'Judul',
              color: scene.headColor == 0
                  ? _config.textColor
                  : Color(scene.headColor),
              onTap: () => _pickColor(
                title: 'Warna Judul',
                current: scene.headColor == 0
                    ? _config.textColor
                    : Color(scene.headColor),
                onSelected: (c) => _updateActiveScene(
                    _activeScene.copyWith(headColor: c.toARGB32())),
              ),
            ),
            _colorChip(
              label: 'Subjudul',
              color: scene.subColor == 0
                  ? _config.textColor
                  : Color(scene.subColor),
              onTap: () => _pickColor(
                title: 'Warna Subjudul',
                current: scene.subColor == 0
                    ? _config.textColor
                    : Color(scene.subColor),
                onSelected: (c) => _updateActiveScene(
                    _activeScene.copyWith(subColor: c.toARGB32())),
              ),
            ),
            TextButton(
              onPressed: () => _updateActiveScene(
                  scene.copyWith(headColor: 0, subColor: 0)),
              child: const Text('Warna bawaan'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text('Geser tulisan atau mockup langsung di preview dengan jari.',
            style: TextStyle(fontSize: 12)),
        TextButton.icon(
          icon: const Icon(Icons.center_focus_strong_rounded),
          label: const Text('Kembalikan posisi tulisan'),
          onPressed: () =>
              _updateActiveScene(scene.copyWith(textDx: 0, textDy: 0)),
        ),
        TextButton.icon(
          icon: const Icon(Icons.phone_android_rounded),
          label: const Text('Kembalikan posisi mockup'),
          onPressed: () =>
              _updateActiveScene(scene.copyWith(deviceDx: 0, deviceDy: 0)),
        ),
        const SizedBox(height: 14),
        Text('Ukuran Mockup: ${(scene.deviceSize * 100).round()}%',
            style:
                const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Slider(
          value: scene.deviceSize.clamp(0.5, 1.5),
          min: 0.5,
          max: 1.5,
          divisions: 20,
          onChanged: (v) =>
              _updateActiveScene(scene.copyWith(deviceSize: v)),
        ),
        Text('Ukuran Tulisan: ${(scene.textSize * 100).round()}%',
            style:
                const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Slider(
          value: scene.textSize.clamp(0.5, 1.8),
          min: 0.5,
          max: 1.8,
          divisions: 26,
          onChanged: (v) => _updateActiveScene(scene.copyWith(textSize: v)),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => _updateActiveScene(
                  scene.copyWith(deviceSize: 1.0, textSize: 1.0)),
              child: const Text('Ukuran normal'),
            ),
            TextButton(
              onPressed: () => _updateConfig(_config.copyWith(scenes: [
                for (final s in _config.scenes)
                  s.copyWith(
                    deviceSize: scene.deviceSize,
                    textSize: scene.textSize,
                  ),
              ])),
              child: const Text('Samakan ukuran ke semua scene'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text('Font',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Wrap(
          spacing: 8,
          children: [
            for (final font in textFonts)
              ChoiceChip(
                label: Text(font.isEmpty ? 'Bawaan' : font,
                    style: TextStyle(
                        fontFamily: font.isEmpty ? null : font)),
                selected: scene.fontFamily == font,
                onSelected: (_) {
                  _updateActiveScene(scene.copyWith(fontFamily: font));
                  _replayAnimation();
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        const Text('Transisi Keluar Tulisan',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Wrap(
          spacing: 8,
          children: [
            for (final exit in TextExit.values)
              ChoiceChip(
                label: Text(const [
                  'Tanpa', 'Memudar', 'Keluar Atas', 'Keluar Bawah',
                  'Keluar Samping', 'Membesar', 'Mengecil', 'Memburam',
                ][exit.index]),
                selected: scene.textExit == exit,
                onSelected: (_) {
                  _updateActiveScene(scene.copyWith(textExit: exit));
                  _replayAnimation();
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        const Text('Efek Tulisan',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Wrap(
          spacing: 8,
          children: [
            for (final effect in TextEffect.values)
              ChoiceChip(
                label: Text(const [
                  'Polos', 'Bayangan', 'Neon', 'Garis Tepi', 'Gradasi',
                  'Stabilo',
                ][effect.index]),
                selected: scene.textEffect == effect,
                onSelected: (_) =>
                    _updateActiveScene(scene.copyWith(textEffect: effect)),
              ),
          ],
        ),
        TextButton.icon(
          icon: const Icon(Icons.copy_all_rounded),
          label: const Text('Samakan gaya teks ke semua scene'),
          onPressed: () => _updateConfig(_config.copyWith(scenes: [
            for (final s in _config.scenes)
              s.copyWith(
                fontFamily: scene.fontFamily,
                textEffect: scene.textEffect,
                textAnimation: scene.textAnimation,
                textExit: scene.textExit,
              ),
          ])),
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
          value:
              scene.durationSec.toDouble().clamp(2, maxForThisScene.toDouble()),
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
        const Divider(height: 24),
        const Text('Efek Suara (awal scene)',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        for (final group in _sfxGroups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Text(group.key,
                style: TextStyle(fontSize: 12, color: Colors.grey[500])),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final name in group.value)
                ChoiceChip(
                  label: Text(_sfxLabel(name)),
                  selected: scene.sfx == name,
                  onSelected: (_) {
                    final updated = scene.copyWith(sfx: name);
                    _updateActiveScene(updated);
                    _previewSfx(updated);
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.audio_file_rounded, size: 18),
              label: Text(scene.sfx == 'custom'
                  ? 'File sendiri ✓'
                  : 'Impor file...'),
              onPressed: _importSfx,
            ),
          ],
        ),
        if (scene.sfx != 'none')
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.play_arrow_rounded),
                onPressed: _previewSfx,
              ),
              Expanded(
                child: Slider(
                  value: scene.sfxVolume.clamp(0.0, 1.0),
                  onChanged: (v) =>
                      _updateActiveScene(scene.copyWith(sfxVolume: v)),
                ),
              ),
              Text('${(scene.sfxVolume * 100).round()}%'),
            ],
          ),
        const Divider(height: 24),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.record_voice_over_rounded),
          title: const Text(
            'Auto Voiceover dari Teks',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          subtitle: const Text(
            'Otomatis ubah teks scene ini menjadi suara (offline)',
            style: TextStyle(fontSize: 11),
          ),
          value: scene.enableVoiceover,
          onChanged: (val) =>
              _updateActiveScene(scene.copyWith(enableVoiceover: val)),
        ),
        if (scene.enableVoiceover) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _voiceTextController,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Naskah Suara (opsional)',
              hintText: 'Kosongkan untuk pakai Headline + Subheadline',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) =>
                _updateActiveScene(scene.copyWith(customVoiceText: v)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('Bahasa:', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Indonesia'),
                selected: scene.voiceLanguage == 'id-ID',
                onSelected: (_) => _updateActiveScene(
                  scene.copyWith(voiceLanguage: 'id-ID', voiceName: ''),
                ),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('English'),
                selected: scene.voiceLanguage == 'en-US',
                onSelected: (_) => _updateActiveScene(
                  scene.copyWith(voiceLanguage: 'en-US', voiceName: ''),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: ValueKey(
                '${scene.id}-${scene.voiceLanguage}-${_voices.length}'),
            initialValue: _voicesFor(scene.voiceLanguage)
                    .any((v) => v['name'] == scene.voiceName)
                ? scene.voiceName
                : '',
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Jenis Suara',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('Bawaan HP')),
              for (final (i, v) in _voicesFor(scene.voiceLanguage).indexed)
                DropdownMenuItem(
                  value: v['name'],
                  child: Text('Suara ${i + 1} (${v['name']})',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => _updateActiveScene(
                _activeScene.copyWith(voiceName: v ?? '')),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final p in _voicePresets.entries)
                ChoiceChip(
                  label: Text(p.key),
                  selected: scene.voiceRate == p.value[0] &&
                      scene.voicePitch == p.value[1],
                  onSelected: (_) => _updateActiveScene(scene.copyWith(
                      voiceRate: p.value[0], voicePitch: p.value[1])),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'Kecepatan: ${(scene.voiceRate * 2).toStringAsFixed(2)}x',
                style: const TextStyle(fontSize: 12),
              ),
              Expanded(
                child: Slider(
                  value: scene.voiceRate.clamp(0.25, 0.8),
                  min: 0.25,
                  max: 0.8,
                  onChanged: (v) =>
                      _updateActiveScene(scene.copyWith(voiceRate: v)),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text(
                'Nada: ${scene.voicePitch.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 12),
              ),
              Expanded(
                child: Slider(
                  value: scene.voicePitch.clamp(0.7, 1.4),
                  min: 0.7,
                  max: 1.4,
                  onChanged: (v) =>
                      _updateActiveScene(scene.copyWith(voicePitch: v)),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text('Volume: ${(scene.voiceVolume * 100).round()}%',
                  style: const TextStyle(fontSize: 12)),
              Expanded(
                child: Slider(
                  value: scene.voiceVolume.clamp(0.0, 1.0),
                  onChanged: (v) =>
                      _updateActiveScene(scene.copyWith(voiceVolume: v)),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                avatar: const Icon(Icons.mic_rounded, size: 18),
                label: Text(scene.customVoicePath.isEmpty
                    ? 'Pakai rekaman sendiri...'
                    : 'Rekaman sendiri ✓ (ganti)'),
                onPressed: _importVoice,
              ),
              if (scene.customVoicePath.isNotEmpty)
                ActionChip(
                  label: const Text('Kembali ke suara otomatis'),
                  onPressed: () => _updateActiveScene(
                      scene.copyWith(customVoicePath: '')),
                ),
            ],
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: _previewVoice,
            icon: Icon(
              _isSpeaking ? Icons.stop_rounded : Icons.play_arrow_rounded,
            ),
            label: Text(_isSpeaking ? 'Hentikan Suara' : 'Test Suara Scene'),
          ),
        ],
      ],
    );
  }

  Widget _buildMockupTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.view_in_ar_rounded),
          title: const Text(
            'Mode Studio True 3D (WebGL)',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: const Text(
            'Bodi logam 3D, 3 kamera belakang, & pantulan cahaya studio',
            style: TextStyle(fontSize: 11),
          ),
          value: _useThreeDMode,
          onChanged: (val) => setState(() => _useThreeDMode = val),
        ),
        if (_useThreeDMode) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Galaxy S26'),
                selected: _threeDModel == 'samsung',
                onSelected: (_) => setState(() => _threeDModel = 'samsung'),
              ),
              ChoiceChip(
                label: const Text('iPhone Pro'),
                selected: _threeDModel == 'iphone',
                onSelected: (_) => setState(() => _threeDModel = 'iphone'),
              ),
              ChoiceChip(
                label: const Text('Laptop'),
                selected: _threeDModel == 'laptop',
                onSelected: (_) => setState(() => _threeDModel = 'laptop'),
              ),
              ChoiceChip(
                label: const Text('MacBook'),
                selected: _threeDModel == 'macbook',
                onSelected: (_) => setState(() => _threeDModel = 'macbook'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            icon: const Icon(Icons.light_mode_rounded),
            label: const Text('Pakai latar studio (semua scene)'),
            onPressed: () => _updateConfig(_config.copyWith(
              bgType: BgType.gradient,
              scenes: [
                for (final s in _config.scenes)
                  s.copyWith(
                    bgStart: 0xFFB8B4AE,
                    bgEnd: 0xFF4E4A46,
                    bgDir: BgDirection.tengah,
                  ),
              ],
            )),
          ),
          const SizedBox(height: 6),
          const Text('Gerak 3D (scene ini)',
              style: TextStyle(fontWeight: FontWeight.w600)),
          Wrap(
            spacing: 8,
            children: [
              for (final m in Motion3D.values)
                ChoiceChip(
                  label: Text(const [
                    'Spin Belakang-Depan', 'Hero Tilt', 'Flip 360', 'Zoom In',
                    'Naik', 'Melayang', 'Diam', 'Close-up', 'Tampak Atas',
                    'Isometrik', 'Showroom', 'Kamera Belakang', 'Sapuan Samping',
                    'Buka Layar',
                  ][m.index]),
                  selected: _activeScene.motion3d == m,
                  onSelected: (_) =>
                      _updateActiveScene(_activeScene.copyWith(motion3d: m)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          const Text('Efek 3D (scene ini)',
              style: TextStyle(fontWeight: FontWeight.w600)),
          Wrap(
            spacing: 8,
            children: [
              for (final e in Effect3D.values)
                ChoiceChip(
                  label: Text(const [
                    'Tanpa Efek', 'Partikel', 'Konfeti', 'Cincin Orbit',
                    'Lampu Neon',
                  ][e.index]),
                  selected: _activeScene.effect3d == e,
                  onSelected: (_) =>
                      _updateActiveScene(_activeScene.copyWith(effect3d: e)),
                ),
            ],
          ),
          const Divider(height: 24),
        ],
        const Text(
          'Model Mockup (Mode 2D/2.5D)',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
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
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Tips: Aktifkan Mode Studio True 3D untuk efek 3D penuh dengan modul kamera belakang dan export langsung lewat tombol "Export 3D".',
              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStyleTab() {
    final index =
        _selectedSceneIndex.clamp(0, _config.scenes.length - 1);
    final scene = _activeScene;
    final (bgFrom, bgTo, bgDir) = _config.backgroundFor(index);
    final isGradient = _config.bgType == BgType.gradient;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Background Gradasi'),
          value: isGradient,
          onChanged: (val) => _updateConfig(
            _config.copyWith(bgType: val ? BgType.gradient : BgType.solid),
          ),
        ),
        Text('Background Scene ${index + 1}',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final (name, from, to) in bgPresets)
              ChoiceChip(
                avatar: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Color(from), Color(isGradient ? to : from)],
                    ),
                  ),
                ),
                label: Text(name),
                showCheckmark: false,
                selected: bgFrom.toARGB32() == from &&
                    (!isGradient || bgTo.toARGB32() == to),
                onSelected: (_) => _updateActiveScene(
                    scene.copyWith(bgStart: from, bgEnd: to)),
              ),
          ],
        ),
        if (isGradient) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: BgDirection.values.map((d) {
              return ChoiceChip(
                label: Text(_bgDirLabel(d)),
                selected: bgDir == d,
                onSelected: (_) =>
                    _updateActiveScene(scene.copyWith(bgDir: d)),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy_all_rounded),
          label: const Text('Samakan ke semua scene'),
          onPressed: () => _updateConfig(_config.copyWith(scenes: [
            for (final s in _config.scenes)
              s.copyWith(
                bgStart: bgFrom.toARGB32(),
                // Mode polos: pertahankan warna akhir gradasi scene ini.
                bgEnd: scene.bgEnd ?? bgPresets[index % bgPresets.length].$3,
                bgDir: bgDir,
              ),
          ])),
        ),
        const SizedBox(height: 14),
        const Text('Logo', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.image_rounded, size: 18),
              label: Text(_config.logoPath.isEmpty
                  ? 'Pilih logo...'
                  : 'Logo terpasang ✓ (ganti)'),
              onPressed: _pickLogo,
            ),
            if (_config.logoPath.isNotEmpty) ...[
              ChoiceChip(
                label: const Text('Kiri atas'),
                selected: !_config.logoRight,
                onSelected: (_) =>
                    _updateConfig(_config.copyWith(logoRight: false)),
              ),
              ChoiceChip(
                label: const Text('Kanan atas'),
                selected: _config.logoRight,
                onSelected: (_) =>
                    _updateConfig(_config.copyWith(logoRight: true)),
              ),
              FilterChip(
                label: const Text('Hanya scene terakhir'),
                selected: _config.logoLastOnly,
                onSelected: (val) =>
                    _updateConfig(_config.copyWith(logoLastOnly: val)),
              ),
              ActionChip(
                label: const Text('Hapus logo'),
                onPressed: () =>
                    _updateConfig(_config.copyWith(logoPath: '')),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        const Text('Warna', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _colorChip(
              label: 'BG Awal',
              color: bgFrom,
              onTap: () => _pickColor(
                title: 'Pilih BG Awal',
                current: bgFrom,
                onSelected: (c) => _updateActiveScene(
                    _activeScene.copyWith(bgStart: c.toARGB32())),
              ),
            ),
            if (isGradient)
              _colorChip(
                label: 'BG Akhir',
                color: bgTo,
                onTap: () => _pickColor(
                  title: 'Pilih BG Akhir',
                  current: bgTo,
                  onSelected: (c) => _updateActiveScene(
                      _activeScene.copyWith(bgEnd: c.toARGB32())),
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
    final voicedCount =
        _config.scenes.where((s) => s.enableVoiceover).length;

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
        const Text('Musik Latar', style: TextStyle(fontWeight: FontWeight.w600)),
        const Text(
          'Diulang sepanjang video, mengecil saat voiceover bicara. '
          'Terdengar di hasil export.',
          style: TextStyle(fontSize: 11),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.library_music_rounded, size: 18),
              label: Text(_config.musicPath.isEmpty
                  ? 'Pilih musik...'
                  : 'Musik terpasang ✓ (ganti)'),
              onPressed: _importMusic,
            ),
            if (_config.musicPath.isNotEmpty)
              ActionChip(
                label: const Text('Hapus musik'),
                onPressed: () =>
                    _updateConfig(_config.copyWith(musicPath: '')),
              ),
          ],
        ),
        if (_config.musicPath.isNotEmpty)
          Row(
            children: [
              Text('Volume: ${(_config.musicVolume * 100).round()}%'),
              Expanded(
                child: Slider(
                  value: _config.musicVolume.clamp(0.0, 1.0),
                  onChanged: (v) =>
                      _updateConfig(_config.copyWith(musicVolume: v)),
                ),
              ),
            ],
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Transisi fade antar-scene'),
          subtitle: const Text('Terlihat di hasil export',
              style: TextStyle(fontSize: 11)),
          value: _config.transition,
          onChanged: (val) =>
              _updateConfig(_config.copyWith(transition: val)),
        ),
        TextFormField(
          initialValue: _config.ctaText,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Tombol ajakan (scene terakhir)',
            hintText: 'Contoh: Download sekarang',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => _updateConfig(_config.copyWith(ctaText: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Durasi ikut narasi'),
          subtitle: const Text(
            'Saat export, scene dipanjangkan bila voiceover belum selesai',
            style: TextStyle(fontSize: 11),
          ),
          value: _config.autoDuration,
          onChanged: (val) =>
              _updateConfig(_config.copyWith(autoDuration: val)),
        ),
        const SizedBox(height: 12),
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
                Text('Mode Render: ${_useThreeDMode ? "True 3D (WebGL)" : "2D/2.5D Multi-Scene"}'),
                Text('Jumlah Scene: ${_config.scenes.length} scene'),
                Text('Scene dengan Suara: $voicedCount scene'),
                Text('Total Durasi: ${_config.totalDurationSec} detik'),
                Text('Resolusi Output: ${resW}x$resH @ ${_config.fps}fps'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _isExporting
              ? null
              : (_useThreeDMode ? _exportThreeDVideo : _exportVideo),
          icon: const Icon(Icons.movie_creation_rounded),
          label: Text(
            _useThreeDMode
                ? 'Export Semua Scene ke True 3D MP4'
                : 'Export Semua Scene ke MP4',
          ),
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

            final effectiveLayout = switch (scene.sceneLayout) {
              SceneLayout.autoAlternate => _isLandscape
                  ? (sceneIdx.isEven
                      ? SceneLayout.textLeft
                      : SceneLayout.textRight)
                  : SceneLayout.textTop,
              _ => scene.sceneLayout,
            };

            final isSideBySide = !scene.hideDevice &&
                (effectiveLayout == SceneLayout.textLeft ||
                    effectiveLayout == SceneLayout.textRight);
            final textOnLeft = effectiveLayout == SceneLayout.textLeft;
            final baseTiltDirection = textOnLeft ? -1.0 : 1.0;

            final cta = sceneIdx == _config.scenes.length - 1
                ? _config.ctaText.trim()
                : '';

            // Tulisan bisa digeser; kotaknya hanya tampil saat sedang digeser.
            Widget movable(Widget text) => Transform.translate(
                  offset: Offset(scene.textDx * w, scene.textDy * h),
                  child: _draggingText && !_isExporting
                      ? DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: text,
                        )
                      : text,
                );
            final textT = _draggingText ? 0.5 : localT;
            Widget movableDevice(Widget mockup) => Transform.translate(
                  offset: Offset(scene.deviceDx * w, scene.deviceDy * h),
                  child: _draggingDevice && !_isExporting
                      ? DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          child: mockup,
                        )
                      : mockup,
                );
            final deviceT = _draggingDevice ? 0.5 : localT;

            final canvas = Container(
              width: w,
              height: h,
              decoration: _config.decorationFor(sceneIdx),
              padding: EdgeInsets.symmetric(
                horizontal: w * (isSideBySide ? 0.05 : 0.08),
                vertical: h * 0.055,
              ),
              child: scene.hideDevice
                  ? Center(
                      child: movable(_buildAnimatedText(
                        scene,
                        textT,
                        w,
                        TextAlign.center,
                        isSideBySide: false,
                      )),
                    )
                  : isSideBySide
                  ? Row(
                      children: textOnLeft
                          ? [
                              Expanded(
                                flex: 5,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: movable(_buildAnimatedText(
                                    scene,
                                    textT,
                                    w,
                                    TextAlign.left,
                                    isSideBySide: true,
                                  )),
                                ),
                              ),
                              SizedBox(width: w * 0.03),
                              Expanded(
                                flex: 4,
                                child: Center(
                                  child: movableDevice(_buildAnimatedDevice(
                                    scene,
                                    deviceT,
                                    baseTiltDirection,
                                  )),
                                ),
                              ),
                            ]
                          : [
                              Expanded(
                                flex: 4,
                                child: Center(
                                  child: movableDevice(_buildAnimatedDevice(
                                    scene,
                                    deviceT,
                                    baseTiltDirection,
                                  )),
                                ),
                              ),
                              SizedBox(width: w * 0.03),
                              Expanded(
                                flex: 5,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: movable(_buildAnimatedText(
                                    scene,
                                    textT,
                                    w,
                                    TextAlign.right,
                                    isSideBySide: true,
                                  )),
                                ),
                              ),
                            ],
                    )
                  : Column(
                      children: [
                        movable(_buildAnimatedText(
                          scene,
                          textT,
                          w,
                          TextAlign.center,
                          isSideBySide: false,
                        )),
                        SizedBox(height: h * 0.035),
                        Expanded(
                          child: Center(
                            child: movableDevice(
                                _buildAnimatedDevice(scene, deviceT, -1.0)),
                          ),
                        ),
                      ],
                    ),
            );
            final logo = _config.logoFor(sceneIdx);
            final hasLogo = logo.isNotEmpty && File(logo).existsSync();
            if (cta.isEmpty && !hasLogo) return canvas;

            return Stack(
              children: [
                canvas,
                if (hasLogo)
                  Positioned(
                    top: h * 0.04,
                    left: _config.logoRight ? null : w * 0.035,
                    right: _config.logoRight ? w * 0.035 : null,
                    width: w * 0.11,
                    height: w * 0.11,
                    child: Image.file(File(logo), fit: BoxFit.contain),
                  ),
                if (cta.isNotEmpty) Positioned(
                  // Di layout menyamping, taruh di sisi teks agar HP tidak tertutup.
                  left: w * (isSideBySide && !textOnLeft ? 0.55 : 0.05),
                  right: w * (isSideBySide && textOnLeft ? 0.55 : 0.05),
                  bottom: h * 0.04,
                  child: Center(
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: w * 0.04, vertical: w * 0.015),
                      decoration: BoxDecoration(
                        color: _config.textColor,
                        borderRadius: BorderRadius.circular(w),
                      ),
                      child: Text(
                        cta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _config.textColor.computeLuminance() > 0.5
                              ? Colors.black
                              : Colors.white,
                          fontSize: w * 0.032,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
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
    TextAlign align, {
    required bool isSideBySide,
  }) {
    final textColor = _config.textColor;
    final headline = scene.headline;
    final subheadline = scene.subheadline;

    double opacity = 1.0;
    double offsetY = 0.0;
    double offsetX = 0.0;
    double blur = 0.0;
    double scale = 1.0;
    String shownHeadline = headline;

    final enterT = Curves.easeOutCubic.transform((t / 0.25).clamp(0.0, 1.0));

    switch (scene.textAnimation) {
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
      case TextAnimation.slideLeft:
        opacity = enterT;
        offsetX = (1 - enterT) * -canvasWidth * 0.08;
        break;
      case TextAnimation.zoomOut:
        opacity = enterT;
        scale = 1.35 - (enterT * 0.35);
        break;
      case TextAnimation.bounce:
        final p = (t / 0.25).clamp(0.0, 1.0);
        opacity = (p * 4).clamp(0.0, 1.0);
        offsetY = (1 - Curves.bounceOut.transform(p)) * -canvasWidth * 0.08;
        break;
      case TextAnimation.blurIn:
        opacity = enterT;
        blur = (1 - enterT) * canvasWidth * 0.02;
        break;
      case TextAnimation.wordByWord:
        final words = headline.split(' ');
        final count =
            (words.length * (t / 0.4).clamp(0.0, 1.0)).ceil();
        shownHeadline = words.take(count).join(' ');
        break;
      case TextAnimation.flicker:
        final p = (t / 0.25).clamp(0.0, 1.0);
        opacity = p >= 1 || (p * 12).floor().isOdd ? 1.0 : 0.15;
        break;
    }

    // Transisi keluar berjalan di 15% terakhir scene.
    final out = Curves.easeInCubic.transform(((t - 0.85) / 0.15).clamp(0.0, 1.0));
    if (out > 0 && scene.textExit != TextExit.none) {
      opacity *= 1 - out;
      switch (scene.textExit) {
        case TextExit.slideUp:
          offsetY -= out * canvasWidth * 0.08;
          break;
        case TextExit.slideDown:
          offsetY += out * canvasWidth * 0.08;
          break;
        case TextExit.slideLeft:
          offsetX -= out * canvasWidth * 0.12;
          break;
        case TextExit.zoomIn:
          scale *= 1 + out * 0.4;
          break;
        case TextExit.shrink:
          scale *= 1 - out * 0.4;
          break;
        case TextExit.blur:
          blur += out * canvasWidth * 0.02;
          break;
        case TextExit.none:
        case TextExit.fade:
          break;
      }
    }

    final double headlineFactor = _isLandscape
        ? 0.052
        : (isSideBySide ? 0.062 : 0.072);
    final baseSize = (canvasWidth * headlineFactor).clamp(10.0, 84.0);
    final headlineSize = baseSize * scene.textSize;
    final subheadlineSize =
        (baseSize * 0.50).clamp(6.5, 42.0) * scene.textSize;
    final crossAlign = switch (align) {
      TextAlign.left => CrossAxisAlignment.start,
      TextAlign.right => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };

    final fx = scene.textEffect;
    final family = scene.fontFamily.isEmpty ? null : scene.fontFamily;
    final shadows = switch (fx) {
      TextEffect.shadow => [
          Shadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: headlineSize * 0.15,
            offset: Offset(0, headlineSize * 0.06),
          ),
        ],
      TextEffect.glow => [
          Shadow(
              color: const Color(0xFF22D3EE), blurRadius: headlineSize * 0.25),
          Shadow(
              color: const Color(0xFF22D3EE), blurRadius: headlineSize * 0.5),
        ],
      _ => const <Shadow>[],
    };
    final headStyle = TextStyle(
      fontFamily: family,
      fontSize: headlineSize,
      height: 1.15,
      fontWeight: FontWeight.bold,
    );

    // Sisa teks dibuat transparan agar susunan baris tidak meloncat.
    Widget headText(TextStyle style) => Text.rich(
          TextSpan(children: [
            TextSpan(text: shownHeadline),
            TextSpan(
              text: headline.substring(shownHeadline.length),
              style: const TextStyle(
                color: Colors.transparent,
                backgroundColor: Colors.transparent,
                shadows: [],
              ),
            ),
          ]),
          textAlign: align,
          style: style,
        );

    Widget head = headText(headStyle.copyWith(
      color: fx == TextEffect.highlight
          ? Colors.black
          : (scene.headColor == 0 ? textColor : Color(scene.headColor)),
      backgroundColor:
          fx == TextEffect.highlight ? const Color(0xFFFACC15) : null,
      shadows: shadows,
    ));
    if (fx == TextEffect.gradient) {
      head = ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (rect) => const LinearGradient(
          colors: [Color(0xFFFDE047), Color(0xFFF472B6)],
        ).createShader(rect),
        child: head,
      );
    } else if (fx == TextEffect.outline) {
      head = Stack(
        children: [
          headText(headStyle.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = headlineSize * 0.14
              ..strokeJoin = StrokeJoin.round
              ..color = Colors.black,
          )),
          head,
        ],
      );
    }

    Widget block = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAlign,
      children: [
        head,
        if (subheadline.isNotEmpty) ...[
          SizedBox(height: headlineSize * 0.30),
          Text(
            subheadline,
            textAlign: align,
            softWrap: true,
            style: TextStyle(
              fontFamily: family,
              color: (scene.subColor == 0 ? textColor : Color(scene.subColor))
                  .withValues(alpha: 0.82),
              fontSize: subheadlineSize,
              height: 1.25,
              shadows: shadows,
            ),
          ),
        ],
      ],
    );
    if (blur > 0.05) {
      block = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: block,
      );
    }

    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(offsetX, offsetY),
        child: Transform.scale(scale: scale, child: block),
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

    switch (scene.mockupAnimation) {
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
            child: Transform.scale(
              scale: scene.deviceSize,
              child: _buildDevices(scene),
            ),
          ),
        ),
      ),
    );
  }

  /// Satu HP, atau sampai tiga HP berjajar (yang utama di tengah).
  Widget _buildDevices(PromoScene scene) {
    final extras = [scene.extraImage1, scene.extraImage2]
        .where((p) => p.isNotEmpty && File(p).existsSync())
        .toList();
    if (extras.isEmpty) return _buildDeviceMockup(scene);

    final items = <(PromoScene, double)>[
      (scene.copyWith(localImagePath: extras.first), 0.86),
      (scene, 1.0),
      if (extras.length > 1)
        (scene.copyWith(localImagePath: extras[1]), 0.86),
    ];
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          for (final (item, size) in items)
            SizedBox(
              width: box.maxWidth / items.length,
              height: box.maxHeight,
              child: Center(
                child: Transform.scale(
                  scale: size,
                  child: _buildDeviceMockup(item),
                ),
              ),
            ),
        ],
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
              filterQuality: FilterQuality.high,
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

    if (_config.mockupType == MockupType.laptop ||
        _config.mockupType == MockupType.macbook) {
      return _buildLaptopMockup(scene);
    }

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
            // Laptop & MacBook digambar di _buildLaptopMockup
            MockupType.laptop || MockupType.macbook => (0.0, 0.0, false),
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

  Widget _buildLaptopMockup(PromoScene scene) {
    final isMac = _config.mockupType == MockupType.macbook;
    final frameColor = _config.deviceColor;
    final baseColor = Color.lerp(frameColor, Colors.white, isMac ? 0.45 : 0.15)!;
    final hasImage = scene.localImagePath != null &&
        File(scene.localImagePath!).existsSync();

    // Lebar total : tinggi (layar 16:10 + alas)
    return AspectRatio(
      aspectRatio: 1.72,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final lidWidth = w * 0.86;
          final baseHeight = h * (isMac ? 0.055 : 0.075);
          final bezel = w * (isMac ? 0.012 : 0.018);
          final chin = isMac ? bezel : bezel * 2.4;
          final lidRadius = Radius.circular(w * (isMac ? 0.028 : 0.014));

          return Column(
            children: [
              Container(
                width: lidWidth,
                height: h - baseHeight,
                padding: EdgeInsets.fromLTRB(bezel, bezel, bezel, chin),
                decoration: BoxDecoration(
                  color: isMac ? Colors.black : frameColor,
                  borderRadius: BorderRadius.vertical(top: lidRadius),
                  border: Border.all(color: baseColor, width: w * 0.003),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: w * 0.08,
                      offset: Offset(0, w * 0.03),
                    ),
                  ],
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(
                      color: hasImage ? Colors.black : Colors.grey.shade900,
                      child: hasImage
                          ? Image.file(
                              File(scene.localImagePath!),
                              filterQuality: FilterQuality.high,
                              fit: BoxFit.contain,
                            )
                          : const Icon(
                              Icons.laptop_rounded,
                              color: Colors.white54,
                              size: 32,
                            ),
                    ),
                    Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        width: isMac ? w * 0.11 : w * 0.012,
                        height: isMac ? w * 0.022 : w * 0.012,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(isMac ? 0 : w * 0.006),
                            bottom: Radius.circular(w * 0.008),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: w,
                height: baseHeight,
                alignment: Alignment.topCenter,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [baseColor, Color.lerp(baseColor, Colors.black, 0.45)!],
                  ),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(w * 0.004),
                    bottom: Radius.circular(w * (isMac ? 0.03 : 0.012)),
                  ),
                ),
                // Cekungan pembuka layar
                child: Container(
                  width: w * (isMac ? 0.14 : 0.22),
                  height: baseHeight * 0.35,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(w * 0.012),
                    ),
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
