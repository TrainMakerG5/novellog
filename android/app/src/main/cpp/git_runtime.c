#include "git_runtime.h"

#include <git2.h>

#if defined(__STDC_VERSION__) && __STDC_VERSION__ >= 201112L && !defined(__STDC_NO_THREADS__)
#define NOVELLOG_THREAD_LOCAL _Thread_local
#elif defined(__GNUC__) || defined(__clang__)
#define NOVELLOG_THREAD_LOCAL __thread
#elif defined(_MSC_VER)
#define NOVELLOG_THREAD_LOCAL __declspec(thread)
#else
#define NOVELLOG_THREAD_LOCAL
#endif

static NOVELLOG_THREAD_LOCAL novellog_git_last_error g_last_error = {0, 0};

void novellog_git_clear_last_error(void)
{
    g_last_error.git_rc = 0;
    g_last_error.git_error_class = 0;
}

void novellog_git_record_last_error(int git_rc)
{
    const git_error *err = git_error_last();
    g_last_error.git_rc = git_rc;
    g_last_error.git_error_class = err != NULL ? err->klass : 0;
}

void novellog_git_record_last_error_if_unset(void)
{
    if (g_last_error.git_rc == 0 && g_last_error.git_error_class == 0) {
        const git_error *err = git_error_last();
        if (err != NULL && err->klass != 0) {
            g_last_error.git_rc = -1;
            g_last_error.git_error_class = err->klass;
        }
    }
}

novellog_git_last_error novellog_git_get_last_error(void)
{
    return g_last_error;
}

int novellog_git_init(void)
{
    novellog_git_clear_last_error();
    int rc = git_libgit2_init();
    if (rc < 0) {
        novellog_git_record_last_error(rc);
        return -1;
    }
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_SYSTEM, "");
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_GLOBAL, "");
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_XDG, "");
    git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_PROGRAMDATA, "");
    return 0;
}
