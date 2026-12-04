#ifndef NOVELLOG_GIT_HISTORY_H
#define NOVELLOG_GIT_HISTORY_H

#include <git2.h>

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

#endif
