#ifndef NOVELLOG_GIT_TRANSPORT_H
#define NOVELLOG_GIT_TRANSPORT_H

#include <git2.h>

/* GitHub HTTPS 通信で認証情報を 1 回だけ供給するためのペイロードです。 */
typedef struct {
    const char *url;
    const char *token;
    int sent;
    void *context;
} novellog_github_credentials;

/* タイムアウトとルート証明書を設定します。証明書設定に失敗した場合は負の値を返します。 */
int novellog_transport_configure(const char *certificates);

/* fetch オプションへリダイレクト禁止と認証コールバックを設定します。 */
void novellog_transport_init_fetch_options(
    git_fetch_options *options, novellog_github_credentials *credentials);

/* push オプションへリダイレクト禁止と認証コールバックを設定します。 */
void novellog_transport_init_push_options(
    git_push_options *options, novellog_github_credentials *credentials);

#endif
