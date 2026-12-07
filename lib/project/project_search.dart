import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import 'project_config.dart';

/// 検索対象とする範囲を表します。
enum SearchMode { all, filename, content }

/// 検索で一致したファイルまたは行の情報を保持します。
class SearchMatch {
  const SearchMatch({
    required this.file,
    required this.relativePath,
    required this.fileName,
    required this.role,
    required this.isFilenameMatch,
    required this.lineNumber,
    required this.snippet,
    required this.matchStartInSnippet,
    required this.matchEndInSnippet,
  });

  final File file;
  final String relativePath;
  final String fileName;
  final DirectoryRole? role;
  final bool isFilenameMatch;
  final int? lineNumber;
  final String snippet;
  final int matchStartInSnippet;
  final int matchEndInSnippet;
}

/// プロジェクト検索の一致結果と走査件数を保持します。
class ProjectSearchResult {
  const ProjectSearchResult({
    required this.matches,
    required this.skippedCount,
    required this.searchedFileCount,
  });

  final List<SearchMatch> matches;
  final int skippedCount;
  final int searchedFileCount;
}

/// プロジェクト内の原稿をファイル名と本文から検索します。
class ProjectSearch {
  static const _extensions = {'.txt', '.md', '.markdown'};
  static const _snippetWidth = 120;

  /// ファイル名はファイルごと、本文は一致する行ごとに結果を返します。
  static ProjectSearchResult search(
    Directory project,
    String query, {
    SearchMode mode = SearchMode.all,
    Set<DirectoryRole>? roles,
    ProjectConfig? config,
    int maxMatches = 200,
  }) {
    final term = query.trim();
    if (term.isEmpty || maxMatches <= 0) {
      return const ProjectSearchResult(
        matches: [],
        skippedCount: 0,
        searchedFileCount: 0,
      );
    }
    final pattern = RegExp(
      RegExp.escape(term),
      caseSensitive: false,
      unicode: true,
    );
    final root = Directory(p.normalize(project.absolute.path));
    final roleDirectories = (config ?? ProjectConfig.loadSafe(root))
        .resolveDirectories(root);
    final matches = <SearchMatch>[];
    var skippedCount = 0;
    var searchedFileCount = 0;

    void searchFile(File file, DirectoryRole? role) {
      final String content;
      try {
        if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
            FileSystemEntityType.file) {
          return;
        }
        // UTF-8 の復号時に、先頭の BOM が取り除かれます。
        content = utf8.decode(file.readAsBytesSync());
      } on FormatException {
        skippedCount++;
        return;
      } on FileSystemException {
        skippedCount++;
        return;
      }
      searchedFileCount++;

      final name = p.basename(file.path);
      final relativePath = p
          .split(p.relative(file.path, from: root.path))
          .join('/');
      if (mode != SearchMode.content) {
        final match = pattern.firstMatch(name);
        if (match != null) {
          matches.add(
            SearchMatch(
              file: file,
              relativePath: relativePath,
              fileName: name,
              role: role,
              isFilenameMatch: true,
              lineNumber: null,
              snippet: name,
              matchStartInSnippet: match.start,
              matchEndInSnippet: match.end,
            ),
          );
        }
      }
      if (mode == SearchMode.filename || matches.length >= maxMatches) return;
      for (final (index, line) in LineSplitter.split(content).indexed) {
        final trimmed = line.trim();
        final match = pattern.firstMatch(trimmed);
        if (match == null) continue;
        final snippet = _buildSnippet(trimmed, match);
        matches.add(
          SearchMatch(
            file: file,
            relativePath: relativePath,
            fileName: name,
            role: role,
            isFilenameMatch: false,
            lineNumber: index + 1,
            snippet: snippet.text,
            matchStartInSnippet: snippet.start,
            matchEndInSnippet: snippet.end,
          ),
        );
        if (matches.length >= maxMatches) return;
      }
    }

    void searchDirectory(Directory directory, DirectoryRole? inheritedRole) {
      final List<FileSystemEntity> entries;
      try {
        if (FileSystemEntity.typeSync(directory.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          return;
        }
        entries = directory.listSync(followLinks: false)
          ..sort((a, b) => a.path.compareTo(b.path));
      } on FileSystemException {
        return;
      }
      var role = inheritedRole;
      for (final entry in roleDirectories.entries) {
        if (p.equals(entry.value.path, directory.path)) {
          role = entry.key;
          break;
        }
      }
      for (final entry in entries) {
        if (matches.length >= maxMatches) return;
        final name = p.basename(entry.path);
        if (name.startsWith('.')) continue;
        if (entry is Directory) {
          searchDirectory(entry, role);
        } else if (entry is File &&
            _extensions.contains(p.extension(name).toLowerCase()) &&
            (roles == null || roles.isEmpty || roles.contains(role))) {
          searchFile(entry, role);
        }
      }
    }

    searchDirectory(root, null);
    return ProjectSearchResult(
      matches: matches,
      skippedCount: skippedCount,
      searchedFileCount: searchedFileCount,
    );
  }

  static ({String text, int start, int end}) _buildSnippet(
    String line,
    Match match,
  ) {
    final matchLength = match.end - match.start;
    final width = math.max(_snippetWidth, matchLength);
    if (line.length <= width) {
      return (text: line, start: match.start, end: match.end);
    }
    final centeredStart = match.start - (width - matchLength) ~/ 2;
    var left = centeredStart.clamp(0, line.length - width);
    var right = left + width;
    if (_isLowSurrogateAt(line, left)) left--;
    if (_isLowSurrogateAt(line, right)) right++;

    final window = line.substring(left, right);
    final trimmedLeft = window.trimLeft();
    final prefix = left == 0 ? '' : '…';
    final suffix = right == line.length ? '' : '…';
    final offset = prefix.length - left - (window.length - trimmedLeft.length);
    return (
      text: '$prefix${trimmedLeft.trimRight()}$suffix',
      start: match.start + offset,
      end: match.end + offset,
    );
  }

  static bool _isLowSurrogateAt(String text, int index) {
    if (index >= text.length) return false;
    final unit = text.codeUnitAt(index);
    return unit >= 0xdc00 && unit <= 0xdfff;
  }
}
