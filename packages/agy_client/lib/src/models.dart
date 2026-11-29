enum AgyHostKind { localProot, remoteControl, sshTunnel, cloudSandbox }
enum CognitiveMode { planning, fast }
enum ReviewDecision { approve, requestChanges }

class AgyHost {
  const AgyHost({
    required this.id,
    required this.name,
    required this.kind,
    required this.endpoint,
  });

  final String id;
  final String name;
  final AgyHostKind kind;
  final String endpoint;
}

class AgyHealth {
  const AgyHealth({
    required this.ready,
    required this.agyAvailable,
    required this.bootstrapState,
    required this.message,
    required this.activeSessions,
  });

  final bool ready;
  final bool agyAvailable;
  final String bootstrapState;
  final String message;
  final int activeSessions;

  factory AgyHealth.fromJson(Map<String, Object?> json) {
    final bootstrap = json['bootstrap'] as Map<Object?, Object?>? ?? const {};
    return AgyHealth(
      ready: json['ready'] == true,
      agyAvailable: json['agyAvailable'] == true,
      bootstrapState: bootstrap['state'] as String? ?? 'unknown',
      message: bootstrap['message'] as String? ?? '',
      activeSessions: json['activeSessions'] as int? ?? 0,
    );
  }
}

class AgySession {
  const AgySession({
    required this.id,
    required this.conversationId,
    required this.title,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.lastError,
  });

  final String id;
  final String? conversationId;
  final String title;
  final String status;
  final String createdAt;
  final String updatedAt;
  final String? lastError;

  factory AgySession.fromJson(Map<String, Object?> json) => AgySession(
        id: json['id'] as String? ?? '',
        conversationId: json['conversationId'] as String?,
        title: json['title'] as String? ?? '新建任务',
        status: json['status'] as String? ?? 'idle',
        createdAt: json['createdAt'] as String? ?? '',
        updatedAt: json['updatedAt'] as String? ?? '',
        lastError: json['lastError'] as String?,
      );
}

class AgySessionEvent {
  const AgySessionEvent({
    required this.seq,
    required this.sessionId,
    required this.type,
    required this.timestamp,
    required this.data,
  });

  final int seq;
  final String sessionId;
  final String type;
  final String timestamp;
  final Map<String, Object?> data;

  String? get turnId => data['turnId'] as String?;
  String? get text => data['text'] as String?;

  factory AgySessionEvent.fromJson(Map<String, Object?> json) => AgySessionEvent(
        seq: json['seq'] as int? ?? 0,
        sessionId: json['sessionId'] as String? ?? '',
        type: json['type'] as String? ?? 'unknown',
        timestamp: json['timestamp'] as String? ?? '',
        data: Map<String, Object?>.from(json),
      );
}

class AgySessionSnapshot {
  const AgySessionSnapshot({
    required this.session,
    required this.events,
    required this.latestSeq,
    required this.hasMore,
  });

  final AgySession session;
  final List<AgySessionEvent> events;
  final int latestSeq;
  final bool hasMore;

  factory AgySessionSnapshot.fromJson(Map<String, Object?> json) => AgySessionSnapshot(
        session: AgySession.fromJson(Map<String, Object?>.from(json['session'] as Map)),
        events: (json['events'] as List? ?? const [])
            .map((event) => AgySessionEvent.fromJson(Map<String, Object?>.from(event as Map)))
            .toList(),
        latestSeq: json['latestSeq'] as int? ?? 0,
        hasMore: json['hasMore'] == true,
      );
}

class AgyPromptAccepted {
  const AgyPromptAccepted({required this.sessionId, required this.turnId, required this.duplicate});

  final String sessionId;
  final String turnId;
  final bool duplicate;

  factory AgyPromptAccepted.fromJson(Map<String, Object?> json) => AgyPromptAccepted(
        sessionId: json['sessionId'] as String? ?? '',
        turnId: json['turnId'] as String? ?? '',
        duplicate: json['duplicate'] == true,
      );
}

class AgyBridgeEvent {
  const AgyBridgeEvent({required this.name, required this.data});

  final String name;
  final Map<String, Object?> data;
}
