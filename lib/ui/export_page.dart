import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../writing/novel_markup.dart';

/// 原稿または章一覧を指定した出力形式へ変換し、コピーや保存を行う画面です。
class ExportPage extends StatefulWidget {
  /// 出力画面を生成します。
  ///
  /// [text] または [chapters] のいずれかを必ず指定してください。
  const ExportPage({
    super.key,
    required this.title,
    this.text,
    this.chapters,
    this.targetDirectory,
    this.suggestedFileName,
    this.validateFileName,
  }) : assert(text != null || chapters != null);

  /// 画面タイトルまたは出力ファイルの既定名に使う作品名・原稿名です。
  final String title;

  /// 単一原稿として出力する本文テキストです。
  final String? text;

  /// 複数章をまとめて出力する場合の章リストです。
  final List<ExportChapter>? chapters;

  /// ファイル保存機能を有効にする場合の出力先ディレクトリです。
  final Directory? targetDirectory;

  /// ファイル保存ダイアログで初期提案するベースファイル名（拡張子なし可）です。
  final String? suggestedFileName;

  /// 任意の追加ファイル名検証コールバックです。エラーメッセージを返します。
  final String? Function(String fileName)? validateFileName;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  static final RegExp _invalidNameChars = RegExp(r'[<>:"/\\|?*\x00-\x1f]');
  static final RegExp _windowsReservedName = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$',
    caseSensitive: false,
  );

  ExportFormat _format = ExportFormat.narou;
  PlainTextRubyMode _plainTextRubyMode = PlainTextRubyMode.strip;
  bool _saving = false;

  String get _exportedText {
    final chapters = widget.chapters;
    if (chapters != null) {
      return NovelExporter.exportChapters(
        chapters,
        format: _format,
        plainTextRubyMode: _plainTextRubyMode,
      );
    }
    return NovelExporter.export(
      widget.text ?? '',
      format: _format,
      plainTextRubyMode: _plainTextRubyMode,
    );
  }

  String _buildDefaultFileName() {
    final rawBase = (widget.suggestedFileName ?? widget.title).trim();
    final stem = _stripKnownExtension(rawBase.isEmpty ? '出力原稿' : rawBase);
    final sanitized = stem.replaceAll(_invalidNameChars, '_').trim();
    final base = sanitized.isEmpty ? '出力原稿' : sanitized;
    return '$base${_format.defaultExtension}';
  }

  String _stripKnownExtension(String name) {
    final lower = name.toLowerCase();
    for (final ext in const ['.txt', '.md', '.markdown', '.html', '.htm']) {
      if (lower.endsWith(ext) && name.length > ext.length) {
        return name.substring(0, name.length - ext.length);
      }
    }
    return name;
  }

  String? _validateExportFileName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'ファイル名を入力してください。';
    }
    if (trimmed == '.' || trimmed == '..') {
      return 'このファイル名は使用できません。';
    }
    if (trimmed.endsWith('.')) {
      return '末尾にピリオドは使用できません。';
    }
    if (_invalidNameChars.hasMatch(trimmed)) {
      return 'ファイル名に使えない記号が含まれています。';
    }
    if (_windowsReservedName.hasMatch(trimmed)) {
      return '予約されたファイル名は使用できません。';
    }
    if (utf8.encode(trimmed).length > 255) {
      return 'ファイル名が長すぎます（255 バイト以内）。';
    }
    return widget.validateFileName?.call(trimmed);
  }

  Future<void> _copyToClipboard(String exported) async {
    await Clipboard.setData(ClipboardData(text: exported));
    if (!mounted) return;
    _showMessage('クリップボードにコピーしました。');
  }

  Future<void> _saveToFile(String exported) async {
    final directory = widget.targetDirectory;
    if (directory == null || _saving) return;

    final fileName = await _askExportFileName();
    if (fileName == null || !mounted) return;

    final canonicalDir = p.normalize(directory.absolute.path);
    final targetPath = p.normalize(p.join(canonicalDir, fileName));
    if (!p.isWithin(canonicalDir, targetPath)) {
      _showMessage('出力先フォルダの外へは保存できません。');
      return;
    }

    final targetFile = File(targetPath);
    if (targetFile.existsSync()) {
      final overwrite = await _confirmOverwrite(fileName);
      if (!overwrite || !mounted) return;
    }

    setState(() => _saving = true);
    try {
      directory.createSync(recursive: true);
      final bytes = utf8.encode(exported);
      final tempFile = File(
        p.join(
          canonicalDir,
          '.novellog-export-${DateTime.now().microsecondsSinceEpoch}.tmp',
        ),
      );
      try {
        tempFile.writeAsBytesSync(bytes, flush: true);
        tempFile.renameSync(targetPath);
      } finally {
        if (tempFile.existsSync()) {
          tempFile.deleteSync();
        }
      }
      if (!mounted) return;
      _showMessage('「$fileName」に保存しました。');
    } on FileSystemException catch (error) {
      if (!mounted) return;
      _showMessage('ファイルへの保存に失敗しました: ${error.message}');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<String?> _askExportFileName() {
    return showDialog<String>(
      context: context,
      builder: (_) => _ExportFileNameDialog(
        initialName: _buildDefaultFileName(),
        validator: _validateExportFileName,
      ),
    );
  }

  Future<bool> _confirmOverwrite(String fileName) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('同名のファイルが既に存在します'),
        content: Text('「$fileName」を上書き保存しますか？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('上書き保存'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final exported = _exportedText;
    final chapters = widget.chapters;

    return Scaffold(
      appBar: AppBar(title: Text('エクスポート · ${widget.title}')),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('出力形式', style: theme.textTheme.titleSmall),
                      if (chapters != null) ...[
                        const SizedBox(width: 12),
                        Text(
                          '対象: ${chapters.length} 章',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final format in ExportFormat.values)
                        ChoiceChip(
                          label: Text(format.label),
                          selected: _format == format,
                          onSelected: (_) => setState(() => _format = format),
                        ),
                    ],
                  ),
                  if (_format == ExportFormat.plainText) ...[
                    const SizedBox(height: 12),
                    Text('ルビの扱い', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final mode in PlainTextRubyMode.values)
                          ChoiceChip(
                            label: Text(mode.label),
                            selected: _plainTextRubyMode == mode,
                            onSelected: (_) =>
                                setState(() => _plainTextRubyMode = mode),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                children: [
                  Text('変換プレビュー', style: theme.textTheme.titleSmall),
                  const Spacer(),
                  Text(
                    '${exported.characters.length} 文字',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLowest,
                    border: Border.all(color: colorScheme.outlineVariant),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: SelectableText(
                        exported.isEmpty ? '（出力内容はありません）' : exported,
                        style: const TextStyle(fontSize: 14, height: 1.6),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _copyToClipboard(exported),
                      icon: const Icon(Icons.copy),
                      label: const Text('クリップボードにコピー'),
                    ),
                  ),
                  if (widget.targetDirectory != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _saving ? null : () => _saveToFile(exported),
                        icon: const Icon(Icons.save_alt),
                        label: Text(_saving ? '保存中…' : 'ファイルに保存'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportFileNameDialog extends StatefulWidget {
  const _ExportFileNameDialog({
    required this.initialName,
    required this.validator,
  });

  final String initialName;
  final String? Function(String fileName) validator;

  @override
  State<_ExportFileNameDialog> createState() => _ExportFileNameDialogState();
}

class _ExportFileNameDialogState extends State<_ExportFileNameDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    final error = widget.validator(trimmed);
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('エクスポート先のファイル名'),
      content: TextFormField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: 'ファイル名', errorText: _errorText),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        onFieldSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
