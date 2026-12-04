#include "git_transport.h"

#include <string.h>

static int supply_credentials(
    git_credential **out, const char *url, const char *username,
    unsigned int allowed_types, void *payload)
{
    (void)username;
    novellog_github_credentials *credentials = payload;
    if (credentials == NULL || credentials->url == NULL || credentials->token == NULL ||
        credentials->sent || strcmp(url, credentials->url) != 0 ||
        !(allowed_types & GIT_CREDENTIAL_USERPASS_PLAINTEXT)) {
        return GIT_EAUTH;
    }

    credentials->sent = 1;
    return git_credential_userpass_plaintext_new(out, "x-access-token", credentials->token);
}

int novellog_transport_configure(const char *certificates)
{
    git_libgit2_opts(GIT_OPT_SET_SERVER_CONNECT_TIMEOUT, 15000);
    git_libgit2_opts(GIT_OPT_SET_SERVER_TIMEOUT, 30000);

    if (certificates != NULL && certificates[0] != '\0') {
        if (git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, certificates, NULL) < 0) {
            return -1;
        }
    }
    return 0;
}

void novellog_transport_init_fetch_options(
    git_fetch_options *options, novellog_github_credentials *credentials)
{
    options->follow_redirects = GIT_REMOTE_REDIRECT_NONE;
    options->callbacks.credentials = supply_credentials;
    options->callbacks.payload = credentials;
}

void novellog_transport_init_push_options(
    git_push_options *options, novellog_github_credentials *credentials)
{
    options->follow_redirects = GIT_REMOTE_REDIRECT_NONE;
    options->callbacks.credentials = supply_credentials;
    options->callbacks.payload = credentials;
}
