import 'dart:io';
import 'dart:ui' as ui;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class VideoExportService {
  static Future<String> exportCanvasToMp4({
    required GlobalKey canvasKey,
    required AnimationController controller,
    required int durationMs,
    int fps = 60,
    int targetWidth = 1080,
    int targetHeight = 1920,
    required void Function(double progress, String status) onProgress,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final sessionId = DateTime.now().millisecondsSinceEpoch;
    final framesDir = Directory('${tempDir.path}/promo_frames_$sessionId');
    await framesDir.create(recursive: true);

    final outputPath = '${tempDir.path}/promo_1080p_$sessionId.mp4';
    final totalFrames = ((durationMs / 1000) * fps).ceil().clamp(1, 900);

    await WakelockPlus.enable();
    controller.stop();

    try {
      final firstBoundary = canvasKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (firstBoundary == null) {
        throw Exception('Canvas preview tidak ditemukan.');
      }

      final double computedPixelRatio =
          (targetWidth / firstBoundary.size.width).clamp(1.0, 6.0);

      for (int i = 0; i < totalFrames; i++) {
        final t = totalFrames == 1 ? 0.0 : i / (totalFrames - 1);
        controller.value = t;

        await WidgetsBinding.instance.endOfFrame;

        final boundary = canvasKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
        if (boundary == null) {
          throw Exception('Canvas preview tidak ditemukan.');
        }

        final ui.Image image =
            await boundary.toImage(pixelRatio: computedPixelRatio);
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();

        if (byteData == null) continue;

        final frameName = 'frame_${i.toString().padLeft(4, '0')}.png';
        final frameFile = File('${framesDir.path}/$frameName');
        await frameFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

        final captureProgress = (i + 1) / totalFrames * 0.78;
        onProgress(
          captureProgress,
          'Merender ${targetWidth}x$targetHeight (${i + 1}/$totalFrames)...',
        );
      }

      onProgress(0.84, 'Encoding video Full HD MP4...');

      final command = [
        '-y',
        '-framerate $fps',
        '-i "${framesDir.path}/frame_%04d.png"',
        '-vf "scale=$targetWidth:$targetHeight:force_original_aspect_ratio=decrease,pad=$targetWidth:$targetHeight:(ow-iw)/2:(oh-ih)/2"',
        '-c:v libx264',
        '-preset faster',
        '-crf 18',
        '-profile:v high',
        '-level 4.2',
        '-r $fps',
        '-g ${fps * 2}',
        '-pix_fmt yuv420p',
        '-movflags +faststart',
        '"$outputPath"',
      ].join(' ');

      final session = await FFmpegKit.execute(command);
      final returnCode = await session.getReturnCode();

      if (!ReturnCode.isSuccess(returnCode)) {
        final logs = await session.getAllLogsAsString();
        throw Exception('FFmpeg gagal encode video.\n$logs');
      }

      onProgress(1.0, 'Selesai! (${targetWidth}x$targetHeight @ ${fps}fps)');
      return outputPath;
    } finally {
      if (await framesDir.exists()) {
        await framesDir.delete(recursive: true);
      }
      await WakelockPlus.disable();
      controller.repeat();
    }
  }
}
