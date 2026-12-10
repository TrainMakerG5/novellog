#include "git_history.h"
#include "git_runtime.h"

#include <ctype.h>
#include <string.h>

enum { DIFF_MAX_BYTES = 512 * 1024 };

typedef struct {
    git_repository *repo;
    git_reference *head;
    git_commit *parent;
    git_index *index;
    git_tree *candidate;
    git_diff *changes;
    char head_id[GIT_OID_MAX_HEXSIZE + 1];
    char tree_id[GIT_OID_MAX_HEXSIZE + 1];
} novellog_snapshot;

static void free_snapshot(novellog_snapshot *snapshot)
{
    git_diff_free(snapshot->changes);
    git_tree_free(snapshot->candidate);
    git_index_free(snapshot->index);
    git_commit_free(snapshot->parent);
    git_reference_free(snapshot->head);
    git_repository_free(snapshot->repo);
}

static int is_separator(char c)
{
    return c == '/' || c == '\\';
}

static int has_directory_suffix(const char *actual, const char *base, const char *suffix)
{
    if (!actual) {
        return 0;
    }
    while (*base && (*actual == *base || (is_separator(*actual) && is_separator(*base)))) {
        ++actual;
        ++base;
    }
    return *base == '\0' && strcmp(actual, suffix) == 0;
}

static int open_verified_repo(git_repository **out, const char *path)
{
    if (!path || !*path ||
        git_repository_open_ext(out, path, GIT_REPOSITORY_OPEN_NO_SEARCH, NULL) < 0) {
        return NOVELLOG_HISTORY_FAILED;
    }
    int trailing_separator = is_separator(path[strlen(path) - 1]);
    if (!has_directory_suffix(git_repository_workdir(*out), path,
            trailing_separator ? "" : "/") ||
        !has_directory_suffix(git_repository_path(*out), path,
            trailing_separator ? ".git/" : "/.git/")) {
        git_repository_free(*out);
        *out = NULL;
        return NOVELLOG_HISTORY_FAILED;
    }
    return NOVELLOG_HISTORY_OK;
}

static int skip_path(const char *path)
{
    for (const char *segment = path; segment && *segment;) {
        size_t length = strcspn(segment, "/");
        if ((length == 4 && segment[0] == '.' &&
                tolower((unsigned char)segment[1]) == 'g' &&
                tolower((unsigned char)segment[2]) == 'i' &&
                tolower((unsigned char)segment[3]) == 't') ||
            (length >= 15 && strncmp(segment, ".novellog-save-", 15) == 0) ||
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

static int skip_delta(const git_diff_delta *delta)
{
    return skip_path(delta->old_file.path) || skip_path(delta->new_file.path) ||
        delta->old_file.mode == GIT_FILEMODE_COMMIT ||
        delta->new_file.mode == GIT_FILEMODE_COMMIT ||
        delta->old_file.mode == GIT_FILEMODE_LINK ||
        delta->new_file.mode == GIT_FILEMODE_LINK;
}

static int stage_changes(git_index *index, git_diff *diff)
{
    for (size_t i = 0; i < git_diff_num_deltas(diff); ++i) {
        const git_diff_delta *delta = git_diff_get_delta(diff, i);
        if (skip_delta(delta)) {
            continue;
        }
        const char *path = delta->status == GIT_DELTA_DELETED
            ? delta->old_file.path : delta->new_file.path;

        int result = delta->status == GIT_DELTA_DELETED
            ? git_index_remove_bypath(index, path)
            : git_index_add_bypath(index, path);
        if (result < 0) {
            return result;
        }
    }
    return 0;
}

static int read_snapshot(novellog_snapshot *s, const char *path)
{
    int open_result = open_verified_repo(&s->repo, path);
    if (open_result != NOVELLOG_HISTORY_OK) {
        return open_result;
    }
    if (git_repository_state(s->repo) != GIT_REPOSITORY_STATE_NONE ||
        git_repository_head(&s->head, s->repo) < 0 ||
        !git_reference_is_branch(s->head)) {
        return NOVELLOG_HISTORY_BLOCKED;
    }
    if (git_repository_index(&s->index, s->repo) < 0) {
        return NOVELLOG_HISTORY_FAILED;
    }
    if (git_index_has_conflicts(s->index)) {
        return NOVELLOG_HISTORY_BLOCKED;
    }

    const git_oid *parent = git_reference_target(s->head);
    git_tree *base = NULL;
    git_diff *workdir = NULL;
    git_oid tree_id;
    git_diff_options options = GIT_DIFF_OPTIONS_INIT;
    options.flags = GIT_DIFF_INCLUDE_UNTRACKED | GIT_DIFF_RECURSE_UNTRACKED_DIRS |
        GIT_DIFF_INCLUDE_TYPECHANGE | GIT_DIFF_IGNORE_SUBMODULES;
    int result = NOVELLOG_HISTORY_FAILED;
    if (git_commit_lookup(&s->parent, s->repo, parent) < 0 ||
        git_commit_tree(&base, s->parent) < 0 ||
        git_diff_tree_to_workdir(&workdir, s->repo, base, &options) < 0 ||
        git_index_read_tree(s->index, base) < 0 ||
        stage_changes(s->index, workdir) < 0 ||
        git_index_write_tree(&tree_id, s->index) < 0 ||
        git_tree_lookup(&s->candidate, s->repo, &tree_id) < 0 ||
        git_diff_tree_to_tree(&s->changes, s->repo, base, s->candidate, NULL) < 0) {
        goto done;
    }
    git_oid_tostr(s->head_id, sizeof(s->head_id), parent);
    git_oid_tostr(s->tree_id, sizeof(s->tree_id), &tree_id);
    result = NOVELLOG_HISTORY_OK;

done:
    git_diff_free(workdir);
    git_tree_free(base);
    return result;
}

int novellog_git_review(const char *path, novellog_history_report report, void *payload)
{
    if (novellog_git_init() < 0) {
        return NOVELLOG_HISTORY_FAILED;
    }
    novellog_snapshot snapshot = {0};
    int result = read_snapshot(&snapshot, path);
    if (result == NOVELLOG_HISTORY_OK) {
        report(git_reference_name(snapshot.head), snapshot.head_id, snapshot.tree_id,
            snapshot.changes, payload);
    } else {
        novellog_git_record_last_error_if_unset();
    }
    free_snapshot(&snapshot);
    git_libgit2_shutdown();
    return result;
}

int novellog_git_commit(
    const char *path, const char *branch, const char *head, const char *tree,
    const char *author, const char *email, const char *message)
{
    if (novellog_git_init() < 0) {
        return NOVELLOG_HISTORY_FAILED;
    }
    novellog_snapshot snapshot = {0};
    git_signature *signature = NULL;
    git_transaction *transaction = NULL;
    git_reference *locked_head = NULL;
    git_oid commit;
    int result = read_snapshot(&snapshot, path);
    if (result != NOVELLOG_HISTORY_OK) {
        goto done;
    }
    if (strcmp(branch, git_reference_name(snapshot.head)) != 0 ||
        strcmp(head, snapshot.head_id) != 0 || strcmp(tree, snapshot.tree_id) != 0) {
        result = NOVELLOG_HISTORY_STALE;
        goto done;
    }
    if (git_diff_num_deltas(snapshot.changes) == 0) {
        result = NOVELLOG_HISTORY_UNCHANGED;
        goto done;
    }

    result = NOVELLOG_HISTORY_FAILED;
    if (git_transaction_new(&transaction, snapshot.repo) < 0 ||
        git_transaction_lock_ref(transaction, branch) < 0 ||
        git_repository_head(&locked_head, snapshot.repo) < 0) {
        goto done;
    }
    if (strcmp(git_reference_name(locked_head), branch) != 0 ||
        !git_oid_equal(git_reference_target(locked_head), git_reference_target(snapshot.head))) {
        result = NOVELLOG_HISTORY_STALE;
        goto done;
    }

    const git_commit *parents[] = {snapshot.parent};
    if (git_signature_now(&signature, author, email) < 0 ||
        git_commit_create(&commit, snapshot.repo, NULL, signature, signature,
            NULL, message, snapshot.candidate, 1, parents) < 0 ||
        git_transaction_set_target(transaction, branch, &commit, signature, "commit: Novellog") < 0 ||
        git_index_write(snapshot.index) < 0) {
        goto done;
    }
    if (git_transaction_commit(transaction) < 0) {
        /* トランザクション確定に失敗した場合はインデックスを親ツリーへ戻します。 */
        git_tree *parent_tree = NULL;
        if (git_commit_tree(&parent_tree, snapshot.parent) == 0) {
            if (git_index_read_tree(snapshot.index, parent_tree) == 0) {
                git_index_write(snapshot.index);
            }
            git_tree_free(parent_tree);
        }
        goto done;
    }
    result = NOVELLOG_HISTORY_OK;

done:
    if (result != NOVELLOG_HISTORY_OK) {
        novellog_git_record_last_error_if_unset();
    }
    git_transaction_free(transaction);
    git_reference_free(locked_head);
    git_signature_free(signature);
    free_snapshot(&snapshot);
    git_libgit2_shutdown();
    return result;
}

int novellog_git_log(
    const char *path, size_t limit, novellog_log_report report, void *payload)
{
    if (!report || novellog_git_init() < 0) {
        return NOVELLOG_HISTORY_FAILED;
    }
    if (limit == 0) {
        limit = NOVELLOG_LOG_DEFAULT_LIMIT;
    } else if (limit > NOVELLOG_LOG_MAX_ENTRIES) {
        limit = NOVELLOG_LOG_MAX_ENTRIES;
    }

    git_repository *repo = NULL;
    git_reference *head = NULL;
    git_revwalk *walk = NULL;
    git_commit *commit = NULL;
    int result = NOVELLOG_HISTORY_FAILED;
    if (open_verified_repo(&repo, path) != NOVELLOG_HISTORY_OK) {
        goto done;
    }
    int head_result = git_repository_head(&head, repo);
    if (head_result == GIT_EUNBORNBRANCH) {
        result = NOVELLOG_HISTORY_OK;
        goto done;
    }
    if (head_result < 0 || !git_reference_target(head) ||
        git_revwalk_new(&walk, repo) < 0 ||
        git_revwalk_sorting(walk, GIT_SORT_TOPOLOGICAL | GIT_SORT_TIME) < 0 ||
        git_revwalk_push(walk, git_reference_target(head)) < 0) {
        goto done;
    }

    for (size_t i = 0; i < limit; ++i) {
        git_oid oid;
        int next = git_revwalk_next(&oid, walk);
        if (next == GIT_ITEROVER) {
            break;
        }
        if (next < 0 || git_commit_lookup(&commit, repo, &oid) < 0) {
            goto done;
        }
        char hex[GIT_OID_MAX_HEXSIZE + 1];
        git_oid_tostr(hex, sizeof(hex), &oid);
        const char *message = git_commit_message(commit);
        if (!message) {
            message = "";
        }
        const git_signature *author = git_commit_author(commit);
        const char *author_name = (author && author->name) ? author->name : "";
        if (report(hex, git_commit_time(commit), author_name,
                message, strcspn(message, "\r\n"), payload) != 0) {
            goto done;
        }
        git_commit_free(commit);
        commit = NULL;
    }
    result = NOVELLOG_HISTORY_OK;

done:
    if (result != NOVELLOG_HISTORY_OK) {
        novellog_git_record_last_error_if_unset();
    }
    git_commit_free(commit);
    git_revwalk_free(walk);
    git_reference_free(head);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}

static int filter_diff_delta(
    const git_diff *diff, const git_diff_delta *delta, const char *pathspec, void *payload)
{
    (void)pathspec;
    if (skip_delta(delta)) {
        return 1;
    }
    if (git_diff_num_deltas(diff) >= NOVELLOG_DIFF_MAX_FILES) {
        *(int *)payload = 1;
        return 1;
    }
    return 0;
}

static int lookup_commit(git_commit **out, git_repository *repo, const char *oid_text)
{
    git_oid oid;
#ifdef GIT_EXPERIMENTAL_SHA256
    git_oid_t oid_type = git_repository_oid_type(repo);
    size_t hex_size = oid_type == GIT_OID_SHA256 ? GIT_OID_SHA256_HEXSIZE : GIT_OID_SHA1_HEXSIZE;
    if (strlen(oid_text) != hex_size || git_oid_fromstrp(&oid, oid_text, oid_type) < 0) {
#else
    if (strlen(oid_text) != GIT_OID_SHA1_HEXSIZE || git_oid_fromstrp(&oid, oid_text) < 0) {
#endif
        return -1;
    }
    return git_commit_lookup(out, repo, &oid);
}

static int generate_diff(
    git_diff **out, git_repository *repo, const char *commit_oid, int *truncated)
{
    git_reference *head = NULL;
    git_commit *commit = NULL;
    git_commit *parent = NULL;
    git_tree *old_tree = NULL;
    git_tree *new_tree = NULL;
    git_diff_options options = GIT_DIFF_OPTIONS_INIT;
    options.flags = GIT_DIFF_INCLUDE_TYPECHANGE | GIT_DIFF_IGNORE_SUBMODULES;
    options.max_size = DIFF_MAX_BYTES;
    options.notify_cb = filter_diff_delta;
    options.payload = truncated;
    int result = -1;

    if (commit_oid && *commit_oid) {
        if (lookup_commit(&commit, repo, commit_oid) < 0 || git_commit_tree(&new_tree, commit) < 0) {
            goto done;
        }
        if (git_commit_parentcount(commit) > 0 &&
            (git_commit_parent(&parent, commit, 0) < 0 || git_commit_tree(&old_tree, parent) < 0)) {
            goto done;
        }
        result = git_diff_tree_to_tree(out, repo, old_tree, new_tree, &options);
    } else {
        int head_result = git_repository_head(&head, repo);
        if (head_result != GIT_EUNBORNBRANCH &&
            (head_result < 0 || !git_reference_target(head) ||
             git_commit_lookup(&commit, repo, git_reference_target(head)) < 0 ||
             git_commit_tree(&old_tree, commit) < 0)) {
            goto done;
        }
        options.flags |= GIT_DIFF_INCLUDE_UNTRACKED | GIT_DIFF_RECURSE_UNTRACKED_DIRS |
            GIT_DIFF_SHOW_UNTRACKED_CONTENT;
        result = git_diff_tree_to_workdir(out, repo, old_tree, &options);
    }

done:
    git_tree_free(new_tree);
    git_tree_free(old_tree);
    git_commit_free(parent);
    git_commit_free(commit);
    git_reference_free(head);
    return result;
}

static int exceeds_patch_size(git_odb *odb, const git_diff_file *file)
{
    if (file->flags & GIT_DIFF_FLAG_VALID_SIZE) {
        return file->size > DIFF_MAX_BYTES;
    }
    if (git_oid_is_zero(&file->id)) {
        return 0;
    }

    /* ツリーにサイズがない場合は、パッチを作る前にオブジェクトのヘッダーを確認します。 */
    size_t size;
    git_object_t type;
    if (git_odb_read_header(&size, &type, odb, &file->id) < 0) {
        return -1;
    }
    return size > DIFF_MAX_BYTES;
}

typedef struct {
    size_t lines;
    size_t bytes;
    int truncated;
} diff_line_budget;

static int report_patch_lines(
    git_patch *patch, novellog_diff_line_report report, void *payload, diff_line_budget *budget)
{
    for (size_t h = 0; h < git_patch_num_hunks(patch); ++h) {
        int line_count = git_patch_num_lines_in_hunk(patch, h);
        if (line_count < 0) {
            return -1;
        }
        for (int i = 0; i < line_count; ++i) {
            const git_diff_line *line;
            if (git_patch_get_line_in_hunk(&line, patch, h, (size_t)i) < 0) {
                return -1;
            }
            if (line->origin != '+' && line->origin != '-' && line->origin != ' ') {
                continue;
            }
            size_t len = line->content_len;
            if (len > 0 && line->content[len - 1] == '\n') {
                --len;
                if (len > 0 && line->content[len - 1] == '\r') {
                    --len;
                }
            }
            if (budget->lines == NOVELLOG_DIFF_MAX_LINES || len > DIFF_MAX_BYTES - budget->bytes) {
                budget->truncated = 1;
                return 0;
            }
            if (report(line->origin, line->old_lineno, line->new_lineno, line->content, len, payload) != 0) {
                return -1;
            }
            ++budget->lines;
            budget->bytes += len;
        }
    }
    return 0;
}

int novellog_git_diff(
    const char *path, const char *commit_oid,
    novellog_diff_file_report report_file, novellog_diff_line_report report_line,
    void *payload, int *truncated)
{
    if (!report_file || !report_line || !truncated || novellog_git_init() < 0) {
        return NOVELLOG_HISTORY_FAILED;
    }
    git_repository *repo = NULL;
    git_odb *odb = NULL;
    git_diff *diff = NULL;
    git_patch *patch = NULL;
    diff_line_budget budget = {0};
    int result = NOVELLOG_HISTORY_FAILED;
    *truncated = 0;
    if (open_verified_repo(&repo, path) != NOVELLOG_HISTORY_OK ||
        git_repository_odb(&odb, repo) < 0 || generate_diff(&diff, repo, commit_oid, truncated) < 0) {
        goto done;
    }

    for (size_t i = 0; i < git_diff_num_deltas(diff) && !budget.truncated; ++i) {
        const git_diff_delta *delta = git_diff_get_delta(diff, i);
        int old_large = exceeds_patch_size(odb, &delta->old_file);
        int new_large = exceeds_patch_size(odb, &delta->new_file);
        if (old_large < 0 || new_large < 0) {
            goto done;
        }
        int oversized = old_large || new_large;
        if (oversized) {
            *truncated = 1;
        } else if (git_patch_from_diff(&patch, diff, i) < 0) {
            goto done;
        }

        const char *kind = delta->status == GIT_DELTA_ADDED || delta->status == GIT_DELTA_UNTRACKED
            ? "added" : delta->status == GIT_DELTA_DELETED ? "deleted" : "modified";
        const char *file_path = delta->status == GIT_DELTA_DELETED
            ? delta->old_file.path : delta->new_file.path;
        int is_binary = oversized || (delta->flags & GIT_DIFF_FLAG_BINARY) != 0;
        if (report_file(file_path, kind, is_binary, payload) != 0 ||
            (!is_binary && patch && report_patch_lines(patch, report_line, payload, &budget) < 0)) {
            goto done;
        }
        git_patch_free(patch);
        patch = NULL;
    }
    *truncated |= budget.truncated;
    result = NOVELLOG_HISTORY_OK;

done:
    if (result != NOVELLOG_HISTORY_OK) {
        novellog_git_record_last_error_if_unset();
    }
    git_patch_free(patch);
    git_diff_free(diff);
    git_odb_free(odb);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}
