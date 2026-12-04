#ifndef NOVELLOG_GIT_SYNC_H
#define NOVELLOG_GIT_SYNC_H

#include <stddef.h>

/* Git 同期処理の結果コードです。 */
enum novellog_sync_result {
    NOVELLOG_SYNC_OK = 0,
    NOVELLOG_SYNC_FAILED = 1,
    NOVELLOG_SYNC_AUTH_FAILED = 2,
    NOVELLOG_SYNC_PERMISSION_DENIED = 3,
    NOVELLOG_SYNC_CERTIFICATE_FAILED = 4,
    NOVELLOG_SYNC_OFFLINE = 5,
    NOVELLOG_SYNC_NON_FAST_FORWARD = 6,
    NOVELLOG_SYNC_NOT_FAST_FORWARD = 7,
    NOVELLOG_SYNC_DIRTY = 8,
    NOVELLOG_SYNC_STALE = 9,
    NOVELLOG_SYNC_BLOCKED = 10
};

/* fetch 結果を受け取るコールバック型です。 */
typedef void (*novellog_fetch_report)(
    const char *branch, const char *head, const char *remote_head,
    size_t ahead, size_t behind, void *payload);

/* origin から単一ブランチを fetch し、ahead/behind を報告します。 */
int novellog_sync_fetch(
    const char *path, const char *branch, const char *token,
    const char *certificates, int allow_file_url,
    novellog_fetch_report report, void *payload);

/* 現在 HEAD が一致することを確認し、force なしで単一ブランチを push します。 */
int novellog_sync_push(
    const char *path, const char *branch, const char *head,
    const char *token, const char *certificates, int allow_file_url);

/* 作業ツリーがクリーンであることを確認し、安全に fast-forward します。 */
int novellog_sync_fast_forward(
    const char *path, const char *branch, const char *head,
    const char *target);

#endif
