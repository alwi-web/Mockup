import 'dart:convert';
import 'package:flutter/material.dart';

enum MockupType {
  iphonePro,
  androidModern,
  minimal,
  macbookPro,
  desktopBrowser,
}

enum VideoAspectRatio { portrait9x16, landscape16x9 }
enum MockupAnimation { none, fade, slideUp, zoom, floatIdle, tilt3d }
enum TextAnimation { none, fade, slideUp, pop, typewriter }
enum BgType { solid, gradient }
enum BgDirection { diagonal, vertical, horizontal }

class PromoConfig {
  final String headline;
  final String subheadline;
  final String? localImagePath;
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
  final int durationMs;
  final int fps;

  const PromoConfig({
    this.headline = 'Kelola Bisnismu Lebih Cepat',
    this.subheadline = 'Praktis langsung dari HP & Desktop',
    this.localImagePath,
    this.aspectRatio = VideoAspectRatio.portrait9x16,
    this.mockupType = MockupType.iphonePro,
    this.mockupAnimation = MockupAnimation.slideUp,
    this.textAnimation = TextAnimation.fade,
    this.bgType = BgType.gradient,
    this.bgDirection = BgDirection.diagonal,
    this.bgColor = const Color(0xFF0F172A),
    this.bgColorEnd = const Color(0xFF1D4ED8),
    this.deviceColor = const Color(0xFF1E293B),
    this.textColor = Colors.white,
    this.durationMs = 4000,
    this.fps = 60,
  });

  bool get isDesktopMockup =>
      mockupType == MockupType.macbookPro ||
      mockupType == MockupType.desktopBrowser;

  double get numericAspectRatio =>
      aspectRatio == VideoAspectRatio.portrait9x16 ? (9 / 16) : (16 / 9);

  (int width, int height) get targetResolution =>
      aspectRatio == VideoAspectRatio.portrait9x16 ? (1080, 1920) : (1920, 1080);

  PromoConfig copyWith({
    String? headline,
    String? subheadline,
    String? localImagePath,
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
    int? durationMs,
    int? fps,
  }) {
    return PromoConfig(
      headline: headline ?? this.headline,
      subheadline: subheadline ?? this.subheadline,
      localImagePath: localImagePath ?? this.localImagePath,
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
      durationMs: durationMs ?? this.durationMs,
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
        'headline': headline,
        'subheadline': subheadline,
        'localImagePath': localImagePath,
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
        'durationMs': durationMs,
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

    return PromoConfig(
      headline: (map['headline'] as String?) ?? 'Kelola Bisnismu Lebih Cepat',
      subheadline: (map['subheadline'] as String?) ?? 'Praktis langsung dari HP & Desktop',
      localImagePath: map['localImagePath'] as String?,
      aspectRatio: enumByName(
        VideoAspectRatio.values,
        map['aspectRatio'] as String?,
        VideoAspectRatio.portrait9x16,
      ),
      mockupType: enumByName(
        MockupType.values,
        map['mockupType'] as String?,
        MockupType.iphonePro,
      ),
      mockupAnimation: enumByName(
        MockupAnimation.values,
        map['mockupAnimation'] as String?,
        MockupAnimation.slideUp,
      ),
      textAnimation: enumByName(
        TextAnimation.values,
        map['textAnimation'] as String?,
        TextAnimation.fade,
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
      bgColor: Color((map['bgColor'] as int?) ?? 0xFF0F172A),
      bgColorEnd: Color((map['bgColorEnd'] as int?) ?? 0xFF1D4ED8),
      deviceColor: Color((map['deviceColor'] as int?) ?? 0xFF1E293B),
      textColor: Color((map['textColor'] as int?) ?? 0xFFFFFFFF),
      durationMs: (map['durationMs'] as int?) ?? 4000,
      fps: (map['fps'] as int?) ?? 60,
    );
  }
}
