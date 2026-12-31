import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/promo_config.dart';
import '../models/promo_project.dart';
import 'promo_editor_screen.dart';

class ProjectListScreen extends StatefulWidget {
  const ProjectListScreen({super.key});

  @override
  State<ProjectListScreen> createState() => _ProjectListScreenState();
}

class _ProjectListScreenState extends State<ProjectListScreen> {
  static const String _projectsKey = 'promo_video_studio_projects_v1';
  static const List<String> _legacyDraftKeys = [
    'promo_video_studio_draft_v3',
    'promo_video_studio_draft_v2',
    'promo_video_studio_draft_v1',
  ];

  List<PromoProject> _projects = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  Future<void> _loadProjects() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getString(_projectsKey);

    List<PromoProject> loaded = [];
    if (rawList != null && rawList.isNotEmpty) {
      try {
        loaded = PromoProject.decodeList(rawList);
      } catch (_) {}
    }

    // Jika belum ada daftar project, migrasi otomatis dari draft lama
    if (loaded.isEmpty) {
      PromoConfig? legacyConfig;
      for (final key in _legacyDraftKeys) {
        final raw = prefs.getString(key);
        if (raw != null && raw.isNotEmpty) {
          try {
            legacyConfig = PromoConfig.fromJson(raw);
            break;
          } catch (_) {}
        }
      }

      if (legacyConfig != null) {
        loaded = [
          PromoProject(
            id: 'proj_${DateTime.now().millisecondsSinceEpoch}',
            name: legacyConfig.scenes.isNotEmpty
                ? legacyConfig.scenes.first.headline
                : 'Project Utama',
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
            config: legacyConfig,
          ),
        ];
        await prefs.setString(_projectsKey, PromoProject.encodeList(loaded));
      }
    }

    loaded.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));

    if (!mounted) return;
    setState(() {
      _projects = loaded;
      _isLoading = false;
    });
  }

  Future<void> _saveProjects() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_projectsKey, PromoProject.encodeList(_projects));
  }

  Future<void> _openEditor(PromoProject project) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PromoEditorScreen(
          projectName: project.name,
          initialConfig: project.config,
          onConfigChanged: (updatedConfig) async {
            final idx = _projects.indexWhere((p) => p.id == project.id);
            if (idx == -1) return;
            _projects[idx] = _projects[idx].copyWith(
              config: updatedConfig,
              updatedAtMs: DateTime.now().millisecondsSinceEpoch,
            );
            await _saveProjects();
          },
        ),
      ),
    );

    if (!mounted) return;
    setState(() {
      _projects.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    });
  }

  Future<void> _createProject() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Project Baru'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama Project',
            hintText: 'Contoh: Promo Kasir POS',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Buat'),
          ),
        ],
      ),
    );

    if (name == null) return;
    final finalName = name.isEmpty ? 'Project ${_projects.length + 1}' : name;

    final newProject = PromoProject(
      id: 'proj_${DateTime.now().millisecondsSinceEpoch}',
      name: finalName,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      config: const PromoConfig(),
    );

    setState(() {
      _projects.insert(0, newProject);
    });
    await _saveProjects();
    if (!mounted) return;
    await _openEditor(newProject);
  }

  Future<void> _renameProject(PromoProject project) async {
    final controller = TextEditingController(text: project.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ganti Nama Project'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nama Project',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    if (newName == null || newName.isEmpty) return;
    final idx = _projects.indexWhere((p) => p.id == project.id);
    if (idx == -1) return;

    setState(() {
      _projects[idx] = _projects[idx].copyWith(
        name: newName,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _projects.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    });
    await _saveProjects();
  }

  Future<void> _duplicateProject(PromoProject project) async {
    final copy = PromoProject(
      id: 'proj_${DateTime.now().millisecondsSinceEpoch}',
      name: '${project.name} (Salinan)',
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      config: project.config,
    );
    setState(() {
      _projects.insert(0, copy);
    });
    await _saveProjects();
  }

  Future<void> _deleteProject(PromoProject project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Project?'),
        content: Text('Project "${project.name}" akan dihapus permanen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    setState(() {
      _projects.removeWhere((p) => p.id == project.id);
    });
    await _saveProjects();
  }

  String _formatDate(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/${dt.year} $h:$min';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset(
                'assets/app_icon.png',
                width: 30,
                height: 30,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            const Text('Promo Video Studio'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createProject,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Project Baru'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _projects.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.video_library_outlined,
                          size: 64,
                          color: Colors.grey[500],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Belum ada project',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Ketuk "Project Baru" untuk mulai membuat video promo aplikasi.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey[400]),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  itemCount: _projects.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final project = _projects[index];
                    final firstScene = project.config.scenes.isNotEmpty
                        ? project.config.scenes.first
                        : null;
                    final imgPath = firstScene?.localImagePath;
                    final hasImg =
                        imgPath != null && File(imgPath).existsSync();
                    final ratioLabel = project.config.aspectRatio ==
                            VideoAspectRatio.landscape16x9
                        ? '16:9'
                        : '9:16';

                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _openEditor(project),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Container(
                                width: 52,
                                height: 74,
                                decoration: project.config
                                    .decorationFor(0)
                                    .copyWith(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: hasImg
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(5),
                                        child: Image.file(
                                          File(imgPath),
                                          width: 36,
                                          height: 60,
                                          fit: BoxFit.cover,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.phone_android_rounded,
                                        color: Colors.white70,
                                        size: 24,
                                      ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      project.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${project.config.scenes.length} scene • ${project.config.totalDurationSec} dtk • $ratioLabel',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey[400],
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Diubah: ${_formatDate(project.updatedAtMs)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey[500],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (action) {
                                  if (action == 'rename') {
                                    _renameProject(project);
                                  } else if (action == 'duplicate') {
                                    _duplicateProject(project);
                                  } else if (action == 'delete') {
                                    _deleteProject(project);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'rename',
                                    child: Text('Ganti Nama'),
                                  ),
                                  PopupMenuItem(
                                    value: 'duplicate',
                                    child: Text('Duplikat'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Hapus'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
