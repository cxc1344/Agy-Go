import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/agy_state.dart';
import '../chat/official_login_page.dart';
import '../runtime/runtime_page.dart';
import '../web/agy_web_view_page.dart';
import '../widgets/industrial.dart';
import 'sessions_drawer.dart';

class AgyHomeScreen extends ConsumerStatefulWidget {
  const AgyHomeScreen({super.key});

  static const double adaptiveBreakpoint = 900;

  @override
  ConsumerState<AgyHomeScreen> createState() => _AgyHomeScreenState();
}

class _AgyHomeScreenState extends ConsumerState<AgyHomeScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _webMode = false;
  bool _atBottom = true;
  int _contentSignature = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      _atBottom = _scroll.position.pixels >= _scroll.position.maxScrollExtent - 140;
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final chat = ref.read(chatProvider);
    if (chat.sending || chat.running) return;
    _input.clear();
    _atBottom = true;
    ref.read(chatProvider.notifier).send(text);
  }

  void _openRuntime() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RuntimePage(onOpenLogin: _openLogin)));
  }

  void _openLogin() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OfficialLoginPage()));
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(chatProvider);
    final runtime = ref.watch(runtimeProvider).status;
    final tokens = agyTokens(context);
    final signature = chat.entries.fold<int>(chat.entries.length, (sum, entry) => sum + entry.text.length + entry.status.length);
    if (signature != _contentSignature) {
      _contentSignature = signature;
      if (_atBottom) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
        });
      }
    }

    final center = _webMode
        ? AgyWebViewPage(onBackToNative: () => setState(() => _webMode = false))
        : _NativeChat(
            scroll: _scroll,
            input: _input,
            onSend: _send,
            onOpenRuntime: _openRuntime,
            onOpenLogin: _openLogin,
          );

    final appBar = AppBar(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(chat.activeSession?.title ?? 'Agy-Go // 新任务', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          Text(runtime.engineReady ? 'LOCAL PROOT / READY' : 'LOCAL PROOT / ${runtime.phase.name.toUpperCase()}',
              style: TextStyle(color: runtime.engineReady ? tokens.ok : tokens.ink2, fontSize: 10, fontFamily: 'monospace', letterSpacing: .7)),
        ],
      ),
      actions: [
        IconButton(onPressed: _openRuntime, icon: Icon(Icons.memory, color: runtime.engineReady ? tokens.ok : tokens.ink2), tooltip: '本机运行时'),
        IconButton(onPressed: () => setState(() => _webMode = !_webMode), icon: const Icon(Icons.public), tooltip: _webMode ? '切回原生' : '官方网页版'),
        IconButton(onPressed: () => ref.read(uiPrefsProvider.notifier).toggleTheme(), icon: const Icon(Icons.contrast), tooltip: '切换深浅表面'),
      ],
    );

    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= AgyHomeScreen.adaptiveBreakpoint) {
        return Scaffold(
          appBar: appBar,
          body: Row(
            children: [
              SizedBox(width: 280, child: SessionsDrawer(onSelect: () {})),
              VerticalDivider(width: 1, color: tokens.border),
              Expanded(child: center),
              VerticalDivider(width: 1, color: tokens.border),
              SizedBox(width: 280, child: _RuntimeSummary(onOpenRuntime: _openRuntime, onOpenLogin: _openLogin)),
            ],
          ),
        );
      }
      return Scaffold(
        appBar: appBar,
        drawer: Drawer(child: SessionsDrawer(onSelect: () => Navigator.of(context).pop())),
        endDrawer: Drawer(child: _RuntimeSummary(onOpenRuntime: _openRuntime, onOpenLogin: _openLogin)),
        body: center,
      );
    });
  }
}

class _NativeChat extends ConsumerWidget {
  const _NativeChat({required this.scroll, required this.input, required this.onSend, required this.onOpenRuntime, required this.onOpenLogin});

  final ScrollController scroll;
  final TextEditingController input;
  final VoidCallback onSend;
  final VoidCallback onOpenRuntime;
  final VoidCallback onOpenLogin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider);
    final runtime = ref.watch(runtimeProvider).status;
    final tokens = agyTokens(context);
    return Column(
      children: [
        if (!runtime.engineReady)
          Material(
            color: tokens.surface2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.link_off, size: 17, color: tokens.ink2),
                  const SizedBox(width: 8),
                  Expanded(child: Text('本机引擎未就绪。历史会话可读，发送前需要启动运行时。', style: TextStyle(color: tokens.ink2, fontSize: 12))),
                  TextButton(onPressed: onOpenRuntime, child: const Text('部署 / 启动')),
                ],
              ),
            ),
          ),
        Expanded(
          child: chat.loading && chat.entries.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : chat.entries.isEmpty
                  ? const _EmptyConsole()
                  : ListView.separated(
                      controller: scroll,
                      padding: const EdgeInsets.fromLTRB(14, 16, 14, 20),
                      itemCount: chat.entries.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, index) => _EntryView(entry: chat.entries[index]),
                    ),
        ),
        if (chat.error != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: tokens.danger.withValues(alpha: .1),
            child: Row(
              children: [
                Expanded(child: Text(chat.error!, style: TextStyle(color: tokens.danger, fontSize: 12))),
                if (chat.error!.contains('auth') || chat.error!.contains('登录'))
                  TextButton(onPressed: onOpenLogin, child: const Text('官方登录')),
              ],
            ),
          ),
        _Composer(input: input, onSend: onSend, enabled: runtime.engineReady),
      ],
    );
  }
}

class _EmptyConsole extends StatelessWidget {
  const _EmptyConsole();

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: BlueprintHeader(
            title: '等待任务输入',
            subtitle: '指令会直接进入本机沙箱里的官方 agy。\n回复、工具调用和状态均由真实 stream-json 事件驱动。',
            trailing: Icon(Icons.input, size: 42, color: tokens.ink2.withValues(alpha: .35)),
          ),
        ),
      ),
    );
  }
}

class _EntryView extends StatelessWidget {
  const _EntryView({required this.entry});

  final ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    if (entry.kind == ChatEntryKind.user) {
      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: AgyPanel(
            color: const Color(0xFFFFE600),
            child: SelectableText(entry.text, style: const TextStyle(color: Color(0xFF171700), fontSize: 15, height: 1.45, fontWeight: FontWeight.w600)),
          ),
        ),
      );
    }
    if (entry.kind == ChatEntryKind.tool) {
      return AgyPanel(
        color: tokens.surface2,
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          leading: const Icon(Icons.build_circle_outlined),
          title: Text(entry.toolName ?? 'tool', style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
          subtitle: Text(entry.status, style: TextStyle(color: tokens.ink2, fontFamily: 'monospace', fontSize: 11)),
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              color: tokens.bg,
              child: SelectableText(entry.text, style: TextStyle(color: tokens.ink2, fontFamily: 'monospace', fontSize: 12, height: 1.4)),
            ),
          ],
        ),
      );
    }
    if (entry.kind == ChatEntryKind.system || entry.kind == ChatEntryKind.error) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(entry.text, style: TextStyle(color: entry.kind == ChatEntryKind.error ? tokens.danger : tokens.ink2, fontSize: 12, height: 1.4, fontFamily: 'monospace')),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: AgyPanel(
          color: tokens.paper,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AgySectionHeader('Agent response', index: entry.status == 'streaming' ? 'RUN' : 'DONE'),
              const SizedBox(height: 12),
              SelectableText(entry.text, style: const TextStyle(color: Color(0xFF17181A), fontSize: 16, height: 1.58)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Composer extends ConsumerWidget {
  const _Composer({required this.input, required this.onSend, required this.enabled});

  final TextEditingController input;
  final VoidCallback onSend;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider);
    final tokens = agyTokens(context);
    return Material(
      color: tokens.surface,
      shape: Border(top: BorderSide(color: tokens.border)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: input,
                  enabled: enabled && !chat.sending && !chat.running,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: enabled ? '输入要交给本机 agy 的指令…' : '先部署并启动本机引擎',
                    isDense: true,
                    prefixIcon: const Icon(Icons.chevron_right),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (chat.running)
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: tokens.danger, foregroundColor: Colors.white),
                  onPressed: () => ref.read(chatProvider.notifier).cancel(),
                  child: const Text('中断'),
                )
              else
                FilledButton(
                  onPressed: enabled && !chat.sending ? onSend : null,
                  child: chat.sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('发送'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuntimeSummary extends ConsumerWidget {
  const _RuntimeSummary({required this.onOpenRuntime, required this.onOpenLogin});

  final VoidCallback onOpenRuntime;
  final VoidCallback onOpenLogin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(runtimeProvider).status;
    final tokens = agyTokens(context);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const AgySectionHeader('Runtime telemetry', index: 'R/01'),
          const SizedBox(height: 12),
          AgyPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AgyMetric(label: 'Engine', value: runtime.engineReady ? 'READY' : runtime.phase.name.toUpperCase(), valueColor: runtime.engineReady ? tokens.ok : tokens.ink),
                const SizedBox(height: 16),
                AgyMetric(label: 'Loopback', value: ':4080'),
                const SizedBox(height: 16),
                AgyMetric(label: 'Process', value: runtime.pid?.toString() ?? '—'),
                const SizedBox(height: 16),
                Text(runtime.message, style: TextStyle(color: tokens.ink2, fontSize: 12, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: onOpenRuntime, icon: const Icon(Icons.memory), label: const Text('管理本机引擎')),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: runtime.engineReady ? onOpenLogin : null, icon: const Icon(Icons.key), label: const Text('官方 CLI 登录')),
          const SizedBox(height: 16),
          AgyPanel(
            child: Text('凭据只由官方 agy 写入沙箱用户目录。Agy-Go 不读取 Google 密码，不接入第三方认证代理。', style: TextStyle(color: tokens.ink2, fontSize: 12, height: 1.5)),
          ),
        ],
      ),
    );
  }
}
