import 'package:material_ui/material_ui.dart';

import 'services/app_controller.dart';
import 'ui/home_shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController();
  await controller.init();
  runApp(HelpToWatchApp(controller: controller));
}

class HelpToWatchApp extends StatelessWidget {
  final AppController controller;

  const HelpToWatchApp({super.key, required this.controller});

  ThemeMode _resolveThemeMode(String mode) {
    return switch (mode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return MaterialApp(
          title: controller.settings.isZh
              ? '帮我看 Help to Watch'
              : 'Help to Watch',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(),
          darkTheme: AppTheme.darkTheme(),
          themeMode: _resolveThemeMode(controller.settings.themeMode),
          home: HomeShell(controller: controller),
        );
      },
    );
  }
}
