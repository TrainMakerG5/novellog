#include "git_history.h"
#include "git_runtime.h"

#include <string.h>
#include <strings.h>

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

static int has_directory_suffix(const char *actual, const char *base, const char *suffix)
{
    size_t length = strlen(base);
    return actual && strncmp(actual, base, length) == 0 &&
        strcmp(actual + length, suffix) == 0;
}

static int skip_path(const char *path)
{
    for (const char *segment = path; segment && *segment;) {
        size_t length = strcspn(segment, "/");
        if ((length == 4 && strncasecmp(segment, ".git", length) == 0) ||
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

static int stage_changes(git_index *index, git_diff *diff)
{
    for (size_t i = 0; i < git_diff_num_deltas(diff); ++i) {
        const git_diff_delta *delta = git_diff_get_delta(diff, i);
        const char *path = delta->status == GIT_DELTA_DELETED
            ? delta->old_file.path : delta->new_file.path;
        if (skip_path(path) ||
            delta->old_file.mode == GIT_FILEMODE_COMMIT ||
            delta->new_file.mode == GIT_FILEMODE_COMMIT ||
            delta->old_file.mode == GIT_FILEMODE_LINK ||
            delta->new_file.mode == GIT_FILEMODE_LINK) {
            continue;
        }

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
    if (git_repository_open_ext(&s->repo, path, GIT_REPOSITORY_OPEN_NO_SEARCH, NULL) < 0 ||
        !has_directory_suffix(git_repository_workdir(s->repo), path, "/") ||
        !has_directory_suffix(git_repository_path(s->repo), path, "/.git/")) {
        return NOVELLOG_HISTORY_FAILED;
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
        git_index_write(snapshot.index) < 0 ||
        git_transaction_commit(transaction) < 0) {
        goto done;
    }
    result = NOVELLOG_HISTORY_OK;

done:
    git_transaction_free(transaction);
    git_reference_free(locked_head);
    git_signature_free(signature);
    free_snapshot(&snapshot);
    git_libgit2_shutdown();
    return result;
}
