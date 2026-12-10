#include "git_sync.h"
#include "git_runtime.h"
#include "git_transport.h"

#include <git2.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    int rejected;
    int result;
} novellog_push_status;

static int has_directory_suffix(const char *actual, const char *base, const char *suffix)
{
    if (actual == NULL || base == NULL || suffix == NULL) {
        return 0;
    }
    size_t length = strlen(base);
    for (size_t i = 0; i < length; ++i) {
        char a = actual[i];
        char b = base[i];
        if (a == '\0') {
            return 0;
        }
        if (a != b && !((a == '/' || a == '\\') && (b == '/' || b == '\\'))) {
            return 0;
        }
    }
    return strcmp(actual + length, suffix) == 0;
}

static int open_verified_repo(git_repository **out, const char *path)
{
    if (path == NULL || path[0] == '\0') {
        return -1;
    }
    if (git_repository_open_ext(out, path, GIT_REPOSITORY_OPEN_NO_SEARCH, NULL) < 0) {
        return -1;
    }
    size_t path_len = strlen(path);
    int trailing_separator = path_len > 0 &&
        (path[path_len - 1] == '/' || path[path_len - 1] == '\\');
    if (!has_directory_suffix(git_repository_workdir(*out), path,
            trailing_separator ? "" : "/") ||
        !has_directory_suffix(git_repository_path(*out), path,
            trailing_separator ? ".git/" : "/.git/")) {
        git_repository_free(*out);
        *out = NULL;
        return -1;
    }
    return 0;
}

static int is_valid_branch_shorthand(const char *branch)
{
    if (branch == NULL || branch[0] == '\0' || strncmp(branch, "refs/", 5) == 0) {
        return 0;
    }
    char full_ref[512];
    int written = snprintf(full_ref, sizeof(full_ref), "refs/heads/%s", branch);
    if (written <= 0 || (size_t)written >= sizeof(full_ref)) {
        return 0;
    }
    int valid = 0;
    if (git_reference_name_is_valid(&valid, full_ref) < 0 || !valid) {
        return 0;
    }
    return 1;
}

static int is_owner_char(char c)
{
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
        (c >= '0' && c <= '9') || c == '-';
}

static int is_repo_char(char c)
{
    return is_owner_char(c) || c == '.' || c == '_';
}

static int is_allowed_remote_url(const char *url, int allow_file_url)
{
    if (url == NULL || url[0] == '\0') {
        return 0;
    }
    if (allow_file_url && strncmp(url, "file://", 7) == 0) {
        return url[7] != '\0';
    }

    const char *prefix = "https://github.com/";
    size_t prefix_len = strlen(prefix);
    if (strncmp(url, prefix, prefix_len) != 0) {
        return 0;
    }

    const char *owner = url + prefix_len;
    const char *slash = strchr(owner, '/');
    if (slash == NULL || slash == owner) {
        return 0;
    }
    for (const char *p = owner; p < slash; ++p) {
        if (!is_owner_char(*p)) {
            return 0;
        }
    }

    const char *repo = slash + 1;
    size_t repo_len = strlen(repo);
    if (repo_len <= 4 || strcmp(repo + repo_len - 4, ".git") != 0) {
        return 0;
    }
    size_t name_len = repo_len - 4;
    if ((name_len == 1 && repo[0] == '.') ||
        (name_len == 2 && repo[0] == '.' && repo[1] == '.')) {
        return 0;
    }
    for (size_t i = 0; i < name_len; ++i) {
        if (!is_repo_char(repo[i])) {
            return 0;
        }
    }
    return 1;
}

static int map_network_error(int rc)
{
    const git_error *err = git_error_last();
    if (rc == GIT_ENONFASTFORWARD) {
        return NOVELLOG_SYNC_NON_FAST_FORWARD;
    }
    if (rc == GIT_ECERTIFICATE) {
        return NOVELLOG_SYNC_CERTIFICATE_FAILED;
    }
    if (rc == GIT_EAUTH) {
        if (err != NULL && err->message != NULL &&
            (strstr(err->message, "403") != NULL ||
             strstr(err->message, "permission") != NULL ||
             strstr(err->message, "Permission") != NULL)) {
            return NOVELLOG_SYNC_PERMISSION_DENIED;
        }
        return NOVELLOG_SYNC_AUTH_FAILED;
    }
    if (err != NULL) {
        if (err->klass == GIT_ERROR_SSL) {
            return NOVELLOG_SYNC_CERTIFICATE_FAILED;
        }
        if (rc == GIT_EEOF || err->klass == GIT_ERROR_NET || err->klass == GIT_ERROR_OS) {
            return NOVELLOG_SYNC_OFFLINE;
        }
        if (err->klass == GIT_ERROR_HTTP && err->message != NULL) {
            if (strstr(err->message, "403") != NULL) {
                return NOVELLOG_SYNC_PERMISSION_DENIED;
            }
            if (strstr(err->message, "401") != NULL) {
                return NOVELLOG_SYNC_AUTH_FAILED;
            }
        }
    }
    if (rc == GIT_EEOF) {
        return NOVELLOG_SYNC_OFFLINE;
    }
    return NOVELLOG_SYNC_FAILED;
}

static int is_novellog_temp_path(const char *path)
{
    for (const char *segment = path; segment != NULL && *segment != '\0';) {
        size_t length = strcspn(segment, "/");
        if ((length >= 15 && strncmp(segment, ".novellog-save-", 15) == 0) ||
            (length >= 17 && strncmp(segment, ".novellog-import-", 17) == 0)) {
            return 1;
        }
        segment += length;
        if (*segment == '/') {
            ++segment;
        }
    }
    return 0;
}

static int is_dirty_diff_delta(const git_diff_delta *delta)
{
    if (delta == NULL) {
        return 0;
    }
    const char *old_path = delta->old_file.path;
    const char *new_path = delta->new_file.path;
    if (old_path != NULL && is_novellog_temp_path(old_path)) {
        return 0;
    }
    if (new_path != NULL && is_novellog_temp_path(new_path)) {
        return 0;
    }
    return 1;
}

static int on_push_update_reference(
    const char *refname, const char *status, void *payload)
{
    (void)refname;
    novellog_github_credentials *credentials = payload;
    novellog_push_status *state = credentials != NULL ? credentials->context : NULL;
    if (state != NULL && status != NULL) {
        state->rejected = 1;
        if (strstr(status, "non-fast-forward") != NULL ||
            strstr(status, "fetch first") != NULL ||
            strstr(status, "cannot lock ref") != NULL) {
            state->result = NOVELLOG_SYNC_NON_FAST_FORWARD;
        } else if (strstr(status, "permission") != NULL ||
            strstr(status, "Permission") != NULL ||
            strstr(status, "denied") != NULL ||
            strstr(status, "protected") != NULL ||
            strstr(status, "403") != NULL) {
            state->result = NOVELLOG_SYNC_PERMISSION_DENIED;
        } else {
            state->result = NOVELLOG_SYNC_FAILED;
        }
    }
    return 0;
}

int novellog_sync_fetch(
    const char *path, const char *branch, const char *token,
    const char *certificates, int allow_file_url,
    novellog_fetch_report report, void *payload)
{
    if (token == NULL || token[0] == '\0' || report == NULL || novellog_git_init() < 0) {
        return NOVELLOG_SYNC_FAILED;
    }

    int result = NOVELLOG_SYNC_FAILED;
    git_repository *repo = NULL;
    git_reference *head_ref = NULL;
    git_reference *remote_ref = NULL;
    git_remote *remote = NULL;

    if (!is_valid_branch_shorthand(branch) || open_verified_repo(&repo, path) < 0) {
        goto done;
    }
    if (git_repository_state(repo) != GIT_REPOSITORY_STATE_NONE ||
        git_repository_head(&head_ref, repo) < 0 ||
        !git_reference_is_branch(head_ref) ||
        strcmp(git_reference_shorthand(head_ref), branch) != 0) {
        result = NOVELLOG_SYNC_BLOCKED;
        goto done;
    }
    if (git_remote_lookup(&remote, repo, "origin") < 0) {
        goto done;
    }

    const char *url = git_remote_url(remote);
    const char *push_url = git_remote_pushurl(remote);
    if (!is_allowed_remote_url(url, allow_file_url) ||
        (push_url != NULL && strcmp(push_url, url) != 0)) {
        goto done;
    }
    if (strncmp(url, "https://", 8) == 0 &&
        (certificates == NULL || certificates[0] == '\0')) {
        result = NOVELLOG_SYNC_CERTIFICATE_FAILED;
        goto done;
    }
    if (novellog_transport_configure(certificates) < 0) {
        result = NOVELLOG_SYNC_CERTIFICATE_FAILED;
        goto done;
    }

    char refspec[600];
    char remote_ref_name[512];
    int n1 = snprintf(refspec, sizeof(refspec),
        "+refs/heads/%s:refs/remotes/origin/%s", branch, branch);
    int n2 = snprintf(remote_ref_name, sizeof(remote_ref_name),
        "refs/remotes/origin/%s", branch);
    if (n1 <= 0 || (size_t)n1 >= sizeof(refspec) ||
        n2 <= 0 || (size_t)n2 >= sizeof(remote_ref_name)) {
        goto done;
    }

    char *refspec_items[] = {refspec};
    git_strarray refspecs = {refspec_items, 1};
    novellog_github_credentials credentials = {url, token, 0, NULL};
    git_fetch_options fetch_opts = GIT_FETCH_OPTIONS_INIT;
    novellog_transport_init_fetch_options(&fetch_opts, &credentials);

    int fetch_rc = git_remote_fetch(remote, &refspecs, &fetch_opts, NULL);
    if (fetch_rc < 0) {
        novellog_git_record_last_error(fetch_rc);
        result = map_network_error(fetch_rc);
        goto done;
    }

    const git_oid *head_oid = git_reference_target(head_ref);
    if (head_oid == NULL) {
        goto done;
    }
    char head_hex[GIT_OID_MAX_HEXSIZE + 1];
    git_oid_tostr(head_hex, sizeof(head_hex), head_oid);

    char remote_hex[GIT_OID_MAX_HEXSIZE + 1];
    const char *remote_hex_ptr = NULL;
    size_t ahead = 0;
    size_t behind = 0;

    int lookup_rc = git_reference_lookup(&remote_ref, repo, remote_ref_name);
    if (lookup_rc == 0) {
        const git_oid *remote_oid = git_reference_target(remote_ref);
        if (remote_oid == NULL) {
            goto done;
        }
        git_oid_tostr(remote_hex, sizeof(remote_hex), remote_oid);
        remote_hex_ptr = remote_hex;
        if (git_graph_ahead_behind(&ahead, &behind, repo, head_oid, remote_oid) < 0) {
            goto done;
        }
    } else if (lookup_rc != GIT_ENOTFOUND) {
        goto done;
    }

    report(branch, head_hex, remote_hex_ptr, ahead, behind, payload);
    result = NOVELLOG_SYNC_OK;

done:
    if (result != NOVELLOG_SYNC_OK) {
        novellog_git_record_last_error_if_unset();
    }
    git_remote_free(remote);
    git_reference_free(remote_ref);
    git_reference_free(head_ref);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}

int novellog_sync_push(
    const char *path, const char *branch, const char *head,
    const char *token, const char *certificates, int allow_file_url)
{
    if (head == NULL || head[0] == '\0' || token == NULL || token[0] == '\0' ||
        novellog_git_init() < 0) {
        return NOVELLOG_SYNC_FAILED;
    }

    int result = NOVELLOG_SYNC_FAILED;
    git_repository *repo = NULL;
    git_reference *head_ref = NULL;
    git_remote *remote = NULL;

    if (!is_valid_branch_shorthand(branch) || open_verified_repo(&repo, path) < 0) {
        goto done;
    }
    if (git_repository_state(repo) != GIT_REPOSITORY_STATE_NONE ||
        git_repository_head(&head_ref, repo) < 0 ||
        !git_reference_is_branch(head_ref) ||
        strcmp(git_reference_shorthand(head_ref), branch) != 0) {
        result = NOVELLOG_SYNC_BLOCKED;
        goto done;
    }

    const git_oid *head_oid = git_reference_target(head_ref);
    if (head_oid == NULL) {
        goto done;
    }
    char current_head[GIT_OID_MAX_HEXSIZE + 1];
    git_oid_tostr(current_head, sizeof(current_head), head_oid);
    if (strcmp(current_head, head) != 0) {
        result = NOVELLOG_SYNC_STALE;
        goto done;
    }

    if (git_remote_lookup(&remote, repo, "origin") < 0) {
        goto done;
    }

    const char *url = git_remote_url(remote);
    const char *push_url = git_remote_pushurl(remote);
    if (!is_allowed_remote_url(url, allow_file_url) ||
        (push_url != NULL && strcmp(push_url, url) != 0)) {
        goto done;
    }
    if (strncmp(url, "https://", 8) == 0 &&
        (certificates == NULL || certificates[0] == '\0')) {
        result = NOVELLOG_SYNC_CERTIFICATE_FAILED;
        goto done;
    }
    if (novellog_transport_configure(certificates) < 0) {
        result = NOVELLOG_SYNC_CERTIFICATE_FAILED;
        goto done;
    }

    char refspec[600];
    int n = snprintf(refspec, sizeof(refspec),
        "refs/heads/%s:refs/heads/%s", branch, branch);
    if (n <= 0 || (size_t)n >= sizeof(refspec)) {
        goto done;
    }

    char *refspec_items[] = {refspec};
    git_strarray refspecs = {refspec_items, 1};
    novellog_push_status push_state = {0, NOVELLOG_SYNC_FAILED};
    novellog_github_credentials credentials = {url, token, 0, &push_state};
    git_push_options push_opts = GIT_PUSH_OPTIONS_INIT;
    novellog_transport_init_push_options(&push_opts, &credentials);
    push_opts.callbacks.push_update_reference = on_push_update_reference;

    int push_rc = git_remote_push(remote, &refspecs, &push_opts);
    if (push_rc < 0) {
        novellog_git_record_last_error(push_rc);
    }
    if (push_state.rejected) {
        result = push_state.result;
        goto done;
    }
    if (push_rc < 0) {
        result = map_network_error(push_rc);
        goto done;
    }

    result = NOVELLOG_SYNC_OK;

done:
    if (result != NOVELLOG_SYNC_OK) {
        novellog_git_record_last_error_if_unset();
    }
    git_remote_free(remote);
    git_reference_free(head_ref);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}

int novellog_sync_fast_forward(
    const char *path, const char *branch, const char *head,
    const char *target)
{
    if (head == NULL || head[0] == '\0' || target == NULL || target[0] == '\0' ||
        novellog_git_init() < 0) {
        return NOVELLOG_SYNC_FAILED;
    }

    int result = NOVELLOG_SYNC_FAILED;
    git_repository *repo = NULL;
    git_reference *head_ref = NULL;
    git_reference *locked_head = NULL;
    git_index *index = NULL;
    git_status_list *status_list = NULL;
    git_commit *target_commit = NULL;
    git_tree *target_tree = NULL;
    git_transaction *transaction = NULL;
    git_signature *signature = NULL;

    if (!is_valid_branch_shorthand(branch) || open_verified_repo(&repo, path) < 0) {
        goto done;
    }
    if (git_repository_state(repo) != GIT_REPOSITORY_STATE_NONE ||
        git_repository_head(&head_ref, repo) < 0 ||
        !git_reference_is_branch(head_ref) ||
        strcmp(git_reference_shorthand(head_ref), branch) != 0) {
        result = NOVELLOG_SYNC_BLOCKED;
        goto done;
    }
    if (git_repository_index(&index, repo) < 0) {
        goto done;
    }
    if (git_index_has_conflicts(index)) {
        result = NOVELLOG_SYNC_BLOCKED;
        goto done;
    }

    const git_oid *head_oid = git_reference_target(head_ref);
    if (head_oid == NULL) {
        goto done;
    }
    char current_head[GIT_OID_MAX_HEXSIZE + 1];
    git_oid_tostr(current_head, sizeof(current_head), head_oid);
    if (strcmp(current_head, head) != 0) {
        result = NOVELLOG_SYNC_STALE;
        goto done;
    }

    git_oid target_oid;
#ifdef GIT_EXPERIMENTAL_SHA256
    git_oid_t oid_type = git_repository_oid_type(repo);
    size_t hex_size = oid_type == GIT_OID_SHA256
        ? GIT_OID_SHA256_HEXSIZE
        : GIT_OID_SHA1_HEXSIZE;
    if (strlen(target) != hex_size ||
        git_oid_fromstr(&target_oid, target, oid_type) < 0 ||
#else
    if (strlen(target) != GIT_OID_SHA1_HEXSIZE ||
        git_oid_fromstr(&target_oid, target) < 0 ||
#endif
        git_commit_lookup(&target_commit, repo, &target_oid) < 0) {
        goto done;
    }

    if (!git_oid_equal(&target_oid, head_oid)) {
        int descendant = git_graph_descendant_of(repo, &target_oid, head_oid);
        if (descendant == 0) {
            result = NOVELLOG_SYNC_NOT_FAST_FORWARD;
            goto done;
        }
        if (descendant < 0) {
            goto done;
        }
    }

    git_status_options status_opts = GIT_STATUS_OPTIONS_INIT;
    status_opts.show = GIT_STATUS_SHOW_INDEX_AND_WORKDIR;
    status_opts.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED |
        GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
    if (git_status_list_new(&status_list, repo, &status_opts) < 0) {
        goto done;
    }
    size_t count = git_status_list_entrycount(status_list);
    for (size_t i = 0; i < count; ++i) {
        const git_status_entry *entry = git_status_byindex(status_list, i);
        if (entry == NULL || entry->status == GIT_STATUS_CURRENT ||
            (entry->status & GIT_STATUS_IGNORED)) {
            continue;
        }
        if (is_dirty_diff_delta(entry->head_to_index) ||
            is_dirty_diff_delta(entry->index_to_workdir)) {
            result = NOVELLOG_SYNC_DIRTY;
            goto done;
        }
    }

    if (git_oid_equal(&target_oid, head_oid)) {
        result = NOVELLOG_SYNC_OK;
        goto done;
    }

    char local_ref[512];
    int n = snprintf(local_ref, sizeof(local_ref), "refs/heads/%s", branch);
    if (n <= 0 || (size_t)n >= sizeof(local_ref)) {
        goto done;
    }

    if (git_commit_tree(&target_tree, target_commit) < 0 ||
        git_transaction_new(&transaction, repo) < 0 ||
        git_transaction_lock_ref(transaction, local_ref) < 0 ||
        git_repository_head(&locked_head, repo) < 0) {
        goto done;
    }
    if (strcmp(git_reference_name(locked_head), local_ref) != 0 ||
        !git_oid_equal(git_reference_target(locked_head), head_oid)) {
        result = NOVELLOG_SYNC_STALE;
        goto done;
    }

    git_checkout_options checkout_opts = GIT_CHECKOUT_OPTIONS_INIT;
    checkout_opts.checkout_strategy = GIT_CHECKOUT_SAFE;
    int checkout_rc = git_checkout_tree(repo, (const git_object *)target_tree, &checkout_opts);
    if (checkout_rc < 0) {
        novellog_git_record_last_error(checkout_rc);
    }
    if (checkout_rc == GIT_ECONFLICT) {
        result = NOVELLOG_SYNC_DIRTY;
        goto done;
    }
    if (checkout_rc < 0) {
        goto done;
    }

    if (git_index_read_tree(index, target_tree) < 0 ||
        git_index_write(index) < 0 ||
        git_signature_now(&signature, "Novellog", "novellog@localhost") < 0 ||
        git_transaction_set_target(transaction, local_ref, &target_oid, signature,
            "fast-forward: Novellog") < 0 ||
        git_transaction_commit(transaction) < 0) {
        goto done;
    }

    result = NOVELLOG_SYNC_OK;

done:
    if (result != NOVELLOG_SYNC_OK) {
        novellog_git_record_last_error_if_unset();
    }
    git_signature_free(signature);
    git_transaction_free(transaction);
    git_tree_free(target_tree);
    git_commit_free(target_commit);
    git_status_list_free(status_list);
    git_index_free(index);
    git_reference_free(locked_head);
    git_reference_free(head_ref);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}
