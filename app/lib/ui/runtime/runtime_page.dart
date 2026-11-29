import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../runtime/runtime_bridge.dart';
import '../../state/agy_state.dart';
import '../widgets/industrial.dart';

class RuntimePage extends ConsumerWidget {
  const RuntimePage({super.key, required this.onOpenLogin});

  final VoidCallback onOpenLogin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(runtimeProvider);
    final status = ui.status;
    final tokens = agyTokens(context);
    final ready = status.phase == RuntimePhase.running && status.engineReady;
    return Scaffold(
      appBar: AppBar(title: const AgySectionHeader('Runtime deployment', index: '02')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            BlueprintHeader(
              title: '本机运行时',
              subtitle: 'Ubuntu rootfs + 常驻 PRoot + 官方 agy CLI。\n原生聊天使用官方 stream-json，不经过第三方反代。',
              trailing: AgyStatusTag(ready ? 'READY' : status.phase.name, color: ready ? tokens.ok : null, icon: ready ? Icons.check : Icons.sync),
            ),
            const SizedBox(height: 14),
            AgyPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AgySectionHeader('Deployment status', index: '01'),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: AgyMetric(label: 'Rootfs', value: status.installedVersion ?? 'NOT INSTALLED')),
                      Expanded(child: AgyMetric(label: 'ABI', value: status.abi ?? 'UNKNOWN')),
                      Expanded(child: AgyMetric(label: 'PID', value: status.pid?.toString() ?? '—')),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(status.message.isEmpty ? '等待操作' : status.message, style: TextStyle(color: tokens.ink2, height: 1.4)),
                  if (status.phase == RuntimePhase.installing) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: status.installFraction, minHeight: 5, backgroundColor: tokens.surface2),
                    const SizedBox(height: 6),
                    Text('${(status.progress / 1048576).toStringAsFixed(1)} / ${(status.progressTotal / 1048576).toStringAsFixed(1)} MiB',
                        style: TextStyle(color: tokens.ink2, fontFamily: 'monospace', fontSize: 12)),
                  ],
                  if (ui.error != null) ...[
                    const SizedBox(height: 12),
                    Text(ui.error!, style: TextStyle(color: tokens.danger, height: 1.35)),
                  ],
                  const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (!ready && status.phase != RuntimePhase.starting)
                          FilledButton.icon(
                            onPressed: ui.busy ? null : () => ref.read(runtimeProvider.notifier).install(),
                            icon: const Icon(Icons.install_mobile),
                            label: Text(status.installedVersion == null ? '部署运行时' : '修复 / 升级'),
                          ),
                        if (status.installedVersion != null && !ready && status.phase != RuntimePhase.starting)
                          FilledButton.icon(
                            onPressed: ui.busy ? null : () => ref.read(runtimeProvider.notifier).start(),
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('启动引擎'),
                          ),
                        if (ready || status.phase == RuntimePhase.starting) ...[
                          OutlinedButton.icon(
                            onPressed: ui.busy ? null : () => ref.read(runtimeProvider.notifier).restart(),
                            icon: const Icon(Icons.restart_alt),
                            label: const Text('重启'),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: tokens.danger, foregroundColor: Colors.white),
                            onPressed: ui.busy ? null : () => ref.read(runtimeProvider.notifier).stop(),
                            icon: const Icon(Icons.stop),
                            label: const Text('停止'),
                          ),
                        ],
                        OutlinedButton.icon(
                          onPressed: ready ? onOpenLogin : null,
                          icon: const Icon(Icons.key),
                          label: const Text('官方 CLI 登录'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AgyPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AgySectionHeader('Runtime log', index: '03', trailing: AgyStatusTag('${ui.logs.length} LINES')),
                  const SizedBox(height: 12),
                  if (ui.logs.isEmpty)
                    Text('暂无日志。部署、启动和官方 agy 安装输出会显示在这里。', style: TextStyle(color: tokens.ink2))
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 300),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: ui.logs.length,
                        itemBuilder: (_, index) => Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text(ui.logs[index], style: TextStyle(color: tokens.ink2, fontFamily: 'monospace', fontSize: 12, height: 1.35)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
