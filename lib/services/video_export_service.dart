import 'dart:io';
import 'dart:ui' as ui;

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../widgets/three_device_view.dart';

class SceneAudioClip {
  final String filePath;
  final int startMs;

  final double volume;

  const SceneAudioClip({
    required this.filePath,
    required this.startMs,
    this.volume = 1.0,
  });
}

class VideoExportService {
  static Future<String> exportPromoVideo({
    required GlobalKey boundaryKey,
    required AnimationController controller,
    required int durationMs,
    required int fps,
    required bool isLandscape,
    required void Function(double progress, String status) onProgress,
    List<SceneAudioClip> audioClips = const [],
  }) async {
    final tempDir = await getTemporaryDirectory();
    final sessionId = DateTime.now().millisecondsSinceEpoch;
    final framesDir = Directory('${tempDir.path}/promo_frames_$sessionId');
    await framesDir.create(recursive: true);

    final outputPath = '${tempDir.path}/promo_video_$sessionId.mp4';
    final int targetWidth = isLandscape ? 1920 : 1080;
    final int targetHeight = isLandscape ? 1080 : 1920;

    final int totalFrames = ((durationMs / 1000) * fps).ceil().clamp(1, 3600);

    await WakelockPlus.enable();

    try {
      final wasAnimating = controller.isAnimating;
      if (wasAnimating) {
        controller.stop();
      }

      for (int i = 0; i < totalFrames; i++) {
        final double t = totalFrames == 1 ? 0.0 : i / (totalFrames - 1);
        controller.value = t;

        await WidgetsBinding.instance.endOfFrame;

        final boundary = boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
        if (boundary == null) {
          throw Exception('Canvas preview tidak ditemukan saat proses capture.');
        }

        final double pixelRatio =
            (targetWidth / boundary.size.width).clamp(1.0, 6.0);

        final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();

        if (byteData == null) {
          throw Exception('Gagal mengonversi frame ke-$i menjadi PNG.');
        }

        final frameName = 'frame_${i.toString().padLeft(5, '0')}.png';
        final frameFile = File('${framesDir.path}/$frameName');
        await frameFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

        final progress = ((i + 1) / totalFrames) * 0.8;
        onProgress(progress, 'Merender frame ${i + 1}/$totalFrames...');
      }

      return await _encodeFramesToMp4(
        framesDir: framesDir,
        outputPath: outputPath,
        fps: fps,
        durationMs: durationMs,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
        audioClips: audioClips,
        onProgress: onProgress,
      );
    } finally {
      await WakelockPlus.disable();
      if (await framesDir.exists()) {
        await framesDir.delete(recursive: true);
      }
    }
  }

  /// Export khusus mode True 3D (mengambil PNG langsung dari Three.js WebGL)
  static Future<String> exportThreeDVideo({
    required ThreeDeviceController threeController,
    required List<Map<String, dynamic>> scenes,
    required int durationMs,
    required int fps,
    required bool isLandscape,
    required void Function(double progress, String status) onProgress,
    List<SceneAudioClip> audioClips = const [],
  }) async {
    final tempDir = await getTemporaryDirectory();
    final sessionId = DateTime.now().millisecondsSinceEpoch;
    final framesDir = Directory('${tempDir.path}/promo_3d_frames_$sessionId');
    await framesDir.create(recursive: true);

    final outputPath = '${tempDir.path}/promo_3d_$sessionId.mp4';
    final int targetWidth = isLandscape ? 1920 : 1080;
    final int targetHeight = isLandscape ? 1080 : 1920;

    final int totalFrames = ((durationMs / 1000) * fps).ceil().clamp(1, 3600);

    await WakelockPlus.enable();

    try {
      for (final scene in scenes) {
        await threeController.loadImage(scene['imageKey'] as String?);
      }

      var sceneIndex = -1;
      var sceneStart = 0;
      var sceneFrames = 0;
      for (int i = 0; i < totalFrames; i++) {
        while (i >= sceneStart + sceneFrames && sceneIndex < scenes.length - 1) {
          sceneStart += sceneFrames;
          sceneIndex++;
          sceneFrames = (scenes[sceneIndex]['duration'] as int) * fps;
          await threeController.setScene(scenes[sceneIndex]);
        }
        final t = ((i - sceneStart) / (sceneFrames - 1)).clamp(0.0, 1.0);
        final pngBytes =
            await threeController.captureFrame(t, targetWidth, targetHeight);

        final frameName = 'frame_${i.toString().padLeft(5, '0')}.png';
        final frameFile = File('${framesDir.path}/$frameName');
        await frameFile.writeAsBytes(pngBytes, flush: true);

        final progress = ((i + 1) / totalFrames) * 0.8;
        onProgress(progress, 'Merender 3D frame ${i + 1}/$totalFrames...');
      }

      return await _encodeFramesToMp4(
        framesDir: framesDir,
        outputPath: outputPath,
        fps: fps,
        durationMs: durationMs,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
        audioClips: audioClips,
        onProgress: onProgress,
      );
    } finally {
      await threeController.resumePreview();
      await WakelockPlus.disable();
      if (await framesDir.exists()) {
        await framesDir.delete(recursive: true);
      }
    }
  }

  static Future<String> _encodeFramesToMp4({
    required Directory framesDir,
    required String outputPath,
    required int fps,
    required int durationMs,
    required int targetWidth,
    required int targetHeight,
    required List<SceneAudioClip> audioClips,
    required void Function(double progress, String status) onProgress,
  }) async {
    onProgress(0.85, 'Menggabungkan frame & suara menjadi MP4...');

    final validAudio =
        audioClips.where((c) => File(c.filePath).existsSync()).toList();

    final args = <String>[
      '-y',
      '-framerate $fps',
      '-i "${framesDir.path}/frame_%05d.png"',
    ];

    if (validAudio.isEmpty) {
      args.addAll([
        '-vf "scale=$targetWidth:$targetHeight:force_original_aspect_ratio=decrease,pad=$targetWidth:$targetHeight:(ow-iw)/2:(oh-ih)/2:color=#0B1628"',
        '-c:v libx264',
        '-level:v 4.2',
        '-pix_fmt yuv420p',
        '-movflags +faststart',
        '-preset medium',
        '-crf 20',
        '"$outputPath"',
      ]);
    } else {
      for (final clip in validAudio) {
        args.add('-i "${clip.filePath}"');
      }

      final filters = <String>[];
      final labels = <String>[];
      for (int i = 0; i < validAudio.length; i++) {
        final delay = validAudio[i].startMs;
        final inputIndex = i + 1;
        final label = '[a$i]';
        filters.add(
          '[$inputIndex:a]volume=${validAudio[i].volume.toStringAsFixed(2)},adelay=$delay|$delay$label',
        );
        labels.add(label);
      }

      if (validAudio.length == 1) {
        filters.add('${labels.first}apad[aout]');
      } else {
        filters.add(
          '${labels.join()}amix=inputs=${validAudio.length}:duration=longest:dropout_transition=0:normalize=0,alimiter=limit=0.95,apad[aout]',
        );
      }

      final durSec = (durationMs / 1000).toStringAsFixed(2);
      args.addAll([
        '-filter_complex "${filters.join(';')}"',
        '-map 0:v',
        '-map "[aout]"',
        '-vf "scale=$targetWidth:$targetHeight:force_original_aspect_ratio=decrease,pad=$targetWidth:$targetHeight:(ow-iw)/2:(oh-ih)/2:color=#0B1628"',
        '-c:v libx264',
        '-level:v 4.2',
        '-pix_fmt yuv420p',
        '-c:a aac',
        '-b:a 128k',
        '-t $durSec',
        '-movflags +faststart',
        '-preset medium',
        '-crf 20',
        '"$outputPath"',
      ]);
    }

    final session = await FFmpegKit.execute(args.join(' '));
    final returnCode = await session.getReturnCode();

    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getOutput();
      throw Exception('FFmpeg gagal melakukan encode MP4.\n$logs');
    }

    onProgress(1.0, 'Video selesai dirender!');
    return outputPath;
  }
}
