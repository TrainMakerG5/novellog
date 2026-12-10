import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../analytics/word_count_log.dart';
import '../design/app_preferences.dart';
import '../design/novellog_components.dart';
import '../editor.dart';
import '../local_library.dart';
import '../project/project_config.dart';
import 'appearance_settings_page.dart';
import 'characters_tab_page.dart';
import 'dialogs.dart';
import 'file_list_page.dart';
import 'git_history_page.dart';
import 'graph/relationship_graph_view.dart';
import 'materials_tab_page.dart';
import 'project_settings_page.dart';
import 'reference_sheet.dart';
import 'search_page.dart';
import 'word_count_chart_page.dart';
import 'workspace_session.dart';

enum _WorkspaceTab {
  drafts('原稿', Icons.description_outlined),
  editor('執筆', Icons.edit_outlined),
  characters('人物', Icons.group_outlined),
  materials('資料', Icons.folder_outlined);

  const _WorkspaceTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

enum _WorkspaceAction {
  history('履歴と同期'),
  wordCount('文字数推移'),
  export('まとめて投稿出力'),
  projectSettings('作品設定'),
  appearance('外観・執筆設定');

  const _WorkspaceAction(this.label);

  final String label;
}

/// 作品の原稿、執筆、人物、資料を切り替える作業画面です。
class ProjectWorkspacePage extends StatefulWidget {
  const ProjectWorkspacePage({
    super.key,
    required this.library,
    required this.project,
    required this.preferencesController,
    this.initialDraft,
    this.initialPosition,
  });

  final LocalLibrary library;
  final Directory project;
  final AppPreferencesController preferencesController;
  final File? initialDraft;
  final LastOpenedDraft? initialPosition;

  @override
  State<ProjectWorkspacePage> createState() => _ProjectWorkspacePageState();
}

class _ProjectWorkspacePageState extends State<ProjectWorkspacePage> {
  final _files = GlobalKey<FileListState>();
  final _characters = GlobalKey<CharactersTabPageState>();
  final _materials = GlobalKey<MaterialsTabPageState>();
  late final WorkspaceSession _session;
  late final Listenable _workspaceListenable;
  late final AppLifecycleListener _lifecycle;
  late _WorkspaceTab _tab;
  bool _focusMode = false;

  LocalLibrary get _library => widget.library;
  Directory get _project => widget.project;
  AppPreferencesController get _preferences => widget.preferencesController;

  String get _projectTitle {
    final title = ProjectConfig.loadSafe(_project).title?.trim();
    return title == null || title.isEmpty ? p.basename(_project.path) : title;
  }

  @override
  void initState() {
    super.initState();
    _tab = _WorkspaceTab.drafts;
    _session = WorkspaceSession(
      library: _library,
      project: _project,
      preferences: _preferences,
    );
    _workspaceListenable = Listenable.merge([_session, _preferences]);
    final initial = widget.initialDraft;
    if (initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openDraft(initial, position: widget.initialPosition);
      });
    }
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (!mounted || state == AppLifecycleState.resumed) {
          return;
        }
        showStorageError(context, () {
          if (!_session.editorHandle.isComposing) {
            _session.flushActiveDraft();
          }
          _characters.currentState?.flush();
        });
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _session.dispose();
    super.dispose();
  }

  bool _flushForNavigation() {
    String? message;
    try {
      if (_session.editorHandle.isComposing) {
        message = '入力を確定してから切り替えてください。';
      } else if (!_session.flushActiveDraft()) {
        message = '原稿を保存してから切り替えてください。';
      } else if (!(_characters.currentState?.flush() ?? true)) {
        message = '相関図を保存してから切り替えてください。';
      }
    } on LibraryException catch (error) {
      message = error.message;
    } on FileSystemException {
      message = 'ファイル操作に失敗しました。';
    }
    if (message == null) return true;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    return false;
  }

  void _selectTab(int index) {
    final next = _WorkspaceTab.values[index];
    if (next == _tab || !_flushForNavigation()) return;
    if (_tab == _WorkspaceTab.editor) {
      FocusScope.of(context).unfocus();
      _characters.currentState?.reloadCharacters();
      _materials.currentState?.reload();
    }
    setState(() => _tab = next);
  }

  bool _openDraft(File file, {LastOpenedDraft? position}) {
    if (!_flushForNavigation()) return false;
    var opened = false;
    showStorageError(context, () {
      final previous = _session.editorGeneration;
      opened = _session.openDraft(
        file,
        initialCursorOffset: position?.cursorOffset,
        initialScrollOffset: position?.scrollOffset,
      );
      if (!opened) return;
      if (previous != _session.editorGeneration) {
        FocusScope.of(context).unfocus();
      }
      setState(() {
        _tab = _WorkspaceTab.editor;
        if (previous != _session.editorGeneration) _focusMode = false;
      });
    });
    return opened;
  }

  void _refreshFiles({bool reloadGraph = true}) {
    _files.currentState?.reload();
    if (reloadGraph) {
      _characters.currentState?.reload();
    } else {
      _characters.currentState?.reloadCharacters();
    }
    _materials.currentState?.reload();
    setState(() {});
  }

  void _fastForwardCompleted() {
    showStorageError(context, () {
      try {
        _session.reloadAfterFastForward();
      } finally {
        _refreshFiles();
      }
    });
  }

  Future<void> _openMenu(_WorkspaceAction action) async {
    if (!_flushForNavigation()) return;
    await showStorageError(context, () async {
      final page = switch (action) {
        _WorkspaceAction.history => GitHistoryPage(
          library: _library,
          project: _project,
          onFastForwardCompleted: _fastForwardCompleted,
        ),
        _WorkspaceAction.wordCount => WordCountChartPage(
          wordCountLog: WordCountLog(_library.root),
          project: _project,
          projectTitle: _projectTitle,
        ),
        _WorkspaceAction.export => buildProjectExportPage(
          _library,
          _project,
          _projectTitle,
        ),
        _WorkspaceAction.projectSettings => ProjectSettingsPage(
          library: _library,
          project: _project,
        ),
        _WorkspaceAction.appearance => AppearanceSettingsPage(
          preferencesController: _preferences,
        ),
      };
      await Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => page));
      if (mounted && action == _WorkspaceAction.projectSettings) {
        _refreshFiles();
      }
    });
  }

  Future<void> _search() async {
    if (!_flushForNavigation()) return;
    final file = await Navigator.of(context).push<File>(
      MaterialPageRoute(
        builder: (_) =>
            SearchPage(library: _library, project: _project, selectFile: true),
      ),
    );
    if (mounted && file != null) _openDraft(file);
  }

  void _back() {
    if (_tab == _WorkspaceTab.editor && _session.editorHandle.isAttached) {
      _session.editorHandle.requestBack();
    } else if (_flushForNavigation()) {
      Navigator.of(context).pop();
    }
  }

  void _returnToBookshelf() {
    showStorageError(context, _session.persistPosition);
    Navigator.of(context).pop();
  }

  Widget _graph(BuildContext context) => RelationshipGraphView(
    library: _library,
    project: _project,
    compact: true,
    readOnly: true,
  );

  void _openReferenceSheet() {
    showReferenceSheet(
      context,
      library: _library,
      project: _project,
      graphTabBuilder: _graph,
      onOpenFile: (file) {
        if (_openDraft(file)) Navigator.of(context).pop();
      },
    );
  }

  Widget _editor({required bool keyboardVisible}) {
    final file = _session.activeFile;
    final draft = _session.activeDraft;
    if (file == null || draft == null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NovellogEmptyState(
                icon: Icons.edit_note,
                title: '執筆する原稿を開きましょう',
              ),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: () => _files.currentState?.createDraft(),
                    child: const Text('新しい原稿を作成'),
                  ),
                  TextButton(
                    onPressed: () => _selectTab(_WorkspaceTab.drafts.index),
                    child: const Text('原稿一覧から選ぶ'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final generation = _session.editorGeneration;
    return DraftEditor(
      key: ValueKey(generation),
      handle: _session.editorHandle,
      fileName: p.basename(file.path),
      contextLabel: p.equals(file.parent.path, _project.path)
          ? '作品ルート'
          : p.relative(file.parent.path, from: _project.path),
      draft: draft,
      save: (format, text) {
        if (generation != _session.editorGeneration) {
          throw const LibraryException('別の原稿が開かれています。');
        }
        _session.saveActiveDraft(format, text);
      },
      initialCursorOffset: _session.cursorOffset,
      initialScrollOffset: _session.scrollOffset,
      library: _library,
      project: _project,
      projectTitle: _projectTitle,
      preferences: _preferences,
      embedded: true,
      keyboardVisible: keyboardVisible,
      onBackToShelf: _returnToBookshelf,
      onFocusModeChanged: (value) => setState(() => _focusMode = value),
      onSessionPositionChanged: _session.updatePosition,
      sidePanelBuilder: (_) => ReferenceBrowser(
        library: _library,
        project: _project,
        isSidePanel: true,
        graphTabBuilder: _graph,
        onOpenFile: _openDraft,
      ),
      onOpenReferenceSheet: _openReferenceSheet,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _workspaceListenable,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 600;
        final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        final hasGit = _library.hasGitDirectory(_project);
        final hidingChrome =
            _tab == _WorkspaceTab.editor &&
            _focusMode &&
            _session.activeFile != null;
        final labels = _preferences.preferences.navLabelVisibility;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
            appBar: hidingChrome
                ? null
                : AppBar(
                    automaticallyImplyLeading: false,
                    leading: BackButton(onPressed: _back),
                    title: Text(
                      _projectTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    actions: [
                      IconButton(
                        tooltip: '検索',
                        onPressed: _search,
                        icon: const Icon(Icons.search),
                      ),
                      if (hasGit)
                        IconButton(
                          tooltip: '履歴と同期',
                          onPressed: () => _openMenu(_WorkspaceAction.history),
                          icon: Badge(
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.primary,
                            child: const Icon(Icons.history),
                          ),
                        ),
                      PopupMenuButton<_WorkspaceAction>(
                        tooltip: '作品メニュー',
                        onSelected: _openMenu,
                        itemBuilder: (_) => [
                          for (final action in _WorkspaceAction.values)
                            PopupMenuItem(
                              value: action,
                              enabled:
                                  action != _WorkspaceAction.history || hasGit,
                              child: Text(action.label),
                            ),
                        ],
                      ),
                    ],
                  ),
            body: Row(
              children: [
                if (wide && !hidingChrome)
                  NavigationRail(
                    selectedIndex: _tab.index,
                    onDestinationSelected: _selectTab,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: -1,
                    scrollable: true,
                    destinations: [
                      for (final tab in _WorkspaceTab.values)
                        NavigationRailDestination(
                          icon: Icon(tab.icon),
                          label: Text(tab.label),
                        ),
                    ],
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _tab.index,
                    sizing: StackFit.expand,
                    children: [
                      FileList(
                        key: _files,
                        library: _library,
                        project: _project,
                        directory: _project,
                        embedded: true,
                        beforeFileMutation: _flushForNavigation,
                        onOpenDraft: _openDraft,
                        onEntityMovedOrRenamed:
                            (oldEntity, newEntity, isDirectory) =>
                                _session.handleEntityRenamedOrMoved(
                                  oldEntity,
                                  newEntity,
                                  isDirectory: isDirectory,
                                ),
                        onEntityTrashed: (entity, isDirectory) =>
                            _session.handleEntityTrashed(
                              entity,
                              isDirectory: isDirectory,
                            ),
                        onFilesChanged: _refreshFiles,
                      ),
                      ExcludeFocus(
                        excluding: _tab != _WorkspaceTab.editor,
                        child: _editor(keyboardVisible: keyboard),
                      ),
                      CharactersTabPage(
                        key: _characters,
                        library: _library,
                        project: _project,
                        onOpenFileForEdit: _openDraft,
                        onFilesChanged: () => _refreshFiles(reloadGraph: false),
                      ),
                      MaterialsTabPage(
                        key: _materials,
                        library: _library,
                        project: _project,
                        onOpenFile: _openDraft,
                        onMaterialsChanged: () =>
                            _refreshFiles(reloadGraph: false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: wide || keyboard || hidingChrome
                ? null
                : NavigationBar(
                    selectedIndex: _tab.index,
                    onDestinationSelected: _selectTab,
                    labelBehavior: switch (labels) {
                      NavLabelVisibility.always =>
                        NavigationDestinationLabelBehavior.alwaysShow,
                      NavLabelVisibility.selectedOnly =>
                        NavigationDestinationLabelBehavior.onlyShowSelected,
                      NavLabelVisibility.iconOnly =>
                        NavigationDestinationLabelBehavior.alwaysHide,
                    },
                    destinations: [
                      for (final tab in _WorkspaceTab.values)
                        NavigationDestination(
                          icon: Icon(tab.icon),
                          label: tab.label,
                          tooltip: tab.label,
                        ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}
