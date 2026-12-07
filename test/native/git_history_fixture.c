#include "git_history.h"
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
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

static void print_hex(const char *bytes, size_t length)
{
    for (size_t i = 0; i < length; ++i) {
        printf("%02x", (unsigned int)(unsigned char)bytes[i]);
    }
    putchar('\n');
}

static int print_log_entry(const char *oid, int64_t timestamp, const char *author,
                           const char *summary, size_t summary_len, void *payload)
{
    (void)payload;
    printf("%s\n%" PRId64 "\n", oid, timestamp);
    print_hex(author, strlen(author));
    print_hex(summary, summary_len);
    return 0;
}

static int print_diff_file(const char *path, const char *kind, int is_binary, void *payload)
{
    (void)payload;
    printf("F %s %d ", kind, is_binary);
    print_hex(path, strlen(path));
    return 0;
}

static int print_diff_line(char origin, int old_lineno, int new_lineno,
                           const char *content, size_t content_len, void *payload)
{
    (void)payload;
    printf("L %c %d %d ", origin == ' ' ? '=' : origin, old_lineno, new_lineno);
    print_hex(content, content_len);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 3 && strcmp(argv[1], "review") == 0)
        return novellog_git_review(argv[2], print_review, NULL);
    if (argc == 6 && strcmp(argv[1], "commit") == 0)
        return novellog_git_commit(argv[2], argv[3], argv[4], argv[5],
            "Fixture", "fixture@localhost", "改稿を記録");
    if ((argc == 3 || argc == 4) && strcmp(argv[1], "log") == 0) {
        size_t limit = argc == 4 ? strtoul(argv[3], NULL, 10) : 0;
        return novellog_git_log(argv[2], limit, print_log_entry, NULL);
    }
    if ((argc == 3 || argc == 4) && strcmp(argv[1], "diff") == 0) {
        int truncated;
        int result = novellog_git_diff(argv[2], argc == 4 ? argv[3] : NULL,
            print_diff_file, print_diff_line, NULL, &truncated);
        if (result == NOVELLOG_HISTORY_OK) {
            printf("T %d\n", truncated);
        }
        return result;
    }
    return 100;
}
