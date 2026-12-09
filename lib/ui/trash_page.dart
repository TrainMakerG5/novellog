import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../local_library.dart';
import 'dialogs.dart';

enum _TrashAction { restore, deletePermanently }

/// 作品外のごみ箱へ退避された項目を確認・復元・完全削除する画面です。
class TrashPage extends StatefulWidget {
  const TrashPage({super.key, required this.library});

  final LocalLibrary library;

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  List<TrashItem> _items = const [];
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    try {
      final loaded = widget.library.trashItems();
      setState(() {
        _items = loaded;
        _loadError = null;
      });
    } on LibraryException catch (error) {
      setState(() {
        _items = const [];
        _loadError = error.message;
      });
    } on FileSystemException {
      setState(() {
        _items = const [];
        _loadError = 'ごみ箱を読み込めませんでした。';
      });
    }
  }

  Future<void> _handleAction(TrashItem item, _TrashAction action) async {
    await showStorageError(context, () async {
      switch (action) {
        case _TrashAction.restore:
          widget.library.restoreTrashItem(item);
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('「${item.name}」を復元しました。')));
          }
        case _TrashAction.deletePermanently:
          final confirmed = await confirmAction(
            context,
            title: '完全に削除しますか？',
            message: '「${item.name}」を端末から完全に削除します。この操作は取り消せません。',
            confirmLabel: '完全に削除',
          );
          if (!confirmed || !mounted) return;
          widget.library.deleteTrashItem(item);
      }
      if (mounted) _reload();
    });
  }

  Future<void> _emptyTrash() async {
    final confirmed = await confirmAction(
      context,
      title: 'ごみ箱を空にしますか？',
      message: 'ごみ箱内のすべての項目を完全に削除します。この操作は取り消せません。',
      confirmLabel: '空にする',
    );
    if (!confirmed || !mounted) return;
    await showStorageError(context, () {
      widget.library.emptyTrash();
      if (mounted) _reload();
    });
  }

  IconData _iconFor(TrashItem item) {
    if (item.isProject) return Icons.auto_stories_outlined;
    if (item.isDirectory) return Icons.folder_outlined;
    return Icons.description_outlined;
  }

  String _formatDateTime(DateTime dateTime) {
    final local = dateTime.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NovellogTokens.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('ごみ箱'),
        actions: [
          if (_items.isNotEmpty)
            TextButton(onPressed: _emptyTrash, child: const Text('空にする')),
        ],
      ),
      body: _loadError != null
          ? StorageErrorView(message: _loadError!, onRetry: _reload)
          : _items.isEmpty
          ? const NovellogEmptyState(
              icon: Icons.delete_outline,
              title: 'ごみ箱は空です。',
            )
          : ListView.separated(
              padding: EdgeInsets.all(tokens.spacing.lg),
              itemCount: _items.length,
              separatorBuilder: (_, _) => SizedBox(height: tokens.spacing.sm),
              itemBuilder: (_, index) {
                final item = _items[index];
                final location = item.canRestore
                    ? item.originalLocationLabel
                    : '元の場所不明';
                return NovellogSectionCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(_iconFor(item)),
                    title: Text(item.name),
                    subtitle: Text(
                      '$location · ${_formatDateTime(item.deletedAt)}',
                    ),
                    trailing: PopupMenuButton<_TrashAction>(
                      tooltip: '項目の操作',
                      onSelected: (action) => _handleAction(item, action),
                      itemBuilder: (_) => [
                        if (item.canRestore)
                          const PopupMenuItem(
                            value: _TrashAction.restore,
                            child: Text('復元'),
                          ),
                        const PopupMenuItem(
                          value: _TrashAction.deletePermanently,
                          child: Text('完全に削除'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
