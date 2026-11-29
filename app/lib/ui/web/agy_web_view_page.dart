import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Official Google Antigravity WebView wrapper (mirrors DSH-Go Web Mode).
/// Keeps page alive across mode switches and supports Google multi-account (/u/0, /u/1).
class AgyWebViewPage extends StatefulWidget {
  const AgyWebViewPage({
    super.key,
    required this.onBackToNative,
    this.initialUrl = 'https://antigravity.google.com',
  });

  final VoidCallback onBackToNative;
  final String initialUrl;

  @override
  State<AgyWebViewPage> createState() => _AgyWebViewPageState();
}

class _AgyWebViewPageState extends State<AgyWebViewPage>
    with AutomaticKeepAliveClientMixin {
  late final WebViewController _controller;
  int _accountIndex = 0;
  int _progress = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.initialUrl));
  }

  void _switchAccount(int next) {
    setState(() => _accountIndex = next);
    _controller.loadRequest(Uri.parse('https://antigravity.google.com/u/$next/'));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(bottom: BorderSide(color: cs.outline)),
          ),
          child: Row(
            children: [
              const Text('antigravity.google.com', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              PopupMenuButton<int>(
                initialValue: _accountIndex,
                tooltip: '切换 Google 账号',
                onSelected: _switchAccount,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 0, child: Text('账号 /u/0')),
                  PopupMenuItem(value: 1, child: Text('账号 /u/1')),
                  PopupMenuItem(value: 2, child: Text('账号 /u/2')),
                ],
                child: Chip(
                  label: Text('/u/$_accountIndex', style: const TextStyle(fontSize: 11)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: () => _controller.reload(),
                tooltip: '刷新官方网页',
              ),
              TextButton(
                onPressed: widget.onBackToNative,
                child: const Text('切回原生'),
              ),
            ],
          ),
        ),
        if (_progress < 100)
          LinearProgressIndicator(value: _progress / 100, minHeight: 2),
        Expanded(child: WebViewWidget(controller: _controller)),
      ],
    );
  }
}
