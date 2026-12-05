import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'hibi_mcp_server.dart';

/// 说明怎样把外部 Agent 接到希比，并给出一行可复制的接入说明。
Future<void> showAgentMcpDialog(BuildContext context) async {
  final server = HibiMcpServer.instance;
  await server.ensureStarted();
  if (!context.mounted) return;
  final line = server.agentInstruction;
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      var copied = false;
      final theme = Theme.of(ctx);
      final cs = theme.colorScheme;
      return StatefulBuilder(
        builder: (context, setLocal) {
          return AlertDialog(
            backgroundColor: theme.dialogTheme.backgroundColor ?? cs.surface,
            surfaceTintColor: Colors.transparent,
            title: const Text('接入 AGENT MCP'),
            content: SingleChildScrollView(
              child: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '希比已经在这台电脑上开好 MCP，只接受本机连接。保持希比开着，把下面这一行发给你的 AI Agent。它连上之后，可以操作思维节点、日程、文件传输和「我的」。',
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '连上后，名字会出现在右侧五位助手下面，旁边是绿灯。点这个名字，就能看到它做了什么。希比重启后如果端口变了，Agent 读用户目录里的 hibi.mcp.json 即可，不用改配置。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (line == null)
                    Text(
                      server.startError ?? 'MCP 服务没有启动。',
                      style: theme.textTheme.bodyMedium?.copyWith(color: cs.error),
                    )
                  else ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: cs.onSurface.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: cs.outline.withOpacity(0.35)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: SelectableText(
                                line,
                                style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                              ),
                            ),
                            IconButton(
                              tooltip: '复制',
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: line));
                                setLocal(() => copied = true);
                              },
                              icon: Icon(copied ? Icons.check : Icons.copy, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      copied ? '已复制。这一行里有本机口令，只发给你自己的 Agent。' : '这一行里有本机口令，只发给你自己的 Agent。',
                      style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('知道了'),
              ),
            ],
          );
        },
      );
    },
  );
}
