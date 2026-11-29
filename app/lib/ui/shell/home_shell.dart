import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/agy_state.dart';
import '../web/agy_web_view_page.dart';

class AgyHomeScreen extends ConsumerStatefulWidget {
  const AgyHomeScreen({super.key});

  static const double adaptiveBreakpoint = 840.0;

  @override
  ConsumerState<AgyHomeScreen> createState() => _AgyHomeScreenState();
}

class _AgyHomeScreenState extends ConsumerState<AgyHomeScreen> {
  final TextEditingController _input = TextEditingController();
  bool _webMode = false;
  final List<String> _messages = [
    'Agy-Go // 已接入本机 PRoot / Remote Control 节点，输入指令开始任务，或点击右上角切换官方网页版。',
  ];

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _messages.add('你：$text');
      _messages.add('Agent：已收到指令，正在生成 Implementation Plan...');
    });
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final hosts = ref.watch(hostsProvider);
    final activeHostId = ref.watch(activeHostIdProvider);
    final activeHost = hosts.firstWhere((h) => h.id == activeHostId, orElse: () => hosts.first);
    final cs = Theme.of(context).colorScheme;

    final leftPanel = ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('Agy-Go · 主机节点', style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary)),
        const SizedBox(height: 10),
        for (final h in hosts)
          Card(
            child: ListTile(
              dense: true,
              selected: h.id == activeHost.id,
              title: Text(h.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(h.endpoint, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => ref.read(activeHostIdProvider.notifier).select(h.id),
            ),
          ),
      ],
    );

    final rightPanel = ListView(
      padding: const EdgeInsets.all(12),
      children: const [
        Text('产物 · MCP · PRoot 引擎', style: TextStyle(fontWeight: FontWeight.w700)),
        SizedBox(height: 10),
        Card(
          child: ListTile(
            title: Text('Implementation Plan'),
            subtitle: Text('支持行内批注与一键批准'),
          ),
        ),
        Card(
          child: ListTile(
            title: Text('MCP JSON-RPC 2.0'),
            subtitle: Text('filesystem · github · browser-subagent'),
          ),
        ),
      ],
    );

    final nativeCenter = Column(
      children: [
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: _messages.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) => Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_messages[i]),
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(top: BorderSide(color: cs.outline)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  decoration: const InputDecoration(
                    hintText: '输入指令或 /plan ...',
                    border: OutlineInputBorder(borderRadius: BorderRadius.zero),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _send, child: const Text('发送')),
            ],
          ),
        ),
      ],
    );

    final center = _webMode
        ? AgyWebViewPage(onBackToNative: () => setState(() => _webMode = false))
        : nativeCenter;

    final topBar = AppBar(
      title: Text('Agy-Go · ${activeHost.name}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      actions: [
        TextButton(
          onPressed: () => setState(() => _webMode = !_webMode),
          child: Text(_webMode ? '原生界面' : '官方网页版'),
        ),
        IconButton(
          icon: const Icon(Icons.contrast),
          onPressed: () => ref.read(uiPrefsProvider.notifier).toggleTheme(),
          tooltip: '切换深浅表面',
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= AgyHomeScreen.adaptiveBreakpoint) {
          return Scaffold(
            appBar: topBar,
            body: Row(
              children: [
                SizedBox(width: 268, child: leftPanel),
                const VerticalDivider(width: 1),
                Expanded(child: center),
                const VerticalDivider(width: 1),
                SizedBox(width: 300, child: rightPanel),
              ],
            ),
          );
        }
        return Scaffold(
          appBar: topBar,
          drawer: Drawer(child: SafeArea(child: leftPanel)),
          endDrawer: Drawer(child: SafeArea(child: rightPanel)),
          body: center,
        );
      },
    );
  }
}
