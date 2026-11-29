import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:agy_client/agy_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../runtime/runtime_bridge.dart';
import '../theme/endfield_theme.dart';

const _untouched = Object();

class UiPrefs {
  const UiPrefs({this.themeMode = ThemeMode.dark, this.accent = AgySignalAccent.industrialYellow});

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

  void toggleTheme() => state = state.copyWith(
        themeMode: state.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
      );

  void setAccent(AgySignalAccent accent) => state = state.copyWith(accent: accent);
}

final uiPrefsProvider = NotifierProvider<UiPrefsNotifier, UiPrefs>(UiPrefsNotifier.new);

final hostsProvider = Provider<List<AgyHost>>((ref) => const [
      AgyHost(id: 'local-proot', name: 'local-proot', kind: AgyHostKind.localProot, endpoint: 'http://127.0.0.1:4080'),
    ]);

class ActiveHostNotifier extends Notifier<String> {
  @override
  String build() => 'local-proot';
  void select(String id) => state = id;
}

final activeHostIdProvider = NotifierProvider<ActiveHostNotifier, String>(ActiveHostNotifier.new);

class RuntimeUiState {
  const RuntimeUiState({this.status = const RuntimeStatus(phase: RuntimePhase.notInstalled), this.busy = false, this.logs = const [], this.error});

  final RuntimeStatus status;
  final bool busy;
  final List<String> logs;
  final String? error;

  RuntimeUiState copyWith({RuntimeStatus? status, bool? busy, List<String>? logs, Object? error = _untouched}) => RuntimeUiState(
        status: status ?? this.status,
        busy: busy ?? this.busy,
        logs: logs ?? this.logs,
        error: identical(error, _untouched) ? this.error : error as String?,
      );
}

class RuntimeNotifier extends Notifier<RuntimeUiState> {
  final _bridge = AgyRuntimeBridge();
  StreamSubscription<Map<Object?, Object?>>? _subscription;

  @override
  RuntimeUiState build() {
    ref.onDispose(() => _subscription?.cancel());
    _subscription = _bridge.events().listen((event) {
      if (event['type'] == 'log') {
        final line = event['line'] as String? ?? '';
        state = state.copyWith(logs: [...state.logs, line].reversed.take(240).toList().reversed.toList());
      } else if (event['type'] == 'status' && event['status'] is Map) {
        state = state.copyWith(status: RuntimeStatus.fromMap(event['status'] as Map<Object?, Object?>));
      }
    }, onError: (Object error) => state = state.copyWith(error: '$error'));
    Future.microtask(refresh);
    return const RuntimeUiState();
  }

  Future<void> refresh() async {
    try {
      final status = await _bridge.status();
      state = state.copyWith(status: status, error: null);
    } catch (error) {
      state = state.copyWith(error: '$error');
    }
  }

  Future<void> _operate(Future<void> Function() action) async {
    if (state.busy) return;
    state = state.copyWith(busy: true, error: null);
    try {
      await action();
    } catch (error) {
      state = state.copyWith(error: '$error');
    } finally {
      await refresh();
      state = state.copyWith(busy: false);
    }
  }

  Future<void> install() => _operate(_bridge.install);
  Future<void> start() => _operate(_bridge.start);
  Future<void> stop() => _operate(_bridge.stop);
  Future<void> restart() => _operate(_bridge.restart);
}

final runtimeProvider = NotifierProvider<RuntimeNotifier, RuntimeUiState>(RuntimeNotifier.new);

enum ChatEntryKind { user, assistant, tool, system, error }

class ChatEntry {
  const ChatEntry({required this.id, required this.kind, required this.text, this.status = 'done', this.toolName});

  final String id;
  final ChatEntryKind kind;
  final String text;
  final String status;
  final String? toolName;

  ChatEntry copyWith({String? text, String? status}) => ChatEntry(
        id: id,
        kind: kind,
        text: text ?? this.text,
        status: status ?? this.status,
        toolName: toolName,
      );
}

class ChatState {
  const ChatState({
    this.sessions = const [],
    this.activeSessionId,
    this.entries = const [],
    this.loading = false,
    this.sending = false,
    this.connected = false,
    this.latestSeq = 0,
    this.error,
  });

  final List<AgySession> sessions;
  final String? activeSessionId;
  final List<ChatEntry> entries;
  final bool loading;
  final bool sending;
  final bool connected;
  final int latestSeq;
  final String? error;

  AgySession? get activeSession {
    for (final session in sessions) {
      if (session.id == activeSessionId) return session;
    }
    return null;
  }

  bool get running => entries.any((entry) => entry.kind == ChatEntryKind.assistant && entry.status == 'streaming');

  ChatState copyWith({
    List<AgySession>? sessions,
    Object? activeSessionId = _untouched,
    List<ChatEntry>? entries,
    bool? loading,
    bool? sending,
    bool? connected,
    int? latestSeq,
    Object? error = _untouched,
  }) =>
      ChatState(
        sessions: sessions ?? this.sessions,
        activeSessionId: identical(activeSessionId, _untouched) ? this.activeSessionId : activeSessionId as String?,
        entries: entries ?? this.entries,
        loading: loading ?? this.loading,
        sending: sending ?? this.sending,
        connected: connected ?? this.connected,
        latestSeq: latestSeq ?? this.latestSeq,
        error: identical(error, _untouched) ? this.error : error as String?,
      );
}

class ChatController extends Notifier<ChatState> {
  late final AgyClient _client;
  StreamSubscription<AgyBridgeEvent>? _subscription;
  SharedPreferences? _prefs;
  Timer? _reconnectTimer;
  int _generation = 0;
  bool _disposed = false;
  final _assistantIndexes = <String, int>{};
  final _toolIndexes = <String, int>{};

  @override
  ChatState build() {
    _client = AgyClient(baseUrl: 'http://127.0.0.1:4080');
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      _reconnectTimer?.cancel();
      _subscription?.cancel();
      _client.close();
    });
    Future.microtask(refreshSessions);
    return const ChatState();
  }

  Future<void> refreshSessions() async {
    try {
      _prefs ??= await SharedPreferences.getInstance();
      final sessions = await _client.listSessions();
      if (_disposed) return;
      if (sessions.isEmpty) {
        _generation++;
        await _subscription?.cancel();
        state = state.copyWith(sessions: const [], activeSessionId: null, entries: const [], loading: false, connected: false, error: null);
        return;
      }
      final saved = _prefs?.getString('active_session_id');
      final requested = state.activeSessionId ?? saved;
      final selected = sessions.any((session) => session.id == requested) ? requested! : sessions.first.id;
      state = state.copyWith(sessions: sessions, error: null);
      if (selected != state.activeSessionId || (!state.connected && state.entries.isEmpty)) {
        await selectSession(selected);
      }
    } catch (error) {
      if (!_disposed) state = state.copyWith(error: '本机 bridge 尚未就绪：$error');
    }
  }

  Future<void> createNew() async {
    try {
      final session = await _client.createSession();
      if (_disposed) return;
      state = state.copyWith(sessions: [session, ...state.sessions], error: null);
      await selectSession(session.id);
    } catch (error) {
      if (!_disposed) state = state.copyWith(error: '$error');
    }
  }

  Future<void> selectSession(String id) async {
    final generation = ++_generation;
    await _subscription?.cancel();
    _reconnectTimer?.cancel();
    _assistantIndexes.clear();
    _toolIndexes.clear();
    await _prefs?.setString('active_session_id', id);
    state = state.copyWith(
      activeSessionId: id,
      entries: const [],
      loading: true,
      connected: false,
      latestSeq: 0,
      error: null,
    );
    _follow(id, generation);
  }

  void _follow(String id, int generation) {
    if (_disposed || generation != _generation) return;
    _subscription = _client.followSession(id, after: state.latestSeq).listen((event) {
      if (_disposed || generation != _generation || id != state.activeSessionId) return;
      if (event.name == 'snapshot') {
        final snapshot = AgySessionSnapshot.fromJson(event.data);
        _assistantIndexes.clear();
        _toolIndexes.clear();
        final entries = <ChatEntry>[];
        for (final engineEvent in snapshot.events) {
          _reduce(entries, engineEvent);
        }
        final sessions = state.sessions.map((session) => session.id == id ? snapshot.session : session).toList();
        state = state.copyWith(
          sessions: sessions,
          entries: entries,
          latestSeq: snapshot.latestSeq,
          loading: false,
          connected: true,
          error: null,
        );
      } else if (event.name == 'event') {
        final engineEvent = AgySessionEvent.fromJson(event.data);
        if (engineEvent.seq <= state.latestSeq) return;
        final entries = List<ChatEntry>.of(state.entries);
        _reduce(entries, engineEvent);
        state = state.copyWith(entries: entries, latestSeq: engineEvent.seq, loading: false, connected: true, error: null);
        if (engineEvent.type == 'turn.done') _updateActiveMetadata(engineEvent);
      }
    }, onError: (Object error) {
      if (_disposed || generation != _generation) return;
      state = state.copyWith(connected: false, loading: false, error: '事件流断开，正在重连：$error');
      _scheduleReconnect(id, generation);
    }, onDone: () {
      if (_disposed || generation != _generation) return;
      state = state.copyWith(connected: false);
      _scheduleReconnect(id, generation);
    });
  }

  void _scheduleReconnect(String id, int generation) {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 2), () {
      if (!_disposed && generation == _generation) _follow(id, generation);
    });
  }

  void _reduce(List<ChatEntry> entries, AgySessionEvent event) {
    switch (event.type) {
      case 'message.user':
        entries.add(ChatEntry(id: 'user:${event.turnId ?? event.seq}', kind: ChatEntryKind.user, text: event.text ?? ''));
      case 'message.delta':
        final key = event.turnId ?? 'unknown';
        final index = _assistantIndexes[key];
        if (index == null) {
          _assistantIndexes[key] = entries.length;
          entries.add(ChatEntry(id: 'assistant:$key', kind: ChatEntryKind.assistant, text: event.text ?? '', status: 'streaming'));
        } else {
          entries[index] = entries[index].copyWith(text: '${entries[index].text}${event.text ?? ''}', status: 'streaming');
        }
      case 'tool.status':
        final data = event.data;
        final key = '${event.turnId}:${data['stepIndex'] ?? event.seq}';
        final info = data['toolInfo'] as Map?;
        final detail = info?['output']?.toString().trim().isNotEmpty == true
            ? info!['output'].toString()
            : info?['parameters'] == null
                ? ''
                : jsonEncode(info!['parameters']);
        final name = data['toolName'] as String? ?? 'tool';
        final text = '${data['state'] ?? 'ACTIVE'}${detail.isEmpty ? '' : '\n$detail'}';
        final index = _toolIndexes[key];
        if (index == null) {
          _toolIndexes[key] = entries.length;
          entries.add(ChatEntry(id: 'tool:$key', kind: ChatEntryKind.tool, toolName: name, text: text, status: data['state'] as String? ?? 'ACTIVE'));
        } else {
          entries[index] = entries[index].copyWith(text: text, status: data['state'] as String?);
        }
      case 'turn.done':
        final key = event.turnId ?? 'unknown';
        final index = _assistantIndexes[key];
        final success = event.data['status'] == 'SUCCESS';
        if (index != null) entries[index] = entries[index].copyWith(status: success ? 'done' : 'error');
        if (!success) {
          entries.add(ChatEntry(
            id: 'turn-error:${event.turnId ?? event.seq}',
            kind: ChatEntryKind.error,
            text: event.data['error'] as String? ?? '任务以 ${event.data['status']} 结束',
            status: 'error',
          ));
        }
      case 'auth.required':
        entries.add(ChatEntry(id: 'auth:${event.seq}', kind: ChatEntryKind.error, text: event.data['message'] as String? ?? '需要完成官方 agy 登录', status: 'error'));
      case 'engine.diagnostic':
        entries.add(ChatEntry(id: 'diagnostic:${event.seq}', kind: ChatEntryKind.system, text: event.data['message'] as String? ?? ''));
      case 'engine.exit':
        entries.add(ChatEntry(id: 'exit:${event.seq}', kind: ChatEntryKind.error, text: 'agy 进程退出：${event.data['code'] ?? 'unknown'}', status: 'error'));
    }
  }

  void _updateActiveMetadata(AgySessionEvent event) {
    final id = state.activeSessionId;
    if (id == null) return;
    final sessions = state.sessions.map((session) {
      if (session.id != id) return session;
      return AgySession(
        id: session.id,
        conversationId: event.data['conversationId'] as String? ?? session.conversationId,
        title: session.title,
        status: event.data['status'] == 'SUCCESS' ? 'idle' : 'error',
        createdAt: session.createdAt,
        updatedAt: event.timestamp,
        lastError: event.data['error'] as String?,
      );
    }).toList();
    state = state.copyWith(sessions: sessions);
  }

  Future<void> send(String text) async {
    final prompt = text.trim();
    if (prompt.isEmpty || state.sending || state.running) return;
    try {
      if (state.activeSessionId == null) await createNew();
      final id = state.activeSessionId;
      if (id == null) return;
      state = state.copyWith(sending: true, error: null);
      final requestId = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
      await _client.sendPrompt(id, prompt, clientRequestId: requestId);
    } on AgyClientException catch (error) {
      state = state.copyWith(error: error.isBusy ? '上一轮任务仍在执行' : error.message);
    } catch (error) {
      state = state.copyWith(error: '$error');
    } finally {
      if (!_disposed) state = state.copyWith(sending: false);
    }
  }

  Future<void> cancel() async {
    final id = state.activeSessionId;
    if (id == null) return;
    try {
      await _client.cancelTurn(id);
    } catch (error) {
      state = state.copyWith(error: '$error');
    }
  }

  Future<void> startOfficialLogin() => _client.startLoginTerminal();
}

final chatProvider = NotifierProvider<ChatController, ChatState>(ChatController.new);
