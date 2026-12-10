import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../analytics/word_count_log.dart';
import '../design/app_preferences.dart';
import '../editor.dart';
import '../graph/graph_repository.dart';
import '../local_library.dart';
import '../project/project_config.dart';

typedef ResolvedDraft = ({
  Directory project,
  File file,
  LastOpenedDraft position,
});

/// 保存済みの再開先をライブラリのパス検証と原稿検証に通します。
ResolvedDraft? resolveLastOpenedDraft(
  LocalLibrary library,
  LastOpenedDraft? position,
) {
  if (position == null) return null;
  final segments = position.relativeFilePath.split('/');
  if (segments.any(
    (part) => part.startsWith('.') || library.validateEntryName(part) != null,
  )) {
    return null;
  }
  if (library.validateEntryName(segments.last, requireDraftExtension: true) !=
      null) {
    return null;
  }
  try {
    for (final project in library.projects()) {
      if (p.basename(project.path) != position.projectFolderName) continue;
      final file = File(p.joinAll([project.path, ...segments]));
      library.read(file);
      return (project: project, file: file, position: position);
    }
  } on LibraryException {
    return null;
  } on FileSystemException {
    return null;
  }
  return null;
}

/// 作品内の編集中原稿と、端末に保存する再開位置を管理します。
class WorkspaceSession extends ChangeNotifier {
  WorkspaceSession({
    required this.library,
    required this.project,
    required this.preferences,
  });

  final LocalLibrary library;
  final Directory project;
  final AppPreferencesController preferences;
  final DraftEditorHandle editorHandle = DraftEditorHandle();

  File? activeFile;
  Draft? activeDraft;
  int cursorOffset = 0;
  double scrollOffset = 0;
  int editorGeneration = 0;

  bool openDraft(
    File file, {
    int? initialCursorOffset,
    double? initialScrollOffset,
  }) {
    if (!flushActiveDraft()) return false;
    _relativePath(file);
    if (p.equals(activeFile?.path ?? '', file.path)) return true;
    final draft = library.read(file);
    final scroll = initialScrollOffset ?? 0.0;
    activeFile = file;
    activeDraft = draft;
    editorGeneration++;
    updatePosition(
      (initialCursorOffset ?? 0).clamp(0, draft.text.length),
      scroll.isFinite && scroll >= 0 ? scroll : 0,
    );
    try {
      persistPosition();
    } finally {
      notifyListeners();
    }
    return true;
  }

  void saveActiveDraft(Draft format, String text) {
    final file = activeFile;
    if (file == null) throw const LibraryException('原稿が開かれていません。');
    library.save(file, format, text);
    activeDraft = Draft(text, format.lineEnding, format.hasBom);
    try {
      WordCountLog(library.root).recordDirectorySnapshot(project);
    } on Object {
      // 文字数ログの記録に失敗しても原稿の保存は完了しています。
    }
  }

  void updatePosition(int cursor, double scroll) {
    cursorOffset = cursor;
    scrollOffset = scroll;
  }

  bool flushActiveDraft() {
    if (activeFile == null) return true;
    if (editorHandle.isComposing || !editorHandle.flushNow()) return false;
    persistPosition();
    return true;
  }

  void handleEntityRenamedOrMoved(
    FileSystemEntity oldEntity,
    FileSystemEntity newEntity, {
    required bool isDirectory,
  }) {
    final oldPath = _relativePath(oldEntity);
    final newPath = _relativePath(newEntity);
    if (oldPath == newPath) return;
    final file = activeFile;
    if (file != null && _contains(oldEntity, file, isDirectory)) {
      activeFile = _movedFile(oldEntity, newEntity, file, isDirectory);
    }
    try {
      if (isDirectory) {
        try {
          ProjectConfig.updateDirectoriesOnMove(project, oldPath, newPath);
        } on ProjectConfigException {
          // 作品設定の追従失敗でフォルダ移動自体の反映を妨げません。
        }
      }
      const GraphRepository().updateLinkedPathsOnMove(
        project,
        oldPath,
        newPath,
        isDirectory: isDirectory,
      );
    } on GraphRepositoryException catch (error) {
      throw LibraryException(error.message);
    } finally {
      try {
        if (file != activeFile) {
          persistPosition();
        } else {
          final saved = _savedFile;
          if (saved != null && _contains(oldEntity, saved, isDirectory)) {
            final moved = _movedFile(oldEntity, newEntity, saved, isDirectory);
            preferences.setLastOpenedDraft(
              preferences.preferences.lastOpenedDraft!.copyWith(
                relativeFilePath: _relativePath(moved),
              ),
            );
          }
        }
      } finally {
        notifyListeners();
      }
    }
  }

  void handleEntityTrashed(
    FileSystemEntity trashedEntity, {
    required bool isDirectory,
  }) {
    _relativePath(trashedEntity);
    final file = activeFile;
    final saved = _savedFile;
    if (file != null && _contains(trashedEntity, file, isDirectory)) {
      _closeDraft();
    }
    if (saved != null && _contains(trashedEntity, saved, isDirectory)) {
      preferences.clearLastOpenedDraft();
    }
  }

  void reloadAfterFastForward() {
    final file = activeFile;
    if (file == null) {
      final saved = _savedFile;
      if (saved != null && !saved.existsSync()) {
        preferences.clearLastOpenedDraft();
      }
      return;
    }
    if (!file.existsSync()) {
      handleEntityTrashed(file, isDirectory: false);
      return;
    }
    final Draft updated;
    try {
      updated = library.read(file);
    } on LibraryException {
      handleEntityTrashed(file, isDirectory: false);
      rethrow;
    } on FileSystemException {
      handleEntityTrashed(file, isDirectory: false);
      rethrow;
    }
    final previous = activeDraft;
    activeDraft = updated;
    if (previous?.text == updated.text &&
        previous?.lineEnding == updated.lineEnding &&
        previous?.hasBom == updated.hasBom) {
      return;
    }
    editorHandle.reloadFromDisk(updated);
    cursorOffset = cursorOffset.clamp(0, updated.text.length);
    persistPosition();
    notifyListeners();
  }

  void _closeDraft() {
    activeFile = null;
    activeDraft = null;
    editorGeneration++;
    updatePosition(0, 0);
    notifyListeners();
  }

  File? get _savedFile {
    final last = preferences.preferences.lastOpenedDraft;
    if (last == null || last.projectFolderName != p.basename(project.path)) {
      return null;
    }
    return File(p.joinAll([project.path, ...last.relativeFilePath.split('/')]));
  }

  String _relativePath(FileSystemEntity entity) {
    final root = p.normalize(project.absolute.path);
    final path = p.normalize(entity.absolute.path);
    if (!p.isWithin(root, path)) {
      throw const LibraryException('作品内のファイルを指定してください。');
    }
    return p.split(p.relative(path, from: root)).join('/');
  }

  bool _contains(FileSystemEntity entity, File file, bool isDirectory) {
    final path = p.normalize(entity.absolute.path);
    final filePath = p.normalize(file.absolute.path);
    return p.equals(path, filePath) ||
        (isDirectory && p.isWithin(path, filePath));
  }

  File _movedFile(
    FileSystemEntity oldEntity,
    FileSystemEntity newEntity,
    File file,
    bool isDirectory,
  ) => isDirectory
      ? File(
          p.join(newEntity.path, p.relative(file.path, from: oldEntity.path)),
        )
      : File(newEntity.path);

  void persistPosition() {
    final file = activeFile;
    if (file == null) return;
    final folder = p.basename(project.path);
    final relative = _relativePath(file);
    final previous = preferences.preferences.lastOpenedDraft;
    if (previous?.projectFolderName == folder &&
        previous?.relativeFilePath == relative &&
        previous?.cursorOffset == cursorOffset &&
        previous?.scrollOffset == scrollOffset) {
      return;
    }
    preferences.setLastOpenedDraft(
      LastOpenedDraft(
        projectFolderName: folder,
        relativeFilePath: relative,
        cursorOffset: cursorOffset,
        scrollOffset: scrollOffset,
        updatedAtIso: DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }
}
