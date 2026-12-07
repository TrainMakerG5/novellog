#ifndef NOVELLOG_GIT_HISTORY_H
#define NOVELLOG_GIT_HISTORY_H

#include <git2.h>
#include <stdint.h>

enum novellog_history_result {
    NOVELLOG_HISTORY_OK,
    NOVELLOG_HISTORY_FAILED,
    NOVELLOG_HISTORY_BLOCKED,
    NOVELLOG_HISTORY_STALE,
    NOVELLOG_HISTORY_UNCHANGED
};

typedef void (*novellog_history_report)(
    const char *branch, const char *head, const char *tree,
    git_diff *changes, void *payload);

int novellog_git_review(
    const char *path, novellog_history_report report, void *payload);

int novellog_git_commit(
    const char *path, const char *branch, const char *head, const char *tree,
    const char *author, const char *email, const char *message);

enum {
    NOVELLOG_LOG_DEFAULT_LIMIT = 50,
    NOVELLOG_LOG_MAX_ENTRIES = 500,
    NOVELLOG_DIFF_MAX_FILES = 200,
    NOVELLOG_DIFF_MAX_LINES = 2000
};

/* コールバックは成功時に 0、処理を中断する場合に非 0 を返します。 */
typedef int (*novellog_log_report)(
    const char *oid, int64_t timestamp, const char *author,
    const char *summary, size_t summary_len, void *payload);

typedef int (*novellog_diff_file_report)(
    const char *path, const char *kind, int is_binary, void *payload);

typedef int (*novellog_diff_line_report)(
    char origin, int old_lineno, int new_lineno,
    const char *content, size_t content_len, void *payload);

int novellog_git_log(
    const char *path, size_t limit, novellog_log_report report, void *payload);

/* 各ファイルの通知後に、そのファイルの行を通知します。 */
int novellog_git_diff(
    const char *path, const char *commit_oid,
    novellog_diff_file_report report_file, novellog_diff_line_report report_line,
    void *payload, int *truncated);

#endif
