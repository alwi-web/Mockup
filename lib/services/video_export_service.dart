import 'dart:io';
import 'dart:ui' as ui;

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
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
  final bool isVoice;

  const SceneAudioClip({
    required this.filePath,
    required this.startMs,
    this.volume = 1.0,
    this.isVoice = false,
  });
}

/// Musik latar: diulang sepanjang video dan mengecil saat voiceover bicara.
class BackgroundMusic {
  final String filePath;
  final double volume;

  const BackgroundMusic({required this.filePath, required this.volume});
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
    BackgroundMusic? music,
    List<int> cutsMs = const [],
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
        music: music,
        cutsMs: cutsMs,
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
    BackgroundMusic? music,
    List<int> cutsMs = const [],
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
        for (final key in const ['imageKey', 'extra1', 'extra2', 'logo']) {
          await threeController.loadImage(scene[key] as String?);
        }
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
        music: music,
        cutsMs: cutsMs,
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

  /// Panjang file audio dalam detik, null jika tidak terbaca.
  static Future<double?> audioDuration(String path) async {
    final session = await FFprobeKit.getMediaInformation(path);
    final value = session.getMediaInformation()?.getDuration();
    return value == null ? null : double.tryParse(value);
  }

  static Future<String> _encodeFramesToMp4({
    required Directory framesDir,
    required String outputPath,
    required int fps,
    required int durationMs,
    required int targetWidth,
    required int targetHeight,
    required List<SceneAudioClip> audioClips,
    BackgroundMusic? music,
    List<int> cutsMs = const [],
    required void Function(double progress, String status) onProgress,
  }) async {
    onProgress(0.85, 'Menggabungkan frame & suara menjadi MP4...');

    final validAudio =
        audioClips.where((c) => File(c.filePath).existsSync()).toList();

    // Fade singkat di setiap pergantian scene.
    final fades = StringBuffer();
    for (final ms in cutsMs) {
      final cut = ms / 1000;
      final before = (cut - 0.25).toStringAsFixed(2);
      final at = cut.toStringAsFixed(2);
      final after = (cut + 0.25).toStringAsFixed(2);
      fades.write(",fade=t=out:st=$before:d=0.25:enable='between(t,$before,$at)'"
          ",fade=t=in:st=$at:d=0.25:enable='between(t,$at,$after)'");
    }

    final args = <String>[
      '-y',
      '-framerate $fps',
      '-i "${framesDir.path}/frame_%05d.png"',
    ];

    final hasMusic = music != null && File(music.filePath).existsSync();

    if (validAudio.isEmpty && !hasMusic) {
      args.addAll([
        '-vf "scale=$targetWidth:$targetHeight:force_original_aspect_ratio=decrease,pad=$targetWidth:$targetHeight:(ow-iw)/2:(oh-ih)/2:color=#0B1628$fades"',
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

      if (hasMusic) {
        // Rentang waktu (detik) saat voiceover terdengar.
        final speaking = <String>[];
        for (final clip in validAudio.where((c) => c.isVoice)) {
          final length = await audioDuration(clip.filePath);
          if (length == null) continue;
          final start = clip.startMs / 1000;
          speaking.add('between(t,${start.toStringAsFixed(2)},'
              '${(start + length).toStringAsFixed(2)})');
        }

        final total = durationMs / 1000;
        final base = music.volume.toStringAsFixed(2);
        final volume = speaking.isEmpty
            ? base
            : "'$base*if(gt(${speaking.join('+')},0),0.35,1)':eval=frame";

        args.add('-stream_loop -1 -i "${music.filePath}"');
        filters.add(
          '[${validAudio.length + 1}:a]atrim=0:${total.toStringAsFixed(2)},'
          'asetpts=PTS-STARTPTS,volume=$volume,'
          'afade=t=out:st=${(total - 1).toStringAsFixed(2)}:d=1[music]',
        );
        labels.add('[music]');
      }

      if (labels.length == 1) {
        filters.add('${labels.first}apad[aout]');
      } else {
        filters.add(
          '${labels.join()}amix=inputs=${labels.length}:duration=longest:dropout_transition=0:normalize=0,alimiter=limit=0.95,apad[aout]',
        );
      }

      final durSec = (durationMs / 1000).toStringAsFixed(2);
      args.addAll([
        '-filter_complex "${filters.join(';')}"',
        '-map 0:v',
        '-map "[aout]"',
        '-vf "scale=$targetWidth:$targetHeight:force_original_aspect_ratio=decrease,pad=$targetWidth:$targetHeight:(ow-iw)/2:(oh-ih)/2:color=#0B1628$fades"',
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
