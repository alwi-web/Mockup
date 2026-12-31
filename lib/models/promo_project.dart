import 'dart:convert';
import 'promo_config.dart';

class PromoProject {
  final String id;
  final String name;
  final int updatedAtMs;
  final PromoConfig config;

  const PromoProject({
    required this.id,
    required this.name,
    required this.updatedAtMs,
    required this.config,
  });

  PromoProject copyWith({
    String? id,
    String? name,
    int? updatedAtMs,
    PromoConfig? config,
  }) {
    return PromoProject(
      id: id ?? this.id,
      name: name ?? this.name,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      config: config ?? this.config,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'updatedAtMs': updatedAtMs,
        'config': config.toMap(),
      };

  factory PromoProject.fromMap(Map<String, dynamic> map) {
    final rawConfig = map['config'];
    PromoConfig parsedConfig = const PromoConfig();
    if (rawConfig is Map<String, dynamic>) {
      parsedConfig = PromoConfig.fromJson(jsonEncode(rawConfig));
    }

    return PromoProject(
      id: (map['id'] as String?) ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: (map['name'] as String?) ?? 'Project Tanpa Nama',
      updatedAtMs: (map['updatedAtMs'] as int?) ??
          DateTime.now().millisecondsSinceEpoch,
      config: parsedConfig,
    );
  }

  static String encodeList(List<PromoProject> projects) {
    return jsonEncode(projects.map((p) => p.toMap()).toList());
  }

  static List<PromoProject> decodeList(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .where((e) => e is Map<String, dynamic>)
        .map((e) => PromoProject.fromMap(e as Map<String, dynamic>))
        .toList();
  }
}
