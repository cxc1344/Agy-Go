import 'dart:async';

import 'package:agy_client/agy_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../widgets/industrial.dart';

class OfficialLoginPage extends StatefulWidget {
  const OfficialLoginPage({super.key});

  @override
  State<OfficialLoginPage> createState() => _OfficialLoginPageState();
}

class _OfficialLoginPageState extends State<OfficialLoginPage> {
  final _terminal = Terminal();
  final _client = AgyClient(baseUrl: 'http://127.0.0.1:4080');
  StreamSubscription<AgyBridgeEvent>? _subscription;
  String _status = '正在连接官方 agy 登录终端…';
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = _send;
    _connect();
  }

  Future<void> _connect() async {
    try {
      _subscription = _client.followLoginTerminal().listen((event) {
        if (!mounted) return;
        if (event.name == 'snapshot') {
          for (final row in event.data['events'] as List? ?? const []) {
            _writeTerminalEvent(Map<String, Object?>.from(row as Map));
          }
        } else {
          _writeTerminalEvent(event.data);
        }
      }, onError: (Object error) {
        if (mounted) setState(() => _status = '终端连接失败：$error');
      });
      await _client.startLoginTerminal();
    } catch (error) {
      if (mounted) setState(() => _status = '无法启动官方登录：$error');
    }
  }

  void _writeTerminalEvent(Map<String, Object?> event) {
    final type = event['type'];
    if (type == 'terminal.output') {
      _terminal.write(event['data'] as String? ?? '');
    } else if (type == 'terminal.status' && mounted) {
      setState(() {
        _running = event['status'] == 'running';
        _status = _running ? '官方 agy 交互终端运行中' : '登录终端已退出：${event['code'] ?? event['message'] ?? ''}';
      });
    }
  }

  void _send(String value) {
    _client.sendLoginInput(value).then((_) {}, onError: (Object _) {});
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _client.stopLoginTerminal().then((_) {}, onError: (Object _) {}).whenComplete(_client.close);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    return Scaffold(
      appBar: AppBar(
        title: const AgySectionHeader('Official agy authentication', index: 'AUTH'),
        actions: [IconButton(onPressed: () => _client.stopLoginTerminal(), icon: const Icon(Icons.close), tooltip: '终止登录终端')],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              color: tokens.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_status, style: TextStyle(color: _running ? tokens.ok : tokens.ink2, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 5),
                  Text('仅启动官方 agy CLI。Google 账号、OAuth 和凭据均由官方流程处理，Agy-Go 不提供账号表单或反代。', style: TextStyle(color: tokens.ink2, fontSize: 12, height: 1.4)),
                ],
              ),
            ),
            Expanded(
              child: Container(
                color: const Color(0xFF0C0D0F),
                padding: const EdgeInsets.all(6),
                child: TerminalView(_terminal, autofocus: true),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  _TerminalKey(label: 'ESC', onTap: () => _send('\x1b')),
                  _TerminalKey(label: 'TAB', onTap: () => _send('\t')),
                  _TerminalKey(label: 'CTRL+C', onTap: () => _send('\x03')),
                  _TerminalKey(label: '↑', onTap: () => _send('\x1b[A')),
                  _TerminalKey(label: '↓', onTap: () => _send('\x1b[B')),
                  _TerminalKey(label: '←', onTap: () => _send('\x1b[D')),
                  _TerminalKey(label: '→', onTap: () => _send('\x1b[C')),
                  _TerminalKey(label: 'ENTER', onTap: () => _send('\r')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TerminalKey extends StatelessWidget {
  const _TerminalKey({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 7),
        child: OutlinedButton(onPressed: onTap, style: OutlinedButton.styleFrom(minimumSize: const Size(48, 42)), child: Text(label, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
      );
}
