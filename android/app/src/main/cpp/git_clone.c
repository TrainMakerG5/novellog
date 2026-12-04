#include "git_clone.h"

#include <git2.h>
#include <string.h>

typedef struct {
    const char *url;
    const char *token;
    int sent;
} github_credentials;

static int supply_credentials(
    git_credential **out, const char *url, const char *username,
    unsigned int allowed_types, void *payload)
{
    (void)username;
    github_credentials *credentials = payload;
    if (credentials->sent || strcmp(url, credentials->url) != 0 ||
        !(allowed_types & GIT_CREDENTIAL_USERPASS_PLAINTEXT)) {
        return GIT_EAUTH;
    }

    credentials->sent = 1;
    return git_credential_userpass_plaintext_new(out, "x-access-token", credentials->token);
}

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
    if (git_libgit2_init() < 0) {
        return NOVELLOG_CLONE_FAILED;
    }

    enum novellog_clone_result result = NOVELLOG_CLONE_FAILED;
    git_repository *repository = NULL;
    git_reference *head = NULL;
    github_credentials credentials = {url, token, 0};
    git_clone_options options = GIT_CLONE_OPTIONS_INIT;
    options.checkout_branch = branch;
    options.local = GIT_CLONE_NO_LOCAL;
    options.repository_cb = init_without_templates;
    options.fetch_opts.follow_redirects = GIT_REMOTE_REDIRECT_NONE;
    options.fetch_opts.callbacks.credentials = supply_credentials;
    options.fetch_opts.callbacks.payload = &credentials;

    git_libgit2_opts(GIT_OPT_SET_SERVER_CONNECT_TIMEOUT, 15000);
    git_libgit2_opts(GIT_OPT_SET_SERVER_TIMEOUT, 30000);
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_SYSTEM, "");
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_GLOBAL, "");
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_XDG, "");
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_PROGRAMDATA, "");

    if (git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, certificates, NULL) < 0) {
        result = NOVELLOG_CERTIFICATE_FAILED;
        goto done;
    }

    switch (git_clone(&repository, url, path, &options)) {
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
    git_reference_free(head);
    git_repository_free(repository);
    git_libgit2_shutdown();
    return result;
}
