import 'package:flutter/material.dart';
import 'screens/project_list_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PromoVideoStudioApp());
}

class PromoVideoStudioApp extends StatelessWidget {
  const PromoVideoStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Promo Video Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1D4ED8),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const ProjectListScreen(),
    );
  }
}
