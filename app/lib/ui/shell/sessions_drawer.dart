import 'package:agy_client/agy_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/agy_state.dart';
import '../widgets/industrial.dart';

class SessionsDrawer extends ConsumerWidget {
  const SessionsDrawer({super.key, this.onSelect});

  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = ref.watch(chatProvider);
    final tokens = agyTokens(context);
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AgySectionHeader('Session registry', index: 'S/01'),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () async {
                    await ref.read(chatProvider.notifier).createNew();
                    onSelect?.call();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('新建任务'),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: tokens.border),
          Expanded(
            child: chat.sessions.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('尚无持久会话。\n启动本机引擎后发送第一条指令。', textAlign: TextAlign.center, style: TextStyle(color: tokens.ink2, height: 1.5)),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(10),
                    itemCount: chat.sessions.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 7),
                    itemBuilder: (_, index) {
                      final session = chat.sessions[index];
                      final active = session.id == chat.activeSessionId;
                      return _SessionTile(
                        session: session,
                        active: active,
                        onTap: () async {
                          await ref.read(chatProvider.notifier).selectSession(session.id);
                          onSelect?.call();
                        },
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton.icon(
              onPressed: () => ref.read(chatProvider.notifier).refreshSessions(),
              icon: const Icon(Icons.refresh),
              label: const Text('刷新会话索引'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.active, required this.onTap});

  final AgySession session;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = agyTokens(context);
    return Material(
      color: active ? const Color(0xFFFFE600).withValues(alpha: .12) : tokens.surface,
      shape: BeveledRectangleBorder(
        borderRadius: const BorderRadius.only(topRight: Radius.circular(7)),
        side: BorderSide(color: active ? const Color(0xFFFFE600) : tokens.border, width: active ? 1.5 : 1),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        title: Text(session.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: tokens.ink, fontWeight: FontWeight.w700)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '${session.status.toUpperCase()}  ·  ${session.conversationId ?? 'WAITING FOR INIT'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tokens.ink2, fontSize: 10, fontFamily: 'monospace'),
          ),
        ),
        leading: Container(width: 4, height: 34, color: active ? const Color(0xFFFFE600) : tokens.border),
      ),
    );
  }
}
