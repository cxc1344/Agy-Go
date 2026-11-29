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
