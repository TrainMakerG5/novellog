import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../analytics/word_count_log.dart';
import '../design/novellog_components.dart';
import '../design/novellog_tokens.dart';
import '../editor.dart';
import '../local_library.dart';
import '../project/project_config.dart';
import '../project/project_search.dart';
import 'dialogs.dart';

/// プロジェクト内の原稿ファイルをファイル名および本文から検索する画面です。
class SearchPage extends StatefulWidget {
  /// ローカルライブラリと検索対象のプロジェクトを指定して生成します。
  const SearchPage({
    super.key,
    required this.library,
    required this.project,
    this.selectFile = false,
  });

  /// 原稿の読み込みと保存を行うローカルライブラリです。
  final LocalLibrary library;

  /// 検索対象となる作品のディレクトリです。
  final Directory project;

  /// 検索結果を開く代わりに、選んだファイルを呼び出し元へ返します。
  final bool selectFile;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _queryController = TextEditingController();
  SearchMode _mode = SearchMode.all;
  final Set<DirectoryRole> _selectedRoles = <DirectoryRole>{};
  ProjectConfig _config = const ProjectConfig();
  ProjectSearchResult? _result;

  @override
  void initState() {
    super.initState();
    _config = ProjectConfig.loadSafe(widget.project);
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _loadConfigAndSearch() {
    _config = ProjectConfig.loadSafe(widget.project);
    _runSearch();
  }

  void _runSearch() {
    final query = _queryController.text;
    if (query.trim().isEmpty) {
      setState(() => _result = null);
      return;
    }
    final result = ProjectSearch.search(
      widget.project,
      query,
      mode: _mode,
      roles: _selectedRoles.isEmpty ? null : _selectedRoles,
      config: _config,
    );
    setState(() => _result = result);
  }

  Future<void> _openMatch(SearchMatch match) async {
    if (widget.selectFile) {
      Navigator.of(context).pop(match.file);
      return;
    }
    await showStorageError(context, () async {
      final draft = widget.library.read(match.file);
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => DraftEditor(
            fileName: p.basename(match.file.path),
            draft: draft,
            save: (currentDraft, text) {
              widget.library.save(match.file, currentDraft, text);
              try {
                WordCountLog(
                  widget.library.root,
                ).recordDirectorySnapshot(widget.project);
              } on FileSystemException {
                // 文字数推移の更新失敗で原稿保存自体は失敗扱いにしません。
              } on FormatException {
                // 既存の履歴 JSON が破損していても原稿保存を優先します。
              }
            },
            library: widget.library,
            project: widget.project,
          ),
        ),
      );
      if (mounted) {
        _loadConfigAndSearch();
      }
    });
  }

  Widget _buildSnippet(BuildContext context, SearchMatch match) {
    final baseStyle = Theme.of(context).textTheme.bodyMedium;
    final colorScheme = Theme.of(context).colorScheme;
    final text = match.snippet;
    final start = match.matchStartInSnippet.clamp(0, text.length);
    final end = match.matchEndInSnippet.clamp(start, text.length);
    if (start >= end) {
      return Text(text, maxLines: 2, overflow: TextOverflow.ellipsis);
    }
    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: [
          if (start > 0) TextSpan(text: text.substring(0, start)),
          TextSpan(
            text: text.substring(start, end),
            style: TextStyle(
              backgroundColor: colorScheme.primaryContainer,
              color: colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (end < text.length) TextSpan(text: text.substring(end)),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final tokens = NovellogTokens.of(context);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _queryController,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'ファイル名・本文を検索',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            suffixIcon: _queryController.text.isNotEmpty
                ? IconButton(
                    tooltip: '検索語をクリア',
                    onPressed: () {
                      _queryController.clear();
                      _runSearch();
                    },
                    icon: const Icon(Icons.clear),
                  )
                : null,
          ),
          onChanged: (_) => _runSearch(),
          onSubmitted: (_) => _runSearch(),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.spacing.lg,
              tokens.spacing.sm,
              tokens.spacing.lg,
              tokens.spacing.xs,
            ),
            child: SegmentedButton<SearchMode>(
              segments: const [
                ButtonSegment(value: SearchMode.all, label: Text('すべて')),
                ButtonSegment(value: SearchMode.filename, label: Text('ファイル名')),
                ButtonSegment(value: SearchMode.content, label: Text('本文')),
              ],
              selected: {_mode},
              onSelectionChanged: (selection) {
                if (selection.isEmpty) return;
                _mode = selection.first;
                _runSearch();
              },
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacing.lg,
              vertical: tokens.spacing.xs + 2,
            ),
            child: Row(
              children: [
                for (final role in DirectoryRole.values)
                  Padding(
                    padding: EdgeInsets.only(right: tokens.spacing.sm),
                    child: FilterChip(
                      label: Text(role.label),
                      selected: _selectedRoles.contains(role),
                      onSelected: (selected) {
                        if (selected) {
                          _selectedRoles.add(role);
                        } else {
                          _selectedRoles.remove(role);
                        }
                        _runSearch();
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (result != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                tokens.spacing.lg,
                2,
                tokens.spacing.lg,
                tokens.spacing.xs + 2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${result.matches.length} 件の一致（対象 ${result.searchedFileCount} 件）',
                      style: textTheme.bodySmall,
                    ),
                  ),
                  if (result.skippedCount > 0)
                    Text(
                      '読込不可 ${result.skippedCount} 件をスキップ',
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.status.error,
                      ),
                    ),
                ],
              ),
            ),
          Divider(height: 1, color: tokens.hairlineBorder),
          Expanded(
            child: result == null
                ? const NovellogEmptyState(
                    icon: Icons.search,
                    title: 'キーワードを入力して原稿や資料を検索できます。',
                  )
                : result.matches.isEmpty
                ? const NovellogEmptyState(
                    icon: Icons.search_off_outlined,
                    title: '一致する項目が見つかりませんでした。',
                  )
                : ListView.separated(
                    padding: EdgeInsets.symmetric(vertical: tokens.spacing.xs),
                    itemCount: result.matches.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: tokens.hairlineBorder),
                    itemBuilder: (context, index) {
                      final match = result.matches[index];
                      return ListTile(
                        leading: Icon(
                          match.isFilenameMatch
                              ? Icons.insert_drive_file_outlined
                              : Icons.notes_outlined,
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                match.fileName,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (match.role != null) ...[
                              SizedBox(width: tokens.spacing.sm),
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: tokens.spacing.sm,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.subtleSurface,
                                  borderRadius: tokens.radius.smallBorderRadius,
                                  border: Border.all(
                                    color: tokens.hairlineBorder,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  match.role!.label,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                            if (match.lineNumber != null) ...[
                              SizedBox(width: tokens.spacing.xs + 2),
                              Text(
                                'L${match.lineNumber}',
                                style: textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              match.relativePath,
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            if (match.isFilenameMatch)
                              Row(
                                children: [
                                  Text(
                                    'ファイル名一致: ',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Expanded(
                                    child: _buildSnippet(context, match),
                                  ),
                                ],
                              )
                            else
                              _buildSnippet(context, match),
                          ],
                        ),
                        onTap: () => _openMatch(match),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
