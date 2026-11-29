import 'dart:async';
import 'package:flutter/services.dart';

enum RuntimePhase { notInstalled, installing, stopped, starting, running, error }

class RuntimeStatus {
  const RuntimeStatus({
    required this.phase,
    this.bridgeUrl = 'http://127.0.0.1:4080',
    this.remoteControlActive = false,
    this.message = '',
  });

  final RuntimePhase phase;
  final String bridgeUrl;
  final bool remoteControlActive;
  final String message;

  factory RuntimeStatus.fromMap(Map<Object?, Object?> map) {
    final raw = (map['phase'] as String?) ?? 'stopped';
    final phase = RuntimePhase.values.firstWhere(
      (p) => p.name == raw,
      orElse: () => RuntimePhase.stopped,
    );
    return RuntimeStatus(
      phase: phase,
      bridgeUrl: (map['bridgeUrl'] as String?) ?? 'http://127.0.0.1:4080',
      remoteControlActive: (map['remoteControlActive'] as bool?) ?? false,
      message: (map['message'] as String?) ?? '',
    );
  }
}

/// Platform channel bridge to Android Kotlin PRoot Ubuntu + agy CLI runtime.
class AgyRuntimeBridge {
  static const _method = MethodChannel('agy/runtime');
  static const _events = EventChannel('agy/runtime/events');

  Future<RuntimeStatus> status() async {
    final res = await _method.invokeMapMethod<Object?, Object?>('status');
    return RuntimeStatus.fromMap(res ?? const {});
  }

  Future<void> installRootfs(String archivePath) =>
      _method.invokeMethod<void>('install', {'archivePath': archivePath});

  Future<void> start({bool enableRemoteControl = true}) =>
      _method.invokeMethod<void>('start', {'remoteControl': enableRemoteControl});

  Future<void> stop() => _method.invokeMethod<void>('stop');

  Future<void> restart({bool enableRemoteControl = true}) =>
      _method.invokeMethod<void>('restart', {'remoteControl': enableRemoteControl});

  Stream<Map<Object?, Object?>> events() =>
      _events.receiveBroadcastStream().cast<Map<Object?, Object?>>();
}
