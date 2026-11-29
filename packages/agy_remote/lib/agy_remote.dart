library agy_remote;

import 'package:agy_client/agy_client.dart';

class AgyHostRouter {
  const AgyHostRouter();

  String resolveBaseUrl(AgyHost host) {
    return switch (host.kind) {
      AgyHostKind.localProot => 'http://127.0.0.1:4080',
      AgyHostKind.remoteControl => host.endpoint,
      AgyHostKind.sshTunnel => 'http://127.0.0.1:14080',
      AgyHostKind.cloudSandbox => host.endpoint,
    };
  }
}
