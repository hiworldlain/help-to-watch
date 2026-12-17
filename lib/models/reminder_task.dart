import 'message_source.dart';

/// How the reminder alerts the user when due.
enum AlertMode {
  call, // Full-screen incoming-call style ringing alarm + voice readout
  notice, // High-priority notification + alert chime
  silent; // Saved as remark / checklist item without ringing

  static AlertMode fromId(String? id) => _byName(values, id) ?? notice;
}

/// Lifecycle state of a reminder/remark task.
enum TaskStatus {
  pending,
  snoozed,
  done,
  dismissed;

  static TaskStatus fromId(String? id) => _byName(values, id) ?? pending;
}

/// Logical category tag for tasks and remarks.
enum TaskCategory {
  meeting('Meeting', '会议'),
  deadline('Deadline', '截止任务'),
  finance('Finance', '账单/财务'),
  travel('Travel', '出行/航班'),
  work('Work', '工作'),
  personal('Personal', '个人'),
  general('General', '常规');

  final String _en;
  final String _zh;

  const TaskCategory(this._en, this._zh);

  static TaskCategory fromId(String? id) => _byName(values, id) ?? general;

  String label({bool zh = false}) => zh ? _zh : _en;
}

T? _byName<T extends Enum>(List<T> values, String? id) =>
    values.where((v) => v.name == id?.toLowerCase()).firstOrNull;

/// An actionable reminder & remark created automatically from a message or manually by the user.
class ReminderTask {
  final String id;
  final String title;
  final String remark;
  final MessageSource source;
  final String sender;
  final String originalMessage;
  final String? sourceMessageId;

  /// The event or deadline the message mentions.
  final DateTime? eventTime;

  /// When the alarm or notice rings (usually [eventTime] minus the lead time).
  final DateTime? triggerTime;
  final AlertMode alertMode;
  final int importanceScore; // 0..100
  final TaskCategory category;
  final TaskStatus status;
  final bool alarmTriggered;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ReminderTask({
    required this.id,
    required this.title,
    this.remark = '',
    required this.source,
    this.sender = '',
    this.originalMessage = '',
    this.sourceMessageId,
    this.eventTime,
    this.triggerTime,
    this.alertMode = AlertMode.notice,
    this.importanceScore = 50,
    this.category = TaskCategory.general,
    this.status = TaskStatus.pending,
    this.alarmTriggered = false,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isActive =>
      status == TaskStatus.pending || status == TaskStatus.snoozed;

  ReminderTask copyWith({
    String? id,
    String? title,
    String? remark,
    MessageSource? source,
    String? sender,
    String? originalMessage,
    String? sourceMessageId,
    DateTime? eventTime,
    DateTime? triggerTime,
    AlertMode? alertMode,
    int? importanceScore,
    TaskCategory? category,
    TaskStatus? status,
    bool? alarmTriggered,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ReminderTask(
      id: id ?? this.id,
      title: title ?? this.title,
      remark: remark ?? this.remark,
      source: source ?? this.source,
      sender: sender ?? this.sender,
      originalMessage: originalMessage ?? this.originalMessage,
      sourceMessageId: sourceMessageId ?? this.sourceMessageId,
      eventTime: eventTime ?? this.eventTime,
      triggerTime: triggerTime ?? this.triggerTime,
      alertMode: alertMode ?? this.alertMode,
      importanceScore: importanceScore ?? this.importanceScore,
      category: category ?? this.category,
      status: status ?? this.status,
      alarmTriggered: alarmTriggered ?? this.alarmTriggered,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'remark': remark,
    'source': source.id,
    'sender': sender,
    'original_message': originalMessage,
    'source_message_id': sourceMessageId,
    'event_time': eventTime?.millisecondsSinceEpoch,
    'trigger_time': triggerTime?.millisecondsSinceEpoch,
    'alert_mode': alertMode.name,
    'importance_score': importanceScore,
    'category': category.name,
    'status': status.name,
    'alarm_triggered': alarmTriggered ? 1 : 0,
    'created_at': createdAt.millisecondsSinceEpoch,
    'updated_at': updatedAt.millisecondsSinceEpoch,
  };

  factory ReminderTask.fromMap(Map<String, dynamic> map) {
    DateTime? time(String key) => switch ((map[key] as num?)?.toInt()) {
      final ms? => DateTime.fromMillisecondsSinceEpoch(ms),
      null => null,
    };
    return ReminderTask(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      remark: map['remark'] as String? ?? '',
      source: MessageSource.fromId(map['source'] as String?),
      sender: map['sender'] as String? ?? '',
      originalMessage: map['original_message'] as String? ?? '',
      sourceMessageId: map['source_message_id'] as String?,
      eventTime: time('event_time'),
      triggerTime: time('trigger_time'),
      alertMode: AlertMode.fromId(map['alert_mode'] as String?),
      importanceScore: (map['importance_score'] as num?)?.toInt() ?? 50,
      category: TaskCategory.fromId(map['category'] as String?),
      status: TaskStatus.fromId(map['status'] as String?),
      alarmTriggered: ((map['alarm_triggered'] as num?)?.toInt() ?? 0) == 1,
      createdAt: time('created_at') ?? DateTime.now(),
      updatedAt: time('updated_at') ?? DateTime.now(),
    );
  }
}
