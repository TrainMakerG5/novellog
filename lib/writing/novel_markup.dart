import 'dart:convert';

import 'package:material_ui/material_ui.dart' show StringCharacters;

/// 小説記法を解析した結果の一部分です。
sealed class NovelToken {
  const NovelToken();
}

/// 通常の本文テキストを表すトークンです。
final class PlainTextToken extends NovelToken {
  /// テキストを指定してトークンを生成します。
  const PlainTextToken(this.text);

  /// 本文テキストです。
  final String text;

  @override
  bool operator ==(Object other) =>
      other is PlainTextToken && text == other.text;

  @override
  int get hashCode => Object.hash(PlainTextToken, text);

  @override
  String toString() => 'PlainTextToken($text)';
}

/// ルビ（振り仮名）付きの語句を表すトークンです。
final class RubyToken extends NovelToken {
  /// 親文字とルビを指定してトークンを生成します。
  const RubyToken({
    required this.base,
    required this.ruby,
    this.hasExplicitPipe = true,
  });

  /// ルビを振る親文字です。
  final String base;

  /// 親文字に添えるルビ文字列です。
  final String ruby;

  /// 明示的な区切り記号 `｜`（または `|`）から始まったかどうかです。
  final bool hasExplicitPipe;

  @override
  bool operator ==(Object other) =>
      other is RubyToken &&
      base == other.base &&
      ruby == other.ruby &&
      hasExplicitPipe == other.hasExplicitPipe;

  @override
  int get hashCode => Object.hash(RubyToken, base, ruby, hasExplicitPipe);

  @override
  String toString() =>
      'RubyToken(base: $base, ruby: $ruby, hasExplicitPipe: $hasExplicitPipe)';
}

/// 傍点付きの強調語句を表すトークンです。
final class BoutenToken extends NovelToken {
  /// 強調対象テキストを指定してトークンを生成します。
  const BoutenToken(this.text);

  /// 傍点を付ける対象テキストです。
  final String text;

  @override
  bool operator ==(Object other) => other is BoutenToken && text == other.text;

  @override
  int get hashCode => Object.hash(BoutenToken, text);

  @override
  String toString() => 'BoutenToken($text)';
}

/// 原稿のエクスポート形式です。
enum ExportFormat {
  narou,
  kakuyomu,
  html,
  plainText;

  /// 画面に表示する日本語の形式名です。
  String get label => switch (this) {
    narou => '小説家になろう',
    kakuyomu => 'カクヨム',
    html => 'HTML',
    plainText => 'プレーンテキスト',
  };

  /// この出力形式における既定のファイル拡張子です。
  String get defaultExtension => this == html ? '.html' : '.txt';
}

/// プレーンテキスト出力時のルビの変換方式です。
enum PlainTextRubyMode {
  strip,
  parentheses;

  /// 画面に表示する日本語の選択肢名です。
  String get label => switch (this) {
    strip => 'ルビを削除',
    parentheses => '括弧で展開',
  };
}

/// 章単位のエクスポート入力を表すデータです。
class ExportChapter {
  /// 章タイトルと本文を指定して生成します。
  const ExportChapter({required this.title, required this.content});

  /// 章のタイトルです。
  final String title;

  /// 章の本文テキストです。
  final String content;
}

/// 改行を正規化し、ルビと傍点を本文から読み取ります。
class NovelMarkupParser {
  static const _lineFeed = 0x0a;
  static const _openingBracket = 0x300a;
  static const _closingBracket = 0x300b;
  static const _fullwidthPipe = 0xff5c;
  static const _halfwidthPipe = 0x7c;

  /// 指定した Unicode スカラ値が暗黙ルビ対象の漢字かどうかを返します。
  static bool isKanjiRune(int rune) =>
      (rune >= 0x4e00 && rune <= 0x9fff) ||
      (rune >= 0x3400 && rune <= 0x4dbf) ||
      (rune >= 0xf900 && rune <= 0xfaff) ||
      (rune >= 0x20000 && rune <= 0x3134f) ||
      rune == 0x3005 ||
      rune == 0x3007;

  /// 小説本文を解析してトークン列へ分解します。
  static List<NovelToken> parse(String source) {
    final text = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final tokens = <NovelToken>[];
    var plainStart = 0;
    var pipe = -1;
    var index = 0;

    void flushPlain(int end) {
      if (plainStart < end) {
        tokens.add(PlainTextToken(text.substring(plainStart, end)));
      }
    }

    while (index < text.length) {
      final codeUnit = text.codeUnitAt(index);
      if (codeUnit == _lineFeed) {
        pipe = -1;
      } else if (codeUnit == _fullwidthPipe || codeUnit == _halfwidthPipe) {
        pipe = index;
      }
      if (codeUnit != _openingBracket) {
        index++;
        continue;
      }

      final opening = index;
      final explicitPipe = pipe;
      pipe = -1;
      if (text.startsWith('《《', opening)) {
        final contentStart = opening + 2;
        index = contentStart;
        while (index < text.length &&
            text.codeUnitAt(index) != _lineFeed &&
            !text.startsWith('》》', index)) {
          index++;
        }
        if (text.startsWith('》》', index)) {
          if (index > contentStart) {
            flushPlain(opening);
            tokens.add(BoutenToken(text.substring(contentStart, index)));
            plainStart = index + 2;
          }
          index += 2;
        }
        continue;
      }

      final rubyStart = ++index;
      final hasExplicitPipe = explicitPipe >= 0;
      var baseStart = hasExplicitPipe ? explicitPipe + 1 : opening;
      if (!hasExplicitPipe) {
        // サロゲートペアの拡張漢字も含めて Unicode コードポイント単位でさかのぼります。
        while (baseStart > plainStart) {
          final prevUnit = text.codeUnitAt(baseStart - 1);
          var step = 1;
          var rune = prevUnit;
          if (prevUnit >= 0xdc00 &&
              prevUnit <= 0xdfff &&
              baseStart - 2 >= plainStart) {
            final highUnit = text.codeUnitAt(baseStart - 2);
            if (highUnit >= 0xd800 && highUnit <= 0xdbff) {
              rune =
                  0x10000 + ((highUnit - 0xd800) << 10) + (prevUnit - 0xdc00);
              step = 2;
            }
          }
          if (!isKanjiRune(rune)) break;
          baseStart -= step;
        }
        if (baseStart == opening) continue;
      }

      while (index < text.length) {
        final unit = text.codeUnitAt(index);
        if (unit == _lineFeed ||
            unit == _closingBracket ||
            unit == _openingBracket ||
            unit == _fullwidthPipe ||
            unit == _halfwidthPipe) {
          break;
        }
        index++;
      }
      if (index < text.length && text.codeUnitAt(index) == _closingBracket) {
        if (baseStart < opening && index > rubyStart) {
          flushPlain(hasExplicitPipe ? explicitPipe : baseStart);
          tokens.add(
            RubyToken(
              base: text.substring(baseStart, opening),
              ruby: text.substring(rubyStart, index),
              hasExplicitPipe: hasExplicitPipe,
            ),
          );
          plainStart = index + 1;
        }
        index++;
      }
    }
    flushPlain(text.length);
    return tokens;
  }
}

/// 小説記法を投稿先や閲覧用途に合う形式へ変換します。
class NovelExporter {
  static const _htmlEscape = HtmlEscape(
    HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true),
  );

  /// 単一の原稿テキストを指定した形式で変換します。
  static String export(
    String source, {
    required ExportFormat format,
    PlainTextRubyMode plainTextRubyMode = PlainTextRubyMode.strip,
  }) {
    final output = StringBuffer();
    for (final token in NovelMarkupParser.parse(source)) {
      output.write(switch (token) {
        PlainTextToken(:final text) =>
          format == ExportFormat.html ? _htmlEscape.convert(text) : text,
        RubyToken(:final base, :final ruby) => switch (format) {
          ExportFormat.narou || ExportFormat.kakuyomu => '｜$base《$ruby》',
          ExportFormat.html =>
            '<ruby>${_htmlEscape.convert(base)}<rp>（</rp>'
                '<rt>${_htmlEscape.convert(ruby)}</rt><rp>）</rp></ruby>',
          ExportFormat.plainText =>
            plainTextRubyMode == PlainTextRubyMode.strip
                ? base
                : '$base（$ruby）',
        },
        BoutenToken(:final text) => switch (format) {
          ExportFormat.narou =>
            text.characters.map((char) => '｜$char《・》').join(),
          ExportFormat.kakuyomu => '《《$text》》',
          ExportFormat.html =>
            '<em class="bouten">${_htmlEscape.convert(text)}</em>',
          ExportFormat.plainText => text,
        },
      });
    }

    final body = output.toString();
    if (format != ExportFormat.html) return body;
    return body
        .split('\n')
        .map((line) => line.isEmpty ? '<p><br></p>' : '<p>$line</p>')
        .join('\n');
  }

  /// 複数の章データをまとめて指定した形式で変換します。
  static String exportChapters(
    List<ExportChapter> chapters, {
    required ExportFormat format,
    PlainTextRubyMode plainTextRubyMode = PlainTextRubyMode.strip,
  }) {
    final isHtml = format == ExportFormat.html;
    return chapters
        .map((chapter) {
          final body = export(
            chapter.content,
            format: format,
            plainTextRubyMode: plainTextRubyMode,
          );
          final title = isHtml
              ? '<h2>${_htmlEscape.convert(chapter.title)}</h2>'
              : chapter.title;
          return '$title\n$body';
        })
        .join(isHtml ? '\n' : '\n\n');
  }
}
