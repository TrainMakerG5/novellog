#include "git_clone.h"
#include "git_runtime.h"
#include "git_transport.h"

#include <git2.h>
#include <string.h>

static int init_without_templates(
    git_repository **out, const char *path, int bare, void *payload)
{
    (void)payload;
    git_repository_init_options options = GIT_REPOSITORY_INIT_OPTIONS_INIT;
    options.flags = GIT_REPOSITORY_INIT_MKPATH;
    if (bare) {
        options.flags |= GIT_REPOSITORY_INIT_BARE;
    }
    return git_repository_init_ext(out, path, &options);
}

enum novellog_clone_result novellog_clone(
    const char *url, const char *branch, const char *path,
    const char *token, const char *certificates)
{
    if (novellog_git_init() < 0) {
        return NOVELLOG_CLONE_FAILED;
    }

    enum novellog_clone_result result = NOVELLOG_CLONE_FAILED;
    git_repository *repository = NULL;
    git_reference *head = NULL;
    novellog_github_credentials credentials = {url, token, 0, NULL};
    git_clone_options options = GIT_CLONE_OPTIONS_INIT;
    options.checkout_branch = branch;
    options.local = GIT_CLONE_NO_LOCAL;
    options.repository_cb = init_without_templates;
    novellog_transport_init_fetch_options(&options.fetch_opts, &credentials);

    if (certificates == NULL || certificates[0] == '\0' ||
        novellog_transport_configure(certificates) < 0) {
        result = NOVELLOG_CERTIFICATE_FAILED;
        goto done;
    }

    int clone_rc = git_clone(&repository, url, path, &options);
    if (clone_rc < 0) {
        novellog_git_record_last_error(clone_rc);
    }
    switch (clone_rc) {
        case 0:
            result = git_repository_head(&head, repository) == 0 &&
                git_reference_is_branch(head) &&
                strcmp(git_reference_shorthand(head), branch) == 0
                    ? NOVELLOG_CLONED : NOVELLOG_BRANCH_MISSING;
            break;
        case GIT_EAUTH:
            result = NOVELLOG_AUTH_FAILED;
            break;
        case GIT_ECERTIFICATE:
            result = NOVELLOG_CERTIFICATE_FAILED;
            break;
        case GIT_ENOTFOUND:
        case GIT_EINVALIDSPEC:
            result = NOVELLOG_BRANCH_MISSING;
            break;
    }

done:
    if (result != NOVELLOG_CLONED) {
        novellog_git_record_last_error_if_unset();
    }
    git_reference_free(head);
    git_repository_free(repository);
    git_libgit2_shutdown();
    return result;
}
