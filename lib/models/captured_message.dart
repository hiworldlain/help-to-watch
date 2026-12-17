import 'message_source.dart';

/// A raw or analyzed message captured from a monitored platform.
class CapturedMessage {
  final String id;
  final String dedupeHash;
  final MessageSource source;
  final String sourcePackage;
  final String sender;
  final String subject;
  final String body;
  final DateTime receivedAt;
  final String
  originDevice; // e.g. 'android', 'windows', 'imap', 'lan_sync', 'manual'
  final bool isUseful;
  final int importanceScore; // 0..100
  final String analysisSummary;
  final String analysisEngine; // 'local', 'ai', 'hybrid'
  final String? linkedTaskId;

  const CapturedMessage({
    required this.id,
    required this.dedupeHash,
    required this.source,
    this.sourcePackage = '',
    required this.sender,
    this.subject = '',
    required this.body,
    required this.receivedAt,
    this.originDevice = 'local',
    this.isUseful = false,
    this.importanceScore = 0,
    this.analysisSummary = '',
    this.analysisEngine = 'local',
    this.linkedTaskId,
  });

  String get fullText => subject.isEmpty ? body : '$subject\n$body';

  CapturedMessage copyWith({
    String? id,
    String? dedupeHash,
    MessageSource? source,
    String? sourcePackage,
    String? sender,
    String? subject,
    String? body,
    DateTime? receivedAt,
    String? originDevice,
    bool? isUseful,
    int? importanceScore,
    String? analysisSummary,
    String? analysisEngine,
    String? linkedTaskId,
  }) {
    return CapturedMessage(
      id: id ?? this.id,
      dedupeHash: dedupeHash ?? this.dedupeHash,
      source: source ?? this.source,
      sourcePackage: sourcePackage ?? this.sourcePackage,
      sender: sender ?? this.sender,
      subject: subject ?? this.subject,
      body: body ?? this.body,
      receivedAt: receivedAt ?? this.receivedAt,
      originDevice: originDevice ?? this.originDevice,
      isUseful: isUseful ?? this.isUseful,
      importanceScore: importanceScore ?? this.importanceScore,
      analysisSummary: analysisSummary ?? this.analysisSummary,
      analysisEngine: analysisEngine ?? this.analysisEngine,
      linkedTaskId: linkedTaskId ?? this.linkedTaskId,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'dedupe_hash': dedupeHash,
    'source': source.id,
    'source_package': sourcePackage,
    'sender': sender,
    'subject': subject,
    'body': body,
    'received_at': receivedAt.millisecondsSinceEpoch,
    'origin_device': originDevice,
    'is_useful': isUseful ? 1 : 0,
    'importance_score': importanceScore,
    'analysis_summary': analysisSummary,
    'analysis_engine': analysisEngine,
    'linked_task_id': linkedTaskId,
  };

  factory CapturedMessage.fromMap(Map<String, dynamic> map) {
    return CapturedMessage(
      id: map['id'] as String,
      dedupeHash: map['dedupe_hash'] as String? ?? '',
      source: MessageSource.fromId(map['source'] as String?),
      sourcePackage: map['source_package'] as String? ?? '',
      sender: map['sender'] as String? ?? '',
      subject: map['subject'] as String? ?? '',
      body: map['body'] as String? ?? '',
      receivedAt: DateTime.fromMillisecondsSinceEpoch(
        (map['received_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      originDevice: map['origin_device'] as String? ?? 'local',
      isUseful: ((map['is_useful'] as num?)?.toInt() ?? 0) == 1,
      importanceScore: (map['importance_score'] as num?)?.toInt() ?? 0,
      analysisSummary: map['analysis_summary'] as String? ?? '',
      analysisEngine: map['analysis_engine'] as String? ?? 'local',
      linkedTaskId: map['linked_task_id'] as String?,
    );
  }

  Map<String, dynamic> toSyncJson() => {
    'id': id,
    'dedupeHash': dedupeHash,
    'source': source.id,
    'sourcePackage': sourcePackage,
    'sender': sender,
    'subject': subject,
    'body': body,
    'receivedAtMs': receivedAt.millisecondsSinceEpoch,
    'originDevice': originDevice,
  };

  factory CapturedMessage.fromSyncJson(Map<String, dynamic> json) {
    return CapturedMessage(
      id: json['id'] as String? ?? '',
      dedupeHash: json['dedupeHash'] as String? ?? '',
      source: MessageSource.fromId(json['source'] as String?),
      sourcePackage: json['sourcePackage'] as String? ?? '',
      sender: json['sender'] as String? ?? 'Unknown',
      subject: json['subject'] as String? ?? '',
      body: json['body'] as String? ?? '',
      receivedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['receivedAtMs'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
      originDevice: json['originDevice'] as String? ?? 'lan_sync',
    );
  }
}
