import 'dart:io';
import 'dart:ui' as ui;

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class VideoExportService {
  static Future<String> exportPromoVideo({
    required GlobalKey boundaryKey,
    required AnimationController controller,
    required int durationMs,
    required int fps,
    required bool isLandscape,
    required void Function(double progress, String status) onProgress,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final sessionId = DateTime.now().millisecondsSinceEpoch;
    final framesDir = Directory('${tempDir.path}/promo_frames_$sessionId');
    await framesDir.create(recursive: true);

    final outputPath = '${tempDir.path}/promo_video_$sessionId.mp4';
    final int targetWidth = isLandscape ? 1920 : 1080;
    final int targetHeight = isLandscape ? 1080 : 1920;

    // Mendukung hingga 60 detik @ 60fps (3.600 frame)
    final int totalFrames = ((durationMs / 1000) * fps).ceil().clamp(1, 3600);

    await WakelockPlus.enable();

    try {
      final wasAnimating = controller.isAnimating;
      if (wasAnimating) {
        controller.stop();
      }

      // 1. Capture frame PNG per langkah animasi
      for (int i = 0; i < totalFrames; i++) {
        final double t = totalFrames == 1 ? 0.0 : i / (totalFrames - 1);
        controller.value = t;

        // Tunggu 1 frame render selesai
        await WidgetsBinding.instance.endOfFrame;

        final boundary = boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
        if (boundary == null) {
          throw Exception('Canvas preview tidak ditemukan saat proses capture.');
        }

        final double pixelRatio = (targetWidth / boundary.size.width)
            .clamp(1.0, 6.0);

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
        onProgress(
          progress,
          'Merender frame ${i + 1}/$totalFrames...',
        );
      }

      // 2. Encode seluruh PNG menjadi MP4 Full HD H.264
      onProgress(0.85, 'Menggabungkan frame menjadi MP4 Full HD...');

      final command = [
        '-y',
        '-framerate $fps',
        '-i "${framesDir.path}/frame_%05d.png"',
        '-vf "scale=$targetWidth:$targetHeight:force_original_aspect_ratio=decrease,pad=$targetWidth:$targetHeight:(ow-iw)/2:(oh-ih)/2"',
        '-c:v libx264',
        '-level:v 4.2',
        '-pix_fmt yuv420p',
        '-movflags +faststart',
        '-preset medium',
        '-crf 20',
        '"$outputPath"',
      ].join(' ');

      final session = await FFmpegKit.execute(command);
      final returnCode = await session.getReturnCode();

      if (!ReturnCode.isSuccess(returnCode)) {
        final logs = await session.getOutput();
        throw Exception('FFmpeg gagal melakukan encode MP4.\n$logs');
      }

      onProgress(1.0, 'Video selesai dirender!');
      return outputPath;
    } finally {
      await WakelockPlus.disable();
      if (await framesDir.exists()) {
        await framesDir.delete(recursive: true);
      }
    }
  }
}
