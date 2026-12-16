import 'package:material_ui/material_ui.dart';

import '../../l10n/app_strings.dart';
import '../../models/message_source.dart';
import '../../services/app_controller.dart';
import '../theme.dart';

/// Interactive modal allowing users to paste any real message (or tap EN/中文
/// samples from WeChat, QQ, WhatsApp, Instagram, Facebook, Gmail) to test
/// the hybrid analyzer and immediately create a reminder & remark.
class MessageTesterSheet extends StatefulWidget {
  final AppController controller;

  const MessageTesterSheet({super.key, required this.controller});

  static Future<void> show(BuildContext context, AppController controller) {
    return showDialog<void>(
      context: context,
      builder: (_) => MessageTesterSheet(controller: controller),
    );
  }

  @override
  State<MessageTesterSheet> createState() => _MessageTesterSheetState();
}

class _MessageTesterSheetState extends State<MessageTesterSheet> {
  MessageSource _source = MessageSource.wechat;
  final _senderCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  bool _analyzing = false;

  @override
  void dispose() {
    _senderCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  void _applySample({
    required MessageSource source,
    required String sender,
    required String body,
  }) {
    setState(() {
      _source = source;
      _senderCtrl.text = sender;
      _bodyCtrl.text = body;
    });
  }

  Future<void> _runAnalysis() async {
    final body = _bodyCtrl.text.trim();
    if (body.isEmpty) return;
    setState(() => _analyzing = true);
    try {
      await widget.controller.ingestRawMessage(
        source: _source,
        sender: _senderCtrl.text.trim().isEmpty
            ? _source.label(zh: widget.controller.settings.isZh)
            : _senderCtrl.text.trim(),
        body: body,
        originDevice: 'manual_paste',
        skipDedupe: true,
      );
      if (mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final zh = widget.controller.settings.isZh;
    final s = S(zh);

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.auto_awesome_rounded,
            color: AppColors.of(context).accent,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(s.testerTitle)),
        ],
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                s.testerSubtitle,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Text(
                s.sampleMessages,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    avatar: Icon(
                      MessageSource.wechat.icon,
                      size: 16,
                      color: MessageSource.wechat.brandColor,
                    ),
                    label: Text(zh ? '微信：明天下午3点半开会' : 'WeChat (中文 Meeting)'),
                    onPressed: () => _applySample(
                      source: MessageSource.wechat,
                      sender: '张总监 (工作群)',
                      body: '紧急提醒：明天下午三点半腾讯会议评审新方案，务必提前准备好PPT并准时参加！',
                    ),
                  ),
                  ActionChip(
                    avatar: Icon(
                      MessageSource.whatsapp.icon,
                      size: 16,
                      color: MessageSource.whatsapp.brandColor,
                    ),
                    label: const Text('WhatsApp (Deadline)'),
                    onPressed: () => _applySample(
                      source: MessageSource.whatsapp,
                      sender: 'Sarah (Client)',
                      body: 'Urgent: Please submit the final signed contract by tomorrow at 2:30pm before our investor call.',
                    ),
                  ),
                  ActionChip(
                    avatar: Icon(
                      MessageSource.email.icon,
                      size: 16,
                      color: MessageSource.email.brandColor,
                    ),
                    label: const Text('Gmail (Flight)'),
                    onPressed: () => _applySample(
                      source: MessageSource.email,
                      sender: 'Delta Airlines',
                      body: 'Flight DL892 boarding starts in 2 hours at Gate B14. Please complete check-in immediately.',
                    ),
                  ),
                  ActionChip(
                    avatar: Icon(
                      MessageSource.qq.icon,
                      size: 16,
                      color: MessageSource.qq.brandColor,
                    ),
                    label: Text(zh ? 'QQ：验证码噪音测试' : 'QQ (OTP Noise Test)'),
                    onPressed: () => _applySample(
                      source: MessageSource.qq,
                      sender: 'QQ安全中心',
                      body: '您的登录验证码为 482910，5分钟内有效，请勿泄露给他人。',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<MessageSource>(
                      initialValue: _source,
                      decoration: InputDecoration(labelText: s.sourceLabel),
                      items: MessageSource.monitorableSources
                          .map(
                            (src) => DropdownMenuItem(
                              value: src,
                              child: Text(src.label(zh: zh)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _source = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _senderCtrl,
                      decoration: InputDecoration(labelText: s.senderLabel),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bodyCtrl,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: s.messageBodyLabel,
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _analyzing ? null : () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton.icon(
          onPressed: _analyzing ? null : _runAnalysis,
          icon: _analyzing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.radar_rounded, size: 18),
          label: Text(s.analyzeNow),
        ),
      ],
    );
  }
}
