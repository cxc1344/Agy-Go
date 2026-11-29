import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/agy_state.dart';
import 'theme/endfield_theme.dart';
import 'ui/shell/home_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: AgyGoApp()));
}

class AgyGoApp extends ConsumerWidget {
  const AgyGoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(uiPrefsProvider);
    return MaterialApp(
      title: 'Agy-Go',
      debugShowCheckedModeBanner: false,
      theme: buildAgyIndustrialTheme(brightness: Brightness.light, accent: prefs.accent),
      darkTheme: buildAgyIndustrialTheme(brightness: Brightness.dark, accent: prefs.accent),
      themeMode: prefs.themeMode,
      home: const AgyHomeScreen(),
    );
  }
}
