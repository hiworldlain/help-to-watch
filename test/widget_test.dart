import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/main.dart';
import 'package:help_to_watch/services/app_controller.dart';

void main() {
  testWidgets('HelpToWatchApp renders dashboard, toggles EN/中文, and rings Call-Style Alarm',
      (WidgetTester tester) async {
    final controller = AppController();
    await controller.init(inMemory: true);
    addTearDown(controller.dispose);

    await tester.binding.setSurfaceSize(const Size(1280, 800));
    await tester.pumpWidget(HelpToWatchApp(controller: controller));
    await tester.pumpAndSettle();

    // Verify English default UI renders cleanly
    expect(find.text('Help to Watch'), findsWidgets);
    expect(find.text('Test Call Alarm'), findsOneWidget);

    // Trigger Call-Style Alarm overlay and verify controls appear
    await tester.tap(find.text('Test Call Alarm'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('HELP TO WATCH · IMPORTANT REMINDER CALL'), findsOneWidget);
    expect(find.text('Accept & Mark Done'), findsOneWidget);

    // Accept and dismiss call alarm overlay
    await tester.tap(find.text('Accept & Mark Done'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('HELP TO WATCH · IMPORTANT REMINDER CALL'), findsNothing);

    // Switch live to Simplified Chinese via the navigation rail button
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(find.text('帮我看 Help to Watch'), findsWidgets);
    expect(find.text('体验来电提醒'), findsOneWidget);
  });
}
