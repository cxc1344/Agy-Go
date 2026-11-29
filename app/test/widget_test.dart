import 'package:agy_go/theme/endfield_theme.dart';
import 'package:agy_go/ui/widgets/industrial.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('industrial console keeps real status text readable', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAgyIndustrialTheme(brightness: Brightness.dark),
      home: const Scaffold(body: AgyPanel(child: Text('RUNTIME READY'))),
    ));
    expect(find.text('RUNTIME READY'), findsOneWidget);
    expect(Theme.of(tester.element(find.text('RUNTIME READY'))).colorScheme.primary, const Color(0xFFFFE600));
  });
}
