#include "git_sync.h"

#include <stdio.h>
#include <string.h>

/* fetch の結果を標準出力へ 1 行ずつ出力します。 */
static void print_fetch(
    const char *branch, const char *head, const char *remote_head,
    size_t ahead, size_t behind, void *payload)
{
    (void)payload;
    printf("%s\n%s\n%s\n%zu\n%zu\n",
        branch, head, remote_head != NULL ? remote_head : "", ahead, behind);
}

int main(int argc, char **argv)
{
    if (argc == 4 && strcmp(argv[1], "fetch") == 0) {
        return novellog_sync_fetch(
            argv[2], argv[3], "test-token", NULL, 1, print_fetch, NULL);
    }
    if (argc == 4 && strcmp(argv[1], "fetch-strict") == 0) {
        return novellog_sync_fetch(
            argv[2], argv[3], "test-token", NULL, 0, print_fetch, NULL);
    }
    if (argc == 5 && strcmp(argv[1], "push") == 0) {
        return novellog_sync_push(
            argv[2], argv[3], argv[4], "test-token", NULL, 1);
    }
    if (argc == 6 && strcmp(argv[1], "fast-forward") == 0) {
        return novellog_sync_fast_forward(
            argv[2], argv[3], argv[4], argv[5]);
    }
    return 100;
}
