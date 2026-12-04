#ifndef NOVELLOG_GIT_CLONE_H
#define NOVELLOG_GIT_CLONE_H

enum novellog_clone_result {
    NOVELLOG_CLONED,
    NOVELLOG_CLONE_FAILED,
    NOVELLOG_AUTH_FAILED,
    NOVELLOG_CERTIFICATE_FAILED,
    NOVELLOG_BRANCH_MISSING
};

enum novellog_clone_result novellog_clone(
    const char *url, const char *branch, const char *path,
    const char *token, const char *certificates);

#endif
