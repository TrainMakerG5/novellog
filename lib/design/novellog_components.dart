import 'package:material_ui/material_ui.dart';

import 'novellog_tokens.dart';

/// 1px 罫線と落ち着いた紙面トーンで構成する汎用セクションカードです。
class NovellogSectionCard extends StatelessWidget {
  /// 表示する子ウィジェットと任意のヘッダー情報・タップ動作を指定して生成します。
  const NovellogSectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padding,
    this.backgroundColor,
    this.onTap,
  });

  /// カード上部に表示する見出し文字列です。
  final String? title;

  /// 見出し直下に表示する補足文字列です。
  final String? subtitle;

  /// ヘッダー右端に配置する補助ウィジェットです。
  final Widget? trailing;

  /// カード本文となるウィジェットです。
  final Widget child;

  /// 内側余白の上書き値です。省略時は表示密度トークンに従います。
  final EdgeInsetsGeometry? padding;

  /// カード背景色の上書き値です。省略時は `NovellogTokens.cardSurface` を使用します。
  final Color? backgroundColor;

  /// カード全体をタップ可能にする場合のコールバックです。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final effectivePadding =
        padding ?? EdgeInsets.all(tokens.spacing.cardPadding);
    final hasHeader = title != null || subtitle != null || trailing != null;

    Widget content = Padding(
      padding: effectivePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasHeader) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (title != null)
                        Text(
                          title!,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (subtitle != null) ...[
                        SizedBox(height: tokens.spacing.xs),
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  SizedBox(width: tokens.spacing.sm),
                  trailing!,
                ],
              ],
            ),
            SizedBox(height: tokens.spacing.md),
          ],
          child,
        ],
      ),
    );

    if (onTap != null) {
      content = InkWell(
        onTap: onTap,
        borderRadius: tokens.radius.mediumBorderRadius,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.spacing.minTapTarget),
          child: content,
        ),
      );
    }

    return Material(
      color: backgroundColor ?? tokens.cardSurface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: tokens.radius.mediumBorderRadius,
        side: BorderSide(color: tokens.hairlineBorder, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

/// ステータスバッジのセマンティック種別を表します。
enum NovellogStatusKind { saved, editing, unsynced, conflict, error, info }

/// 保存・編集・同期・注意状態などをコンパクトに示すバッジです。
class NovellogStatusBadge extends StatelessWidget {
  /// ラベルと状態種別を指定して生成します。
  const NovellogStatusBadge({
    super.key,
    required this.label,
    required this.kind,
    this.icon,
    this.compact = false,
  });

  /// バッジ内に表示するテキストです。
  final String label;

  /// 配色を決めるステータス種別です。
  final NovellogStatusKind kind;

  /// 任意の先頭アイコンです。省略時は状態を示す小さなドットを表示します。
  final IconData? icon;

  /// 余白を詰めたコンパクト表示にするかどうかです。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final accent = switch (kind) {
      NovellogStatusKind.saved => tokens.status.saved,
      NovellogStatusKind.editing => tokens.status.editing,
      NovellogStatusKind.unsynced => tokens.status.unsynced,
      NovellogStatusKind.conflict => tokens.status.conflict,
      NovellogStatusKind.error => tokens.status.error,
      NovellogStatusKind.info => theme.colorScheme.primary,
    };

    final background = accent.withValues(alpha: isDark ? 0.18 : 0.11);
    final border = accent.withValues(alpha: isDark ? 0.45 : 0.36);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? tokens.spacing.sm : tokens.spacing.md,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: tokens.radius.smallBorderRadius,
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: compact ? 13 : 15, color: accent)
          else
            Container(
              width: compact ? 6 : 7,
              height: compact ? 6 : 7,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
          SizedBox(width: tokens.spacing.xs + 2),
          Flexible(
            child: Text(
              label,
              style:
                  (compact
                          ? theme.textTheme.labelSmall
                          : theme.textTheme.labelMedium)
                      ?.copyWith(color: accent, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// 一覧やキャンバスが空の状態を案内する共通プレースホルダーです。
class NovellogEmptyState extends StatelessWidget {
  /// アイコンとタイトル、任意の補足説明やアクションを指定して生成します。
  const NovellogEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.padding,
  });

  /// 中央に表示するアイコンです。
  final IconData icon;

  /// 主見出しのメッセージです。
  final String title;

  /// 補足説明文です。
  final String? message;

  /// 作成ボタンなど、次の行動を促す任意のウィジェットです。
  final Widget? action;

  /// 外側余白の上書き値です。
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);

    return Center(
      child: Padding(
        padding: padding ?? EdgeInsets.all(tokens.spacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: tokens.subtleSurface,
                  borderRadius: tokens.radius.largeBorderRadius,
                  border: Border.all(color: tokens.hairlineBorder, width: 1),
                ),
                child: Icon(
                  icon,
                  size: 28,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: tokens.spacing.md),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (message != null && message!.isNotEmpty) ...[
                SizedBox(height: tokens.spacing.sm),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (action != null) ...[
                SizedBox(height: tokens.spacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// エラーや注意喚起メッセージを表示する共通バナーです。
class NovellogErrorBanner extends StatelessWidget {
  /// メッセージ本文と任意のタイトル・再試行／閉じる操作を指定して生成します。
  const NovellogErrorBanner({
    super.key,
    required this.message,
    this.title,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.isWarning = false,
  });

  /// 表示するエラーまたは警告の詳細文です。
  final String message;

  /// 任意の短い見出しです。
  final String? title;

  /// 操作ボタンのラベルです（`onAction` と併用します）。
  final String? actionLabel;

  /// 操作ボタン押下時のコールバックです。
  final VoidCallback? onAction;

  /// バナーを閉じるボタンのコールバックです。
  final VoidCallback? onDismiss;

  /// エラーではなく注意（警告）トーンで表示するかどうかです。
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = NovellogTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final accent = isWarning ? tokens.status.conflict : tokens.status.error;
    final background = accent.withValues(alpha: isDark ? 0.16 : 0.08);
    final border = accent.withValues(alpha: isDark ? 0.45 : 0.35);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: tokens.radius.mediumBorderRadius,
        border: Border.all(color: border, width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(tokens.spacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                isWarning
                    ? Icons.warning_amber_rounded
                    : Icons.error_outline_rounded,
                color: accent,
                size: 20,
              ),
            ),
            SizedBox(width: tokens.spacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null && title!.isNotEmpty) ...[
                    Text(
                      title!,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: tokens.spacing.xs),
                  ],
                  Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  if (actionLabel != null && onAction != null) ...[
                    SizedBox(height: tokens.spacing.xs),
                    TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        minimumSize: Size(
                          tokens.spacing.minTapTarget,
                          tokens.spacing.minTapTarget,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: tokens.spacing.sm,
                        ),
                      ),
                      child: Text(actionLabel!),
                    ),
                  ],
                ],
              ),
            ),
            if (onDismiss != null)
              IconButton(
                tooltip: '閉じる',
                onPressed: onDismiss,
                icon: const Icon(Icons.close_rounded, size: 18),
                color: theme.colorScheme.onSurfaceVariant,
                constraints: BoxConstraints(
                  minWidth: tokens.spacing.minTapTarget,
                  minHeight: tokens.spacing.minTapTarget,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
