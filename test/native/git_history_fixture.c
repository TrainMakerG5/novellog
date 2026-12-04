#include "git_history.h"
#include <stdio.h>
#include <string.h>

static void print_review(const char *branch, const char *head, const char *tree,
                         git_diff *diff, void *payload)
{
    (void)payload;
    printf("%s\n%s\n%s\n", branch, head, tree);
    for (size_t i = 0; i < git_diff_num_deltas(diff); ++i) {
        const git_diff_delta *delta = git_diff_get_delta(diff, i);
        printf("%d:%s\n", delta->status, delta->new_file.path);
    }
}
int main(int argc, char **argv) {
    if (argc == 3 && strcmp(argv[1], "review") == 0)
        return novellog_git_review(argv[2], print_review, NULL);
    if (argc == 6 && strcmp(argv[1], "commit") == 0)
        return novellog_git_commit(argv[2], argv[3], argv[4], argv[5],
            "Fixture", "fixture@localhost", "改稿を記録");
    return 100;
}
