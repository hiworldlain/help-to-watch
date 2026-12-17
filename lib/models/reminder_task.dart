import 'message_source.dart';

/// How the reminder alerts the user when due.
enum AlertMode {
  call, // Full-screen incoming-call style ringing alarm + voice readout
  notice, // High-priority notification + alert chime
  silent; // Saved as remark / checklist item without ringing

  static AlertMode fromId(String? id) {
    for (final v in AlertMode.values) {
      if (v.name == id?.toLowerCase()) return v;
    }
    return AlertMode.notice;
  }
}

/// Lifecycle state of a reminder/remark task.
enum TaskStatus {
  pending,
  snoozed,
  done,
  dismissed;

  static TaskStatus fromId(String? id) {
    for (final v in TaskStatus.values) {
      if (v.name == id?.toLowerCase()) return v;
    }
    return TaskStatus.pending;
  }
}

/// Logical category tag for tasks and remarks.
enum TaskCategory {
  meeting,
  deadline,
  finance,
  travel,
  work,
  personal,
  general;

  static TaskCategory fromId(String? id) {
    for (final v in TaskCategory.values) {
      if (v.name == id?.toLowerCase()) return v;
    }
    return TaskCategory.general;
  }

  String label({bool zh = false}) {
    switch (this) {
      case TaskCategory.meeting:
        return zh ? '会议' : 'Meeting';
      case TaskCategory.deadline:
        return zh ? '截止任务' : 'Deadline';
      case TaskCategory.finance:
        return zh ? '账单/财务' : 'Finance';
      case TaskCategory.travel:
        return zh ? '出行/航班' : 'Travel';
      case TaskCategory.work:
        return zh ? '工作' : 'Work';
      case TaskCategory.personal:
        return zh ? '个人' : 'Personal';
      case TaskCategory.general:
        return zh ? '常规' : 'General';
    }
  }
}

/// An actionable reminder & remark created automatically from a message or manually by the user.
class ReminderTask {
  final String id;
  final String title;
  final String remark;
  final MessageSource source;
  final String sender;
  final String originalMessage;
  final String? sourceMessageId;
  final DateTime?
  eventTime; // The actual event/deadline time mentioned in the message
  final DateTime? triggerTime; // When the alarm/notice should ring (e.g. eventTime - leadMinutes)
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

  bool get isDueNow {
    if (!isActive || alarmTriggered || triggerTime == null) return false;
    return !triggerTime!.isAfter(DateTime.now());
  }

  ReminderTask copyWith({
    String? id,
    String? title,
    String? remark,
    MessageSource? source,
    String? sender,
    String? originalMessage,
    String? sourceMessageId,
    DateTime? eventTime,
    bool clearEventTime = false,
    DateTime? triggerTime,
    bool clearTriggerTime = false,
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
      eventTime: clearEventTime ? null : (eventTime ?? this.eventTime),
      triggerTime: clearTriggerTime ? null : (triggerTime ?? this.triggerTime),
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
    final eventMs = (map['event_time'] as num?)?.toInt();
    final triggerMs = (map['trigger_time'] as num?)?.toInt();
    return ReminderTask(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      remark: map['remark'] as String? ?? '',
      source: MessageSource.fromId(map['source'] as String?),
      sender: map['sender'] as String? ?? '',
      originalMessage: map['original_message'] as String? ?? '',
      sourceMessageId: map['source_message_id'] as String?,
      eventTime: eventMs != null
          ? DateTime.fromMillisecondsSinceEpoch(eventMs)
          : null,
      triggerTime: triggerMs != null
          ? DateTime.fromMillisecondsSinceEpoch(triggerMs)
          : null,
      alertMode: AlertMode.fromId(map['alert_mode'] as String?),
      importanceScore: (map['importance_score'] as num?)?.toInt() ?? 50,
      category: TaskCategory.fromId(map['category'] as String?),
      status: TaskStatus.fromId(map['status'] as String?),
      alarmTriggered: ((map['alarm_triggered'] as num?)?.toInt() ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (map['created_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['updated_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }
}
