import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

/// 文字数推移グラフの表示期間を表します。
enum WordCountPeriod {
  /// 直近 7 日間です。
  sevenDays,

  /// 直近 30 日間です。
  thirtyDays,

  /// 記録がある全期間です。
  allTime,
}

/// 1 日分の文字数スナップショットと前日比を保持します。
class WordCountPoint {
  /// 日付、総文字数、前日比を指定して生成します。
  const WordCountPoint({
    required this.date,
    required this.totalCharacters,
    required this.delta,
  });

  /// 集計対象の日付（ローカル時刻の 0 時 0 分）です。
  final DateTime date;

  /// その時点の総文字数です。
  final int totalCharacters;

  /// 直前の記録日からの増減文字数です。
  final int delta;
}

/// 文字数推移画面のサマリーカードに表示する統計情報です。
class WordCountSummary {
  /// 総文字数、本日の増減、7 日間平均増減を指定して生成します。
  const WordCountSummary({
    required this.totalCharacters,
    required this.todayDelta,
    required this.sevenDayAverageDelta,
  });

  /// 最新の総文字数です。
  final int totalCharacters;

  /// 本日の増減文字数です。
  final int todayDelta;

  /// 直近 7 日間の 1 日あたり平均増減文字数です。
  final double sevenDayAverageDelta;
}

/// 作品ごとの日別書記素文字数スナップショットをアプリ領域内の JSON に記録します。
class WordCountLog {
  /// 保存先のアプリメタデータルートと任意の現在時刻取得関数を指定して生成します。
  WordCountLog(Directory metadataRoot, {DateTime Function()? now})
    : metadataRoot = Directory(p.normalize(metadataRoot.absolute.path)),
      _now = now ?? DateTime.now;

  /// 統計 JSON を保存するアプリメタデータルートです（作品フォルダ外に配置します）。
  final Directory metadataRoot;

  final DateTime Function() _now;

  static const String _fileName = 'word_count_log.json';
  static const String _stagingPrefix = '.novellog-wc-';
  static const Set<String> _draftExtensions = {'.txt', '.md', '.markdown'};

  File get _logFile => File(p.join(metadataRoot.path, _fileName));

  /// 指定ディレクトリ配下の対応原稿ファイルから書記素単位の総文字数を算出します。
  ///
  /// 隠し項目（`.` 始まり）とシンボリックリンクは除外し、読めないファイルは無視します。
  int countDirectoryCharacters(Directory project) {
    final rootPath = p.normalize(project.absolute.path);
    if (FileSystemEntity.typeSync(rootPath, followLinks: false) !=
        FileSystemEntityType.directory) {
      return 0;
    }
    return _countRecursive(Directory(rootPath));
  }

  int _countRecursive(Directory directory) {
    var total = 0;
    final List<FileSystemEntity> children;
    try {
      children = directory.listSync(followLinks: false);
    } on FileSystemException {
      return 0;
    }

    for (final entity in children) {
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;

      final FileSystemEntityType type;
      try {
        type = FileSystemEntity.typeSync(entity.path, followLinks: false);
      } on FileSystemException {
        continue;
      }

      if (type == FileSystemEntityType.directory) {
        total += _countRecursive(Directory(entity.path));
      } else if (type == FileSystemEntityType.file && _isDraft(name)) {
        total += _countFileCharacters(File(entity.path));
      }
    }
    return total;
  }

  int _countFileCharacters(File file) {
    final List<int> bytes;
    try {
      bytes = file.readAsBytesSync();
    } on FileSystemException {
      return 0;
    }

    final hasBom =
        bytes.length >= 3 &&
        bytes[0] == 239 &&
        bytes[1] == 187 &&
        bytes[2] == 191;
    final String text;
    try {
      text = utf8.decode(hasBom ? bytes.sublist(3) : bytes);
    } on FormatException {
      return 0;
    }

    final normalized = text.replaceAll(RegExp(r'\r\n|\r'), '\n');
    final lines = '\n'.allMatches(normalized).length + 1;
    // 改行を LF へ正規化したうえで、書記素総数から改行文字数を差し引きます。
    return normalized.characters.length - lines + 1;
  }

  /// 指定された作品の文字数スナップショットを日付単位で記録します。
  void recordSnapshot(
    Directory project,
    int totalCharacters, {
    DateTime? date,
  }) {
    final safeCount = totalCharacters < 0 ? 0 : totalCharacters;
    final day = _dateOnly(date ?? _now());
    final dayKey = _formatDate(day);
    final key = _projectKey(project);

    final allData = _readAll();
    final projectMap = Map<String, int>.from(allData[key] ?? const {});
    projectMap[dayKey] = safeCount;
    allData[key] = _sortedDayMap(projectMap);
    _writeAll(allData);
  }

  /// 指定された作品ディレクトリの総文字数を集計して本日のスナップショットとして保存します。
  int recordDirectorySnapshot(Directory project, {DateTime? date}) {
    final count = countDirectoryCharacters(project);
    recordSnapshot(project, count, date: date);
    return count;
  }

  /// 指定された作品に記録されている日付別スナップショットを昇順で返します。
  Map<String, int> snapshots(Directory project) {
    final allData = _readAll();
    final raw = allData[_projectKey(project)];
    if (raw == null || raw.isEmpty) return const {};
    return Map.unmodifiable(_sortedDayMap(raw));
  }

  /// 指定期間の日別推移データ（累積文字数と増減）を返します。
  List<WordCountPoint> series(
    Directory project,
    WordCountPeriod period, {
    DateTime? asOf,
  }) {
    final end = _dateOnly(asOf ?? _now());
    final recorded = _parsedSnapshots(project);

    if (period == WordCountPeriod.allTime && recorded.isEmpty) {
      return const [];
    }

    final DateTime start;
    final DateTime actualEnd;
    switch (period) {
      case WordCountPeriod.sevenDays:
        start = DateTime(end.year, end.month, end.day - 6);
        actualEnd = end;
      case WordCountPeriod.thirtyDays:
        start = DateTime(end.year, end.month, end.day - 29);
        actualEnd = end;
      case WordCountPeriod.allTime:
        start = recorded.first.date;
        final latest = recorded.last.date;
        actualEnd = latest.isAfter(end) ? latest : end;
    }

    final byDate = <DateTime, int>{
      for (final entry in recorded) entry.date: entry.total,
    };

    var runningTotal = 0;
    var hasPrior = false;
    for (final entry in recorded) {
      if (entry.date.isBefore(start)) {
        runningTotal = entry.total;
        hasPrior = true;
      } else {
        break;
      }
    }

    final points = <WordCountPoint>[];
    for (
      var current = start;
      !current.isAfter(actualEnd);
      current = DateTime(current.year, current.month, current.day + 1)
    ) {
      final value = byDate[current];
      if (value != null) {
        final delta = hasPrior ? value - runningTotal : 0;
        runningTotal = value;
        hasPrior = true;
        points.add(
          WordCountPoint(date: current, totalCharacters: value, delta: delta),
        );
      } else {
        points.add(
          WordCountPoint(
            date: current,
            totalCharacters: runningTotal,
            delta: 0,
          ),
        );
      }
    }
    return points;
  }

  /// 現在の総文字数・本日の増減・7 日間平均増減をまとめて返します。
  WordCountSummary summary(Directory project, {DateTime? asOf}) {
    final sevenDays = series(project, WordCountPeriod.sevenDays, asOf: asOf);
    final totalCharacters = sevenDays.last.totalCharacters;
    final todayDelta = sevenDays.last.delta;
    final totalDelta = sevenDays.fold<int>(0, (sum, p) => sum + p.delta);
    return WordCountSummary(
      totalCharacters: totalCharacters,
      todayDelta: todayDelta,
      sevenDayAverageDelta: totalDelta / 7.0,
    );
  }

  List<({DateTime date, int total})> _parsedSnapshots(Directory project) {
    final map = snapshots(project);
    final result = <({DateTime date, int total})>[];
    for (final entry in map.entries) {
      final parsed = _parseDate(entry.key);
      if (parsed != null) {
        result.add((date: parsed, total: entry.value));
      }
    }
    result.sort((a, b) => a.date.compareTo(b.date));
    return result;
  }

  Map<String, Map<String, int>> _readAll() {
    try {
      if (!_logFile.existsSync()) return {};
      final decoded = jsonDecode(_logFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return {};
      final projectsRaw = decoded['projects'];
      if (projectsRaw is! Map<String, dynamic>) return {};

      final result = <String, Map<String, int>>{};
      for (final projectEntry in projectsRaw.entries) {
        final rawDays = projectEntry.value;
        if (rawDays is! Map<String, dynamic>) continue;
        final days = <String, int>{};
        for (final dayEntry in rawDays.entries) {
          final parsedDate = _parseDate(dayEntry.key);
          final value = dayEntry.value;
          if (parsedDate != null && value is int && value >= 0) {
            days[_formatDate(parsedDate)] = value;
          }
        }
        if (days.isNotEmpty) {
          result[projectEntry.key] = _sortedDayMap(days);
        }
      }
      return result;
    } on FormatException {
      return {};
    } on FileSystemException {
      return {};
    }
  }

  void _writeAll(Map<String, Map<String, int>> data) {
    metadataRoot.createSync(recursive: true);
    final payload = {'schemaVersion': 1, 'projects': data};
    final bytes = utf8.encode(jsonEncode(payload));
    final staging = metadataRoot.createTempSync(_stagingPrefix);
    try {
      final temporary = File(p.join(staging.path, 'log.json'));
      temporary.writeAsBytesSync(bytes, flush: true);
      temporary.renameSync(_logFile.path);
    } finally {
      try {
        if (staging.existsSync()) {
          staging.deleteSync(recursive: true);
        }
      } on FileSystemException {
        // 一時領域の削除失敗では記録完了を妨げません。
      }
    }
  }

  String _projectKey(Directory project) {
    final normalized = p.normalize(project.absolute.path);
    final base = p.basename(normalized);
    return base.isEmpty ? normalized : base;
  }

  static bool _isDraft(String name) =>
      _draftExtensions.contains(p.extension(name).toLowerCase());

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static String _formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime? _parseDate(String raw) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final candidate = DateTime(year, month, day);
    if (candidate.year != year ||
        candidate.month != month ||
        candidate.day != day) {
      return null;
    }
    return candidate;
  }

  static Map<String, int> _sortedDayMap(Map<String, int> source) {
    final keys = source.keys.toList()..sort();
    return {for (final key in keys) key: source[key]!};
  }
}
