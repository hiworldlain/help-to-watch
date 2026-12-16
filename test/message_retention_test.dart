import 'package:flutter_test/flutter_test.dart';
import 'package:help_to_watch/models/message_source.dart';
import 'package:help_to_watch/services/app_controller.dart';

void main() {
  test('old captured messages are pruned, reminder-linked ones are kept', () async {
    final c = AppController();
    await c.init(inMemory: true);
    final now = DateTime.now();

    // Noise from 200 days ago: no reminder, should be removed.
    await c.ingestRawMessage(
      source: MessageSource.wechat,
      sender: 'Shop',
      body: 'Big sale this weekend, 50% off everything',
      receivedAt: now.subtract(const Duration(days: 200)),
    );
    // Useful message from 200 days ago that created a reminder: kept.
    final linked = await c.ingestRawMessage(
      source: MessageSource.wechat,
      sender: 'Manager Lin',
      body: 'Urgent meeting tomorrow at 3pm, please bring the Q4 deck!',
      receivedAt: now.subtract(const Duration(days: 200)),
    );
    // Recent message: kept.
    await c.ingestRawMessage(
      source: MessageSource.whatsapp,
      sender: 'Amy',
      body: 'Lunch?',
      receivedAt: now.subtract(const Duration(days: 2)),
    );
    expect(c.messages.length, 3);
    expect(linked?.linkedTaskId, isNotNull);

    final removed = c.pruneOldMessages(now: now);

    expect(removed, 1);
    expect(c.messages.length, 2);
    expect(c.messages.any((m) => m.id == linked!.id), isTrue);

    // "Forever" keeps everything.
    await c.updateSettings(c.settings.copyWith(messageRetentionDays: 0));
    expect(c.pruneOldMessages(now: now.add(const Duration(days: 999))), 0);
    c.dispose();
  });
}
