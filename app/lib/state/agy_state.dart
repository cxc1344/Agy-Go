import 'package:agy_client/agy_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/endfield_theme.dart';

class UiPrefs {
  const UiPrefs({
    this.themeMode = ThemeMode.dark,
    this.accent = AgySignalAccent.lime,
  });

  final ThemeMode themeMode;
  final AgySignalAccent accent;

  UiPrefs copyWith({ThemeMode? themeMode, AgySignalAccent? accent}) => UiPrefs(
        themeMode: themeMode ?? this.themeMode,
        accent: accent ?? this.accent,
      );
}

class UiPrefsNotifier extends Notifier<UiPrefs> {
  @override
  UiPrefs build() => const UiPrefs();

  void toggleTheme() {
    state = state.copyWith(
      themeMode: state.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
    );
  }

  void setAccent(AgySignalAccent accent) {
    state = state.copyWith(accent: accent);
  }
}

final uiPrefsProvider = NotifierProvider<UiPrefsNotifier, UiPrefs>(UiPrefsNotifier.new);

final hostsProvider = Provider<List<AgyHost>>((ref) => const [
      AgyHost(id: 'local-proot', name: 'local-proot', kind: AgyHostKind.localProot, endpoint: 'http://127.0.0.1:4080'),
      AgyHost(id: 'remote-mac', name: 'macbook-studio', kind: AgyHostKind.remoteControl, endpoint: 'https://antigravity.google.com'),
      AgyHost(id: 'cloud-sandbox', name: 'cloud-sandbox', kind: AgyHostKind.cloudSandbox, endpoint: 'https://antigravity.google.com/remote-agents'),
    ]);

class ActiveHostNotifier extends Notifier<String> {
  @override
  String build() => 'remote-mac';
  void select(String id) => state = id;
}

final activeHostIdProvider = NotifierProvider<ActiveHostNotifier, String>(ActiveHostNotifier.new);
