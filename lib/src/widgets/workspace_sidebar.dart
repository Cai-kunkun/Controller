import 'package:material_ui/material_ui.dart';

import '../models/workspace_models.dart';
import '../state/chat_controller.dart';
import '../theme.dart';

const Key newChatButtonKey = ValueKey<String>('new-chat-button');
const Key appBarNewChatButtonKey = ValueKey<String>('appbar-new-chat-button');
const Key addWorkspaceButtonKey = ValueKey<String>('add-workspace-button');
const Key workspaceSidebarKey = ValueKey<String>('workspace-sidebar');

Key workspaceHeaderKey(String id) => ValueKey<String>('workspace-header-$id');
Key chatTileKey(String id) => ValueKey<String>('chat-tile-$id');

enum _WorkspaceMenuAction { rename, delete }

enum _ChatMenuAction { rename, delete }

/// 工作区与会话侧栏：按工作区分类展示聊天，支持新建聊天、重命名与删除。
class WorkspaceSidebar extends StatelessWidget {
  const WorkspaceSidebar({
    super.key,
    required this.controller,
    required this.onAddWorkspace,
    required this.onNewChat,
    required this.onSelectWorkspace,
    required this.onSelectChat,
    required this.onRenameWorkspace,
    required this.onDeleteWorkspace,
    required this.onRenameChat,
    required this.onDeleteChat,
  });

  final ChatController controller;
  final VoidCallback onAddWorkspace;
  final ValueChanged<String?> onNewChat;
  final ValueChanged<String> onSelectWorkspace;
  final void Function(String workspaceId, String chatId) onSelectChat;
  final ValueChanged<Workspace> onRenameWorkspace;
  final ValueChanged<Workspace> onDeleteWorkspace;
  final void Function(Workspace workspace, ChatSession chat) onRenameChat;
  final void Function(Workspace workspace, ChatSession chat) onDeleteChat;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final bool busy = controller.busy;
    return ColoredBox(
      key: workspaceSidebarKey,
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: AppRadii.smallAll,
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 16,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'Controller',
                  style: (texts.titleMediumEmphasized ?? texts.titleMedium)
                      ?.copyWith(color: scheme.onSurface),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: FilledButton.tonalIcon(
              key: newChatButtonKey,
              onPressed: busy ? null : () => onNewChat(null),
              icon: const Icon(Icons.add_comment_outlined, size: 20),
              label: const Text('新建聊天'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              '工作区',
              style: texts.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              children: [
                for (final Workspace workspace in controller.workspaces)
                  _WorkspaceSection(
                    workspace: workspace,
                    controller: controller,
                    onSelectWorkspace: onSelectWorkspace,
                    onNewChat: onNewChat,
                    onSelectChat: onSelectChat,
                    onRenameWorkspace: onRenameWorkspace,
                    onDeleteWorkspace: onDeleteWorkspace,
                    onRenameChat: onRenameChat,
                    onDeleteChat: onDeleteChat,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: OutlinedButton.icon(
              key: addWorkspaceButtonKey,
              onPressed: busy ? null : onAddWorkspace,
              icon: const Icon(Icons.create_new_folder_outlined, size: 20),
              label: const Text('添加工作区'),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceSection extends StatelessWidget {
  const _WorkspaceSection({
    required this.workspace,
    required this.controller,
    required this.onSelectWorkspace,
    required this.onNewChat,
    required this.onSelectChat,
    required this.onRenameWorkspace,
    required this.onDeleteWorkspace,
    required this.onRenameChat,
    required this.onDeleteChat,
  });

  final Workspace workspace;
  final ChatController controller;
  final ValueChanged<String> onSelectWorkspace;
  final ValueChanged<String?> onNewChat;
  final void Function(String workspaceId, String chatId) onSelectChat;
  final ValueChanged<Workspace> onRenameWorkspace;
  final ValueChanged<Workspace> onDeleteWorkspace;
  final void Function(Workspace workspace, ChatSession chat) onRenameChat;
  final void Function(Workspace workspace, ChatSession chat) onDeleteChat;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextTheme texts = theme.textTheme;
    final bool busy = controller.busy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            borderRadius: AppRadii.mediumAll,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: workspaceHeaderKey(workspace.id),
              borderRadius: AppRadii.mediumAll,
              onTap: busy ? null : () => onSelectWorkspace(workspace.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 5, 2, 5),
                child: Row(
                  children: [
                    Tooltip(
                      message: workspace.rootPath ?? '未绑定文件夹',
                      child: Icon(
                        workspace.hasRoot
                            ? Icons.folder_rounded
                            : Icons.folder_off_outlined,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        workspace.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: (texts.labelLargeEmphasized ?? texts.labelLarge)
                            ?.copyWith(color: scheme.onSurface),
                      ),
                    ),
                    IconButton(
                      tooltip: '在此工作区新建聊天',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 30,
                        height: 30,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: busy ? null : () => onNewChat(workspace.id),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      color: scheme.onSurfaceVariant,
                    ),
                    PopupMenuButton<_WorkspaceMenuAction>(
                      tooltip: '工作区操作',
                      padding: EdgeInsets.zero,
                      iconSize: 18,
                      icon: const Icon(Icons.more_horiz_rounded),
                      color: scheme.surfaceContainerHigh,
                      shape: const RoundedRectangleBorder(
                        borderRadius: AppRadii.mediumAll,
                      ),
                      onSelected: (_WorkspaceMenuAction action) {
                        switch (action) {
                          case _WorkspaceMenuAction.rename:
                            onRenameWorkspace(workspace);
                          case _WorkspaceMenuAction.delete:
                            onDeleteWorkspace(workspace);
                        }
                      },
                      itemBuilder: (BuildContext context) {
                        return <PopupMenuEntry<_WorkspaceMenuAction>>[
                          const PopupMenuItem<_WorkspaceMenuAction>(
                            value: _WorkspaceMenuAction.rename,
                            child: Text('重命名工作区'),
                          ),
                          PopupMenuItem<_WorkspaceMenuAction>(
                            value: _WorkspaceMenuAction.delete,
                            enabled: !busy,
                            child: const Text('删除工作区'),
                          ),
                        ];
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (final ChatSession chat in workspace.chats)
            Padding(
              padding: const EdgeInsets.only(left: 14, bottom: 2),
              child: _ChatTile(
                workspace: workspace,
                chat: chat,
                selected:
                    controller.activeWorkspaceId == workspace.id &&
                    controller.activeChatId == chat.id,
                enabled: !busy,
                onSelectChat: onSelectChat,
                onRenameChat: onRenameChat,
                onDeleteChat: onDeleteChat,
              ),
            ),
        ],
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  const _ChatTile({
    required this.workspace,
    required this.chat,
    required this.selected,
    required this.enabled,
    required this.onSelectChat,
    required this.onRenameChat,
    required this.onDeleteChat,
  });

  final Workspace workspace;
  final ChatSession chat;
  final bool selected;
  final bool enabled;
  final void Function(String workspaceId, String chatId) onSelectChat;
  final void Function(Workspace workspace, ChatSession chat) onRenameChat;
  final void Function(Workspace workspace, ChatSession chat) onDeleteChat;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color foreground = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurface;
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: AppRadii.mediumAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: chatTileKey(chat.id),
        borderRadius: AppRadii.mediumAll,
        onTap: enabled ? () => onSelectChat(workspace.id, chat.id) : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 3, 0, 3),
          child: Row(
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 16,
                color: selected ? foreground : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  chat.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              PopupMenuButton<_ChatMenuAction>(
                tooltip: '聊天操作',
                padding: EdgeInsets.zero,
                iconSize: 16,
                icon: const Icon(Icons.more_vert_rounded),
                color: scheme.surfaceContainerHigh,
                shape: const RoundedRectangleBorder(
                  borderRadius: AppRadii.mediumAll,
                ),
                onSelected: (_ChatMenuAction action) {
                  switch (action) {
                    case _ChatMenuAction.rename:
                      onRenameChat(workspace, chat);
                    case _ChatMenuAction.delete:
                      onDeleteChat(workspace, chat);
                  }
                },
                itemBuilder: (BuildContext context) {
                  return <PopupMenuEntry<_ChatMenuAction>>[
                    const PopupMenuItem<_ChatMenuAction>(
                      value: _ChatMenuAction.rename,
                      child: Text('重命名聊天'),
                    ),
                    PopupMenuItem<_ChatMenuAction>(
                      value: _ChatMenuAction.delete,
                      enabled: enabled,
                      child: const Text('删除聊天'),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
