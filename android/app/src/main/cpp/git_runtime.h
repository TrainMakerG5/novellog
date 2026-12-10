#ifndef NOVELLOG_GIT_RUNTIME_H
#define NOVELLOG_GIT_RUNTIME_H

/* 直近の libgit2 失敗コード（数値のみ・認証情報やメッセージ文字列を含まない）を保持します。 */
typedef struct {
    int git_rc;
    int git_error_class;
} novellog_git_last_error;

int novellog_git_init(void);
void novellog_git_clear_last_error(void);
void novellog_git_record_last_error(int git_rc);
void novellog_git_record_last_error_if_unset(void);
novellog_git_last_error novellog_git_get_last_error(void);

#endif
