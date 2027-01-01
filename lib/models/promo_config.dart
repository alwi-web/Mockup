import 'dart:convert';
import 'package:flutter/material.dart';

enum MockupType {
  iphonePro,
  galaxyUltra,
  pixelModern,
  clayMatte,
  glassMinimal,
  laptop,
  macbook,
}

enum VideoAspectRatio { portrait9x16, landscape16x9 }
enum MockupAnimation { none, fade, slideUp, zoom, floatIdle, tilt3d }
enum TextAnimation {
  none, fade, slideUp, pop, typewriter,
  slideLeft, zoomOut, bounce, blurIn, wordByWord, flicker,
}

enum TextExit { none, fade, slideUp, slideDown, slideLeft, zoomIn, shrink, blur }

enum TextEffect { none, shadow, glow, outline, gradient, highlight }

/// Font bawaan ('' = font HP). Nama harus sama dengan pubspec.yaml.
const List<String> textFonts = [
  '', 'Poppins', 'Montserrat', 'Playfair', 'Bebas', 'Oswald', 'Anton',
  'Raleway', 'SpaceGrotesk', 'Righteous', 'Pacifico', 'Lobster', 'Dancing',
];
enum BgType { solid, gradient }
enum BgDirection { diagonal, vertical, horizontal, diagonalBalik, bawahAtas, tengah }

/// Pilihan gradasi siap pakai (cukup gelap agar teks putih tetap terbaca).
const List<(String, int, int)> bgPresets = [
  ('Laut', 0xFF0E3B4F, 0xFF0A1926),
  ('Ungu', 0xFF4C1D95, 0xFF140B2E),
  ('Senja', 0xFF9A3412, 0xFF3B0A45),
  ('Hutan', 0xFF065F46, 0xFF052018),
  ('Biru', 0xFF1D4ED8, 0xFF0B1437),
  ('Merah', 0xFF9F1239, 0xFF1F0610),
  ('Toska', 0xFF0F766E, 0xFF0C1E3A),
  ('Magenta', 0xFFA21CAF, 0xFF1E1B4B),
  ('Emas', 0xFF92600A, 0xFF1C1205),
  ('Neon', 0xFF2563EB, 0xFF7C3AED),
  ('Aurora', 0xFF047857, 0xFF4338CA),
  ('Koral', 0xFFBE185D, 0xFF9A3412),
  ('Malam', 0xFF1E293B, 0xFF020617),
  ('Kopi', 0xFF5C3A21, 0xFF170D07),
  ('Anggur', 0xFF6B1141, 0xFF1A0B2E),
  ('Baja', 0xFF475569, 0xFF0F172A),
];
enum SceneLayout { autoAlternate, textLeft, textRight, textTop }

enum Motion3D {
  spin, tilt, flip, zoom, rise, float, none,
  closeup, topDown, isometric, showroom, backReveal, edgeSweep, openLid,
}
enum Effect3D { none, particles, confetti, rings, neon }

class PromoScene {
  final String id;
  final String headline;
  final String subheadline;
  final String? localImagePath;
  final int durationSec;

  // Pengaturan khusus per scene
  final SceneLayout sceneLayout;
  final MockupAnimation mockupAnimation;
  final TextAnimation textAnimation;
  final Motion3D motion3d;
  final Effect3D effect3d;
  final String sfx; // 'none' | nama suara bawaan | 'custom'
  final String? customSfxPath;
  final double sfxVolume;

  // Pengaturan Auto Voiceover (TTS) per scene
  final bool enableVoiceover;
  final String customVoiceText;
  final String voiceLanguage;
  final double voiceRate;
  final double voicePitch;
  final String voiceName; // '' = suara bawaan HP
  final double voiceVolume;
  final String customVoicePath; // '' = pakai TTS

  // Background per scene; null = otomatis (beda tiap scene)
  final String fontFamily;
  final TextEffect textEffect;
  final TextExit textExit;
  final String extraImage1; // '' = tanpa HP tambahan
  final String extraImage2;
  final double deviceSize; // 1.0 = ukuran normal
  final double textSize;
  final bool hideDevice; // hanya tulisan
  final int headColor; // 0 = ikut warna teks global
  final int subColor;
  final double textDx; // geseran tulisan, bagian dari lebar/tinggi video
  final double textDy;
  final double deviceDx; // geseran mockup
  final double deviceDy;
  final int? bgStart;
  final int? bgEnd;
  final BgDirection? bgDir;

  const PromoScene({
    required this.id,
    this.headline = 'Judul Scene',
    this.subheadline = 'Jelaskan fitur unggulanmu di sini',
    this.localImagePath,
    this.durationSec = 5,
    this.sceneLayout = SceneLayout.autoAlternate,
    this.mockupAnimation = MockupAnimation.tilt3d,
    this.textAnimation = TextAnimation.slideUp,
    this.motion3d = Motion3D.spin,
    this.effect3d = Effect3D.none,
    this.sfx = 'none',
    this.customSfxPath,
    this.sfxVolume = 0.8,
    this.enableVoiceover = false,
    this.customVoiceText = '',
    this.voiceLanguage = 'id-ID',
    this.voiceRate = 0.48,
    this.voicePitch = 1.0,
    this.voiceName = '',
    this.voiceVolume = 1.0,
    this.customVoicePath = '',
    this.fontFamily = '',
    this.textEffect = TextEffect.none,
    this.textExit = TextExit.none,
    this.extraImage1 = '',
    this.extraImage2 = '',
    this.deviceSize = 1.0,
    this.textSize = 1.0,
    this.hideDevice = false,
    this.headColor = 0,
    this.subColor = 0,
    this.textDx = 0.0,
    this.textDy = 0.0,
    this.deviceDx = 0.0,
    this.deviceDy = 0.0,
    this.bgStart,
    this.bgEnd,
    this.bgDir,
  });

  String get effectiveVoiceText {
    final custom = customVoiceText.trim();
    if (custom.isNotEmpty) return custom;
    final h = headline.trim();
    final s = subheadline.trim();
    if (h.isEmpty) return s;
    if (s.isEmpty) return h;
    return '$h. $s';
  }

  PromoScene copyWith({
    String? id,
    String? headline,
    String? subheadline,
    String? localImagePath,
    bool clearImage = false,
    int? durationSec,
    SceneLayout? sceneLayout,
    MockupAnimation? mockupAnimation,
    TextAnimation? textAnimation,
    Motion3D? motion3d,
    Effect3D? effect3d,
    String? sfx,
    String? customSfxPath,
    double? sfxVolume,
    bool? enableVoiceover,
    String? customVoiceText,
    String? voiceLanguage,
    double? voiceRate,
    double? voicePitch,
    String? voiceName,
    double? voiceVolume,
    String? customVoicePath,
    String? fontFamily,
    TextEffect? textEffect,
    TextExit? textExit,
    String? extraImage1,
    String? extraImage2,
    double? deviceSize,
    double? textSize,
    bool? hideDevice,
    int? headColor,
    int? subColor,
    double? textDx,
    double? textDy,
    double? deviceDx,
    double? deviceDy,
    int? bgStart,
    int? bgEnd,
    BgDirection? bgDir,
  }) {
    return PromoScene(
      id: id ?? this.id,
      headline: headline ?? this.headline,
      subheadline: subheadline ?? this.subheadline,
      localImagePath:
          clearImage ? null : (localImagePath ?? this.localImagePath),
      durationSec: durationSec ?? this.durationSec,
      sceneLayout: sceneLayout ?? this.sceneLayout,
      mockupAnimation: mockupAnimation ?? this.mockupAnimation,
      textAnimation: textAnimation ?? this.textAnimation,
      motion3d: motion3d ?? this.motion3d,
      effect3d: effect3d ?? this.effect3d,
      sfx: sfx ?? this.sfx,
      customSfxPath: customSfxPath ?? this.customSfxPath,
      sfxVolume: sfxVolume ?? this.sfxVolume,
      enableVoiceover: enableVoiceover ?? this.enableVoiceover,
      customVoiceText: customVoiceText ?? this.customVoiceText,
      voiceLanguage: voiceLanguage ?? this.voiceLanguage,
      voiceRate: voiceRate ?? this.voiceRate,
      voicePitch: voicePitch ?? this.voicePitch,
      voiceName: voiceName ?? this.voiceName,
      voiceVolume: voiceVolume ?? this.voiceVolume,
      customVoicePath: customVoicePath ?? this.customVoicePath,
      fontFamily: fontFamily ?? this.fontFamily,
      textEffect: textEffect ?? this.textEffect,
      textExit: textExit ?? this.textExit,
      extraImage1: extraImage1 ?? this.extraImage1,
      extraImage2: extraImage2 ?? this.extraImage2,
      deviceSize: deviceSize ?? this.deviceSize,
      textSize: textSize ?? this.textSize,
      hideDevice: hideDevice ?? this.hideDevice,
      headColor: headColor ?? this.headColor,
      subColor: subColor ?? this.subColor,
      textDx: textDx ?? this.textDx,
      textDy: textDy ?? this.textDy,
      deviceDx: deviceDx ?? this.deviceDx,
      deviceDy: deviceDy ?? this.deviceDy,
      bgStart: bgStart ?? this.bgStart,
      bgEnd: bgEnd ?? this.bgEnd,
      bgDir: bgDir ?? this.bgDir,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'headline': headline,
        'subheadline': subheadline,
        'localImagePath': localImagePath,
        'durationSec': durationSec,
        'sceneLayout': sceneLayout.name,
        'mockupAnimation': mockupAnimation.name,
        'textAnimation': textAnimation.name,
        'motion3d': motion3d.name,
        'effect3d': effect3d.name,
        'sfx': sfx,
        'customSfxPath': customSfxPath,
        'sfxVolume': sfxVolume,
        'enableVoiceover': enableVoiceover,
        'customVoiceText': customVoiceText,
        'voiceLanguage': voiceLanguage,
        'voiceRate': voiceRate,
        'voicePitch': voicePitch,
        'voiceName': voiceName,
        'voiceVolume': voiceVolume,
        'customVoicePath': customVoicePath,
        'fontFamily': fontFamily,
        'textEffect': textEffect.name,
        'textExit': textExit.name,
        'extraImage1': extraImage1,
        'extraImage2': extraImage2,
        'deviceSize': deviceSize,
        'textSize': textSize,
        'hideDevice': hideDevice,
        'headColor': headColor,
        'subColor': subColor,
        'textDx': textDx,
        'textDy': textDy,
        'deviceDx': deviceDx,
        'deviceDy': deviceDy,
        'bgStart': bgStart,
        'bgEnd': bgEnd,
        'bgDir': bgDir?.name,
      };

  static T _enumByName<T extends Enum>(
      List<T> values, String? name, T fallback) {
    if (name == null) return fallback;
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  factory PromoScene.fromMap(
    Map<String, dynamic> map, {
    SceneLayout fallbackLayout = SceneLayout.autoAlternate,
    MockupAnimation fallbackMockupAnim = MockupAnimation.tilt3d,
    TextAnimation fallbackTextAnim = TextAnimation.slideUp,
  }) {
    return PromoScene(
      id: (map['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      headline: (map['headline'] as String?) ?? 'Judul Scene',
      subheadline: (map['subheadline'] as String?) ??
          'Jelaskan fitur unggulanmu di sini',
      localImagePath: map['localImagePath'] as String?,
      durationSec: ((map['durationSec'] as int?) ?? 5).clamp(2, 30),
      sceneLayout: _enumByName(
        SceneLayout.values,
        map['sceneLayout'] as String?,
        fallbackLayout,
      ),
      mockupAnimation: _enumByName(
        MockupAnimation.values,
        map['mockupAnimation'] as String?,
        fallbackMockupAnim,
      ),
      textAnimation: _enumByName(
        TextAnimation.values,
        map['textAnimation'] as String?,
        fallbackTextAnim,
      ),
      motion3d: _enumByName(
        Motion3D.values, map['motion3d'] as String?, Motion3D.spin),
      effect3d: _enumByName(
        Effect3D.values, map['effect3d'] as String?, Effect3D.none),
      sfx: (map['sfx'] as String?) ?? 'none',
      customSfxPath: map['customSfxPath'] as String?,
      sfxVolume: ((map['sfxVolume'] as num?) ?? 0.8).toDouble(),
      enableVoiceover: (map['enableVoiceover'] as bool?) ?? false,
      customVoiceText: (map['customVoiceText'] as String?) ?? '',
      voiceLanguage: (map['voiceLanguage'] as String?) ?? 'id-ID',
      voiceRate: ((map['voiceRate'] as num?) ?? 0.48).toDouble(),
      voicePitch: ((map['voicePitch'] as num?) ?? 1.0).toDouble(),
      voiceName: (map['voiceName'] as String?) ?? '',
      voiceVolume: ((map['voiceVolume'] as num?) ?? 1.0).toDouble(),
      customVoicePath: (map['customVoicePath'] as String?) ?? '',
      fontFamily: (map['fontFamily'] as String?) ?? '',
      textEffect: _enumByName(
          TextEffect.values, map['textEffect'] as String?, TextEffect.none),
      textExit: _enumByName(
          TextExit.values, map['textExit'] as String?, TextExit.none),
      extraImage1: (map['extraImage1'] as String?) ?? '',
      extraImage2: (map['extraImage2'] as String?) ?? '',
      deviceSize: ((map['deviceSize'] as num?) ?? 1.0).toDouble(),
      textSize: ((map['textSize'] as num?) ?? 1.0).toDouble(),
      hideDevice: (map['hideDevice'] as bool?) ?? false,
      headColor: (map['headColor'] as int?) ?? 0,
      subColor: (map['subColor'] as int?) ?? 0,
      textDx: ((map['textDx'] as num?) ?? 0.0).toDouble(),
      textDy: ((map['textDy'] as num?) ?? 0.0).toDouble(),
      deviceDx: ((map['deviceDx'] as num?) ?? 0.0).toDouble(),
      deviceDy: ((map['deviceDy'] as num?) ?? 0.0).toDouble(),
      bgStart: map['bgStart'] as int?,
      bgEnd: map['bgEnd'] as int?,
      bgDir: map['bgDir'] == null
          ? null
          : _enumByName(BgDirection.values, map['bgDir'] as String?,
              BgDirection.diagonal),
    );
  }
}

class PromoConfig {
  final List<PromoScene> scenes;
  final VideoAspectRatio aspectRatio;
  final MockupType mockupType;
  final BgType bgType;
  final BgDirection bgDirection;
  final Color bgColor;
  final Color bgColorEnd;
  final Color deviceColor;
  final Color textColor;
  final int fps;
  final String musicPath; // '' = tanpa musik
  final double musicVolume;
  final bool autoDuration;
  final bool transition; // fade antar-scene
  final String ctaText; // tombol ajakan di scene terakhir
  final String logoPath; // '' = tanpa logo
  final bool logoRight;
  final bool logoLastOnly;

  const PromoConfig({
    this.scenes = const [
      PromoScene(
        id: 'scene_1',
        headline: 'Kasir POS Laundry',
        subheadline: 'Aplikasi kasir berbasis Android dengan sistem Multi-Outlet',
        durationSec: 5,
        sceneLayout: SceneLayout.textLeft,
        mockupAnimation: MockupAnimation.tilt3d,
        textAnimation: TextAnimation.slideUp,
      ),
      PromoScene(
        id: 'scene_2',
        headline: 'Pantau Semua Laporan Keuangan',
        subheadline: 'Ringkasan penjualan dan laba bersih tersaji otomatis',
        durationSec: 5,
        sceneLayout: SceneLayout.textRight,
        mockupAnimation: MockupAnimation.tilt3d,
        textAnimation: TextAnimation.fade,
      ),
    ],
    this.aspectRatio = VideoAspectRatio.landscape16x9,
    this.mockupType = MockupType.galaxyUltra,
    this.bgType = BgType.gradient,
    this.bgDirection = BgDirection.diagonal,
    this.bgColor = const Color(0xFF0E3B4F),
    this.bgColorEnd = const Color(0xFF0A1926),
    this.deviceColor = const Color(0xFF1E293B),
    this.textColor = Colors.white,
    this.fps = 30,
    this.musicPath = '',
    this.musicVolume = 0.25,
    this.autoDuration = true,
    this.transition = true,
    this.ctaText = '',
    this.logoPath = '',
    this.logoRight = true,
    this.logoLastOnly = false,
  });

  int get totalDurationSec {
    if (scenes.isEmpty) return 4;
    final sum = scenes.fold<int>(0, (acc, s) => acc + s.durationSec);
    return sum.clamp(2, 60);
  }

  int get durationMs => totalDurationSec * 1000;

  String logoFor(int index) =>
      !logoLastOnly || index == scenes.length - 1 ? logoPath : '';

  double get numericAspectRatio =>
      aspectRatio == VideoAspectRatio.portrait9x16 ? (9 / 16) : (16 / 9);

  (int width, int height) get targetResolution =>
      aspectRatio == VideoAspectRatio.portrait9x16 ? (1080, 1920) : (1920, 1080);

  PromoConfig copyWith({
    List<PromoScene>? scenes,
    VideoAspectRatio? aspectRatio,
    MockupType? mockupType,
    BgType? bgType,
    BgDirection? bgDirection,
    Color? bgColor,
    Color? bgColorEnd,
    Color? deviceColor,
    Color? textColor,
    int? fps,
    String? musicPath,
    double? musicVolume,
    bool? autoDuration,
    bool? transition,
    String? ctaText,
    String? logoPath,
    bool? logoRight,
    bool? logoLastOnly,
  }) {
    return PromoConfig(
      scenes: scenes ?? this.scenes,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      mockupType: mockupType ?? this.mockupType,
      bgType: bgType ?? this.bgType,
      bgDirection: bgDirection ?? this.bgDirection,
      bgColor: bgColor ?? this.bgColor,
      bgColorEnd: bgColorEnd ?? this.bgColorEnd,
      deviceColor: deviceColor ?? this.deviceColor,
      textColor: textColor ?? this.textColor,
      fps: fps ?? this.fps,
      musicPath: musicPath ?? this.musicPath,
      musicVolume: musicVolume ?? this.musicVolume,
      autoDuration: autoDuration ?? this.autoDuration,
      transition: transition ?? this.transition,
      ctaText: ctaText ?? this.ctaText,
      logoPath: logoPath ?? this.logoPath,
      logoRight: logoRight ?? this.logoRight,
      logoLastOnly: logoLastOnly ?? this.logoLastOnly,
    );
  }

  /// Warna awal, warna akhir, dan arah background untuk scene ke-[index].
  (Color, Color, BgDirection) backgroundFor(int index) {
    final scene = scenes[index];
    final preset = bgPresets[index % bgPresets.length];
    final from = Color(scene.bgStart ?? preset.$2);
    final to = bgType == BgType.solid ? from : Color(scene.bgEnd ?? preset.$3);
    return (from, to, scene.bgDir ?? bgDirection);
  }

  BoxDecoration decorationFor(int index) {
    final (from, to, dir) = backgroundFor(index);
    if (bgType == BgType.solid) return BoxDecoration(color: from);
    if (dir == BgDirection.tengah) {
      return BoxDecoration(
        gradient: RadialGradient(radius: 0.9, colors: [from, to]),
      );
    }

    final (begin, end) = switch (dir) {
      BgDirection.vertical => (Alignment.topCenter, Alignment.bottomCenter),
      BgDirection.horizontal => (Alignment.centerLeft, Alignment.centerRight),
      BgDirection.diagonalBalik => (Alignment.topRight, Alignment.bottomLeft),
      BgDirection.bawahAtas => (Alignment.bottomCenter, Alignment.topCenter),
      _ => (Alignment.topLeft, Alignment.bottomRight),
    };

    return BoxDecoration(
      gradient: LinearGradient(begin: begin, end: end, colors: [from, to]),
    );
  }

  Map<String, dynamic> toMap() => {
        'scenes': scenes.map((s) => s.toMap()).toList(),
        'aspectRatio': aspectRatio.name,
        'mockupType': mockupType.name,
        'bgType': bgType.name,
        'bgDirection': bgDirection.name,
        'bgColor': bgColor.toARGB32(),
        'bgColorEnd': bgColorEnd.toARGB32(),
        'deviceColor': deviceColor.toARGB32(),
        'textColor': textColor.toARGB32(),
        'fps': fps,
        'musicPath': musicPath,
        'musicVolume': musicVolume,
        'autoDuration': autoDuration,
        'transition': transition,
        'ctaText': ctaText,
        'logoPath': logoPath,
        'logoRight': logoRight,
        'logoLastOnly': logoLastOnly,
      };

  String toJson() => jsonEncode(toMap());

  factory PromoConfig.fromJson(String source) {
    final map = jsonDecode(source) as Map<String, dynamic>;
    final legacyLayout = PromoScene._enumByName(
      SceneLayout.values,
      map['sceneLayout'] as String?,
      SceneLayout.autoAlternate,
    );
    final legacyMockupAnim = PromoScene._enumByName(
      MockupAnimation.values,
      map['mockupAnimation'] as String?,
      MockupAnimation.tilt3d,
    );
    final legacyTextAnim = PromoScene._enumByName(
      TextAnimation.values,
      map['textAnimation'] as String?,
      TextAnimation.slideUp,
    );

    List<PromoScene> parsedScenes = [];
    final rawScenes = map['scenes'];
    if (rawScenes is List && rawScenes.isNotEmpty) {
      parsedScenes = rawScenes
          .where((e) => e is Map<String, dynamic>)
          .map(
            (e) => PromoScene.fromMap(
              e as Map<String, dynamic>,
              fallbackLayout: legacyLayout,
              fallbackMockupAnim: legacyMockupAnim,
              fallbackTextAnim: legacyTextAnim,
            ),
          )
          .toList();
    }

    if (parsedScenes.isEmpty) {
      parsedScenes = const PromoConfig().scenes;
    }

    return PromoConfig(
      scenes: parsedScenes,
      aspectRatio: PromoScene._enumByName(
        VideoAspectRatio.values,
        map['aspectRatio'] as String?,
        VideoAspectRatio.landscape16x9,
      ),
      mockupType: PromoScene._enumByName(
        MockupType.values,
        map['mockupType'] as String?,
        MockupType.galaxyUltra,
      ),
      bgType: PromoScene._enumByName(
        BgType.values,
        map['bgType'] as String?,
        BgType.gradient,
      ),
      bgDirection: PromoScene._enumByName(
        BgDirection.values,
        map['bgDirection'] as String?,
        BgDirection.diagonal,
      ),
      bgColor: Color((map['bgColor'] as int?) ?? 0xFF0E3B4F),
      bgColorEnd: Color((map['bgColorEnd'] as int?) ?? 0xFF0A1926),
      deviceColor: Color((map['deviceColor'] as int?) ?? 0xFF1E293B),
      textColor: Color((map['textColor'] as int?) ?? 0xFFFFFFFF),
      fps: (map['fps'] as int?) ?? 30,
      musicPath: (map['musicPath'] as String?) ?? '',
      musicVolume: ((map['musicVolume'] as num?) ?? 0.25).toDouble(),
      autoDuration: (map['autoDuration'] as bool?) ?? true,
      transition: (map['transition'] as bool?) ?? true,
      ctaText: (map['ctaText'] as String?) ?? '',
      logoPath: (map['logoPath'] as String?) ?? '',
      logoRight: (map['logoRight'] as bool?) ?? true,
      logoLastOnly: (map['logoLastOnly'] as bool?) ?? false,
    );
  }
}
