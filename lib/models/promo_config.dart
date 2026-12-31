import 'dart:convert';
import 'package:flutter/material.dart';

enum MockupType {
  iphonePro,
  galaxyUltra,
  pixelModern,
  clayMatte,
  glassMinimal,
}

enum VideoAspectRatio { portrait9x16, landscape16x9 }
enum MockupAnimation { none, fade, slideUp, zoom, floatIdle, tilt3d }
enum TextAnimation { none, fade, slideUp, pop, typewriter }
enum BgType { solid, gradient }
enum BgDirection { diagonal, vertical, horizontal }
enum SceneLayout { autoAlternate, textLeft, textRight, textTop }

class PromoScene {
  final String id;
  final String headline;
  final String subheadline;
  final String? localImagePath;
  final int durationSec;

  const PromoScene({
    required this.id,
    this.headline = 'Judul Scene',
    this.subheadline = 'Jelaskan fitur unggulanmu di sini',
    this.localImagePath,
    this.durationSec = 5,
  });

  PromoScene copyWith({
    String? id,
    String? headline,
    String? subheadline,
    String? localImagePath,
    bool clearImage = false,
    int? durationSec,
  }) {
    return PromoScene(
      id: id ?? this.id,
      headline: headline ?? this.headline,
      subheadline: subheadline ?? this.subheadline,
      localImagePath:
          clearImage ? null : (localImagePath ?? this.localImagePath),
      durationSec: durationSec ?? this.durationSec,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'headline': headline,
        'subheadline': subheadline,
        'localImagePath': localImagePath,
        'durationSec': durationSec,
      };

  factory PromoScene.fromMap(Map<String, dynamic> map) {
    return PromoScene(
      id: (map['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      headline: (map['headline'] as String?) ?? 'Judul Scene',
      subheadline: (map['subheadline'] as String?) ??
          'Jelaskan fitur unggulanmu di sini',
      localImagePath: map['localImagePath'] as String?,
      durationSec: ((map['durationSec'] as int?) ?? 5).clamp(2, 30),
    );
  }
}

class PromoConfig {
  final List<PromoScene> scenes;
  final SceneLayout sceneLayout;
  final VideoAspectRatio aspectRatio;
  final MockupType mockupType;
  final MockupAnimation mockupAnimation;
  final TextAnimation textAnimation;
  final BgType bgType;
  final BgDirection bgDirection;
  final Color bgColor;
  final Color bgColorEnd;
  final Color deviceColor;
  final Color textColor;
  final int fps;

  const PromoConfig({
    this.scenes = const [
      PromoScene(
        id: 'scene_1',
        headline: 'Kasir POS Laundry',
        subheadline: 'Aplikasi kasir berbasis Android dengan sistem Multi-Outlet',
        durationSec: 5,
      ),
      PromoScene(
        id: 'scene_2',
        headline: 'Pantau Semua Laporan Keuangan',
        subheadline: 'Ringkasan penjualan dan laba bersih tersaji otomatis',
        durationSec: 5,
      ),
    ],
    this.sceneLayout = SceneLayout.autoAlternate,
    this.aspectRatio = VideoAspectRatio.landscape16x9,
    this.mockupType = MockupType.galaxyUltra,
    this.mockupAnimation = MockupAnimation.tilt3d,
    this.textAnimation = TextAnimation.slideUp,
    this.bgType = BgType.gradient,
    this.bgDirection = BgDirection.diagonal,
    this.bgColor = const Color(0xFF0E3B4F),
    this.bgColorEnd = const Color(0xFF0A1926),
    this.deviceColor = const Color(0xFF1E293B),
    this.textColor = Colors.white,
    this.fps = 30,
  });

  int get totalDurationSec {
    if (scenes.isEmpty) return 4;
    final sum = scenes.fold<int>(0, (acc, s) => acc + s.durationSec);
    return sum.clamp(2, 60);
  }

  int get durationMs => totalDurationSec * 1000;

  double get numericAspectRatio =>
      aspectRatio == VideoAspectRatio.portrait9x16 ? (9 / 16) : (16 / 9);

  (int width, int height) get targetResolution =>
      aspectRatio == VideoAspectRatio.portrait9x16 ? (1080, 1920) : (1920, 1080);

  PromoConfig copyWith({
    List<PromoScene>? scenes,
    SceneLayout? sceneLayout,
    VideoAspectRatio? aspectRatio,
    MockupType? mockupType,
    MockupAnimation? mockupAnimation,
    TextAnimation? textAnimation,
    BgType? bgType,
    BgDirection? bgDirection,
    Color? bgColor,
    Color? bgColorEnd,
    Color? deviceColor,
    Color? textColor,
    int? fps,
  }) {
    return PromoConfig(
      scenes: scenes ?? this.scenes,
      sceneLayout: sceneLayout ?? this.sceneLayout,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      mockupType: mockupType ?? this.mockupType,
      mockupAnimation: mockupAnimation ?? this.mockupAnimation,
      textAnimation: textAnimation ?? this.textAnimation,
      bgType: bgType ?? this.bgType,
      bgDirection: bgDirection ?? this.bgDirection,
      bgColor: bgColor ?? this.bgColor,
      bgColorEnd: bgColorEnd ?? this.bgColorEnd,
      deviceColor: deviceColor ?? this.deviceColor,
      textColor: textColor ?? this.textColor,
      fps: fps ?? this.fps,
    );
  }

  BoxDecoration get backgroundDecoration {
    if (bgType == BgType.solid) {
      return BoxDecoration(color: bgColor);
    }

    final (begin, end) = switch (bgDirection) {
      BgDirection.diagonal => (Alignment.topLeft, Alignment.bottomRight),
      BgDirection.vertical => (Alignment.topCenter, Alignment.bottomCenter),
      BgDirection.horizontal => (Alignment.centerLeft, Alignment.centerRight),
    };

    return BoxDecoration(
      gradient: LinearGradient(
        begin: begin,
        end: end,
        colors: [bgColor, bgColorEnd],
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'scenes': scenes.map((s) => s.toMap()).toList(),
        'sceneLayout': sceneLayout.name,
        'aspectRatio': aspectRatio.name,
        'mockupType': mockupType.name,
        'mockupAnimation': mockupAnimation.name,
        'textAnimation': textAnimation.name,
        'bgType': bgType.name,
        'bgDirection': bgDirection.name,
        'bgColor': bgColor.toARGB32(),
        'bgColorEnd': bgColorEnd.toARGB32(),
        'deviceColor': deviceColor.toARGB32(),
        'textColor': textColor.toARGB32(),
        'fps': fps,
      };

  String toJson() => jsonEncode(toMap());

  factory PromoConfig.fromJson(String source) {
    final map = jsonDecode(source) as Map<String, dynamic>;
    T enumByName<T extends Enum>(List<T> values, String? name, T fallback) {
      if (name == null) return fallback;
      for (final v in values) {
        if (v.name == name) return v;
      }
      return fallback;
    }

    List<PromoScene> parsedScenes = [];
    final rawScenes = map['scenes'];
    if (rawScenes is List && rawScenes.isNotEmpty) {
      parsedScenes = rawScenes
          .where((e) => e is Map<String, dynamic>)
          .map((e) => PromoScene.fromMap(e as Map<String, dynamic>))
          .toList();
    } else if (map['headline'] != null) {
      // Kompatibilitas draft lama (single scene)
      parsedScenes = [
        PromoScene(
          id: 'scene_1',
          headline:
              (map['headline'] as String?) ?? 'Kelola Bisnismu Lebih Cepat',
          subheadline: (map['subheadline'] as String?) ??
              'Praktis langsung dari HP kamu',
          localImagePath: map['localImagePath'] as String?,
          durationSec: (((map['durationMs'] as int?) ?? 4000) / 1000)
              .round()
              .clamp(2, 30),
        ),
      ];
    }

    if (parsedScenes.isEmpty) {
      parsedScenes = const PromoConfig().scenes;
    }

    return PromoConfig(
      scenes: parsedScenes,
      sceneLayout: enumByName(
        SceneLayout.values,
        map['sceneLayout'] as String?,
        SceneLayout.autoAlternate,
      ),
      aspectRatio: enumByName(
        VideoAspectRatio.values,
        map['aspectRatio'] as String?,
        VideoAspectRatio.landscape16x9,
      ),
      mockupType: enumByName(
        MockupType.values,
        map['mockupType'] as String?,
        MockupType.galaxyUltra,
      ),
      mockupAnimation: enumByName(
        MockupAnimation.values,
        map['mockupAnimation'] as String?,
        MockupAnimation.tilt3d,
      ),
      textAnimation: enumByName(
        TextAnimation.values,
        map['textAnimation'] as String?,
        TextAnimation.slideUp,
      ),
      bgType: enumByName(
        BgType.values,
        map['bgType'] as String?,
        BgType.gradient,
      ),
      bgDirection: enumByName(
        BgDirection.values,
        map['bgDirection'] as String?,
        BgDirection.diagonal,
      ),
      bgColor: Color((map['bgColor'] as int?) ?? 0xFF0E3B4F),
      bgColorEnd: Color((map['bgColorEnd'] as int?) ?? 0xFF0A1926),
      deviceColor: Color((map['deviceColor'] as int?) ?? 0xFF1E293B),
      textColor: Color((map['textColor'] as int?) ?? 0xFFFFFFFF),
      fps: (map['fps'] as int?) ?? 30,
    );
  }
}
