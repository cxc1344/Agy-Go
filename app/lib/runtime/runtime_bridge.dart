import 'dart:async';

import 'package:flutter/services.dart';

enum RuntimePhase { notInstalled, installing, stopped, starting, running, stopping, error }

class RuntimeStatus {
  const RuntimeStatus({
    required this.phase,
    this.bridgeUrl = 'http://127.0.0.1:4080',
    this.remoteControlActive = false,
    this.message = '',
    this.progress = 0,
    this.progressTotal = 0,
    this.installedVersion,
    this.bundledVersion,
    this.abi,
    this.engineReady = false,
    this.authState = 'unknown',
    this.pid,
  });

  final RuntimePhase phase;
  final String bridgeUrl;
  final bool remoteControlActive;
  final String message;
  final int progress;
  final int progressTotal;
  final String? installedVersion;
  final String? bundledVersion;
  final String? abi;
  final bool engineReady;
  final String authState;
  final int? pid;

  double? get installFraction => progressTotal > 0 ? (progress / progressTotal).clamp(0, 1).toDouble() : null;

  factory RuntimeStatus.fromMap(Map<Object?, Object?> map) {
    final raw = (map['phase'] as String?) ?? 'stopped';
    final phase = RuntimePhase.values.firstWhere((value) => value.name == raw, orElse: () => RuntimePhase.error);
    return RuntimeStatus(
      phase: phase,
      bridgeUrl: (map['bridgeUrl'] as String?) ?? 'http://127.0.0.1:4080',
      remoteControlActive: (map['remoteControlActive'] as bool?) ?? false,
      message: (map['message'] as String?) ?? '',
      progress: (map['progress'] as num?)?.toInt() ?? 0,
      progressTotal: (map['progressTotal'] as num?)?.toInt() ?? 0,
      installedVersion: map['installedVersion'] as String?,
      bundledVersion: map['bundledVersion'] as String?,
      abi: map['abi'] as String?,
      engineReady: (map['engineReady'] as bool?) ?? false,
      authState: (map['authState'] as String?) ?? 'unknown',
      pid: (map['pid'] as num?)?.toInt(),
    );
  }
}

class AgyRuntimeBridge {
  static const _method = MethodChannel('agy/runtime');
  static const _events = EventChannel('agy/runtime/events');

  Future<RuntimeStatus> status() async {
    final result = await _method.invokeMapMethod<Object?, Object?>('status');
    return RuntimeStatus.fromMap(result ?? const {});
  }

  Future<void> install() => _method.invokeMethod<void>('install');

  Future<void> installRootfs([String? archivePath]) => install();

  Future<void> start({bool enableRemoteControl = false}) => _method.invokeMethod<void>('start');

  Future<void> stop() => _method.invokeMethod<void>('stop');

  Future<void> restart({bool enableRemoteControl = false}) => _method.invokeMethod<void>('restart');

  Stream<Map<Object?, Object?>> events() => _events.receiveBroadcastStream().cast<Map<Object?, Object?>>();
}
