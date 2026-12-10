#include "git_clone.h"
#include "git_history.h"
#include "git_runtime.h"
#include "git_sync.h"

#include <jni.h>
#include <inttypes.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void wipe_and_free(char *text)
{
    if (text != NULL) {
        volatile char *secret = text;
        size_t length = strlen(text);
        for (size_t i = 0; i < length; ++i) {
            secret[i] = 0;
        }
        free(text);
    }
}

static char *copy_utf8(JNIEnv *env, jbyteArray value)
{
    if (!value || (*env)->ExceptionCheck(env)) {
        return NULL;
    }
    jsize length = (*env)->GetArrayLength(env, value);
    char *buffer = calloc((size_t)length + 1, 1);
    if (buffer == NULL) {
        return NULL;
    }

    (*env)->GetByteArrayRegion(env, value, 0, length, (jbyte *)buffer);
    if ((*env)->ExceptionCheck(env) || memchr(buffer, '\0', (size_t)length) != NULL) {
        free(buffer);
        return NULL;
    }
    return buffer;
}

JNIEXPORT jint JNICALL Java_com_novellog_novellog_AndroidGitCloner_cloneNative(
    JNIEnv *env, jobject self, jbyteArray url, jbyteArray branch,
    jbyteArray path, jbyteArray token, jbyteArray certificates)
{
    (void)self;
    char *url_text = copy_utf8(env, url);
    char *branch_text = copy_utf8(env, branch);
    char *path_text = copy_utf8(env, path);
    char *token_text = copy_utf8(env, token);
    char *certificates_text = copy_utf8(env, certificates);
    enum novellog_clone_result result = NOVELLOG_CLONE_FAILED;

    if (url_text && branch_text && path_text && token_text && certificates_text) {
        result = novellog_clone(url_text, branch_text, path_text, token_text, certificates_text);
    }

    wipe_and_free(token_text);
    free(url_text);
    free(branch_text);
    free(path_text);
    free(certificates_text);
    return result;
}

typedef struct {
    JNIEnv *env;
    jobjectArray fields;
} review_payload;

static int put_field_bytes(JNIEnv *env, jobjectArray fields, jsize index, const char *text, size_t length)
{
    if (length > INT_MAX || (*env)->ExceptionCheck(env)) {
        return -1;
    }
    jbyteArray bytes = (*env)->NewByteArray(env, (jsize)length);
    if (!bytes) {
        return -1;
    }
    if (length > 0) {
        (*env)->SetByteArrayRegion(env, bytes, 0, (jsize)length, (const jbyte *)text);
    }
    if (!(*env)->ExceptionCheck(env)) {
        (*env)->SetObjectArrayElement(env, fields, index, bytes);
    }
    (*env)->DeleteLocalRef(env, bytes);
    return (*env)->ExceptionCheck(env) ? -1 : 0;
}

static int put_field(JNIEnv *env, jobjectArray fields, jsize index, const char *text)
{
    return put_field_bytes(env, fields, index, text, strlen(text));
}

static jobjectArray new_fields(JNIEnv *env, jsize count)
{
    jclass byte_array = (*env)->FindClass(env, "[B");
    if (!byte_array) {
        return NULL;
    }
    jobjectArray fields = (*env)->NewObjectArray(env, count, byte_array, NULL);
    (*env)->DeleteLocalRef(env, byte_array);
    return fields;
}

static jobjectArray history_failure(JNIEnv *env, int result)
{
    if ((*env)->ExceptionCheck(env)) {
        return NULL;
    }
    jobjectArray failure = new_fields(env, 1);
    if (failure) {
        put_field(env, failure, 0,
            result == NOVELLOG_HISTORY_BLOCKED ? "history_blocked" : "history_failed");
    }
    return failure;
}

static void report_review(
    const char *branch, const char *head, const char *tree,
    git_diff *changes, void *data)
{
    review_payload *payload = data;
    JNIEnv *env = payload->env;
    size_t count = git_diff_num_deltas(changes);
    if (count > (INT_MAX - 3) / 2) {
        return;
    }
    jobjectArray fields = new_fields(env, (jsize)(count * 2 + 3));
    if (!fields) {
        return;
    }
    payload->fields = fields;
    put_field(env, fields, 0, branch);
    put_field(env, fields, 1, head);
    put_field(env, fields, 2, tree);
    for (size_t i = 0; i < count && !(*env)->ExceptionCheck(env); ++i) {
        const git_diff_delta *delta = git_diff_get_delta(changes, i);
        const char *kind = delta->status == GIT_DELTA_ADDED ? "added" :
            delta->status == GIT_DELTA_DELETED ? "deleted" : "modified";
        const char *path = delta->status == GIT_DELTA_DELETED
            ? delta->old_file.path : delta->new_file.path;
        put_field(env, fields, (jsize)(3 + 2 * i), kind);
        put_field(env, fields, (jsize)(4 + 2 * i), path);
    }
}

JNIEXPORT jobjectArray JNICALL Java_com_novellog_novellog_AndroidGitHistory_reviewNative(
    JNIEnv *env, jobject self, jbyteArray path)
{
    (void)self;
    review_payload review = {env, NULL};
    char *path_text = copy_utf8(env, path);
    int result = path_text
        ? novellog_git_review(path_text, report_review, &review)
        : NOVELLOG_HISTORY_FAILED;
    free(path_text);
    if (review.fields) {
        return review.fields;
    }
    return history_failure(env, result);
}

JNIEXPORT jint JNICALL Java_com_novellog_novellog_AndroidGitHistory_commitNative(
    JNIEnv *env, jobject self, jobjectArray values)
{
    (void)self;
    char *args[7] = {0};
    int result = NOVELLOG_HISTORY_FAILED;
    if ((*env)->GetArrayLength(env, values) != 7) {
        return result;
    }
    for (jsize i = 0; i < 7; ++i) {
        jbyteArray bytes = (*env)->GetObjectArrayElement(env, values, i);
        if (bytes) {
            args[i] = copy_utf8(env, bytes);
            (*env)->DeleteLocalRef(env, bytes);
        }
        if (!args[i]) {
            goto done;
        }
    }
    result = novellog_git_commit(args[0], args[1], args[2], args[3], args[4], args[5], args[6]);

done:
    for (size_t i = 0; i < 7; ++i) {
        free(args[i]);
    }
    return result;
}

typedef struct {
    JNIEnv *env;
    jobjectArray fields;
    jsize used;
    jsize line_count_index;
    int line_count;
} history_fields;

static int append_history_field(history_fields *data, const char *value)
{
    return put_field(data->env, data->fields, data->used++, value);
}

static jobjectArray finish_history_fields(history_fields *data, int result)
{
    JNIEnv *env = data->env;
    if (result != NOVELLOG_HISTORY_OK) {
        return history_failure(env, result);
    }
    if ((*env)->ExceptionCheck(env)) {
        return NULL;
    }
    jobjectArray fields = new_fields(env, data->used);
    if (!fields) {
        return NULL;
    }
    for (jsize i = 0; i < data->used; ++i) {
        jobject field = (*env)->GetObjectArrayElement(env, data->fields, i);
        if ((*env)->ExceptionCheck(env)) {
            return NULL;
        }
        (*env)->SetObjectArrayElement(env, fields, i, field);
        (*env)->DeleteLocalRef(env, field);
        if ((*env)->ExceptionCheck(env)) {
            return NULL;
        }
    }
    return fields;
}

static int report_log_entry(
    const char *oid, int64_t timestamp, const char *author,
    const char *summary, size_t summary_len, void *payload)
{
    history_fields *data = payload;
    char timestamp_text[32];
    snprintf(timestamp_text, sizeof(timestamp_text), "%" PRId64, timestamp);
    return append_history_field(data, oid) || append_history_field(data, timestamp_text) ||
        append_history_field(data, author) ||
        put_field_bytes(data->env, data->fields, data->used++, summary, summary_len);
}

JNIEXPORT jobjectArray JNICALL Java_com_novellog_novellog_AndroidGitHistory_logNative(
    JNIEnv *env, jobject self, jbyteArray path, jint limit)
{
    (void)self;
    char *path_text = copy_utf8(env, path);
    if (!path_text || limit < 0) {
        free(path_text);
        return history_failure(env, NOVELLOG_HISTORY_FAILED);
    }
    history_fields data = {env, new_fields(env, 4 * NOVELLOG_LOG_MAX_ENTRIES), 0, -1, 0};
    int result = data.fields
        ? novellog_git_log(path_text, (size_t)limit, report_log_entry, &data)
        : NOVELLOG_HISTORY_FAILED;
    free(path_text);
    return finish_history_fields(&data, result);
}

static int write_line_count(history_fields *data)
{
    if (data->line_count_index < 0) {
        return 0;
    }
    char count[32];
    snprintf(count, sizeof(count), "%d", data->line_count);
    return put_field(data->env, data->fields, data->line_count_index, count);
}

static int report_diff_file(const char *path, const char *kind, int is_binary, void *payload)
{
    history_fields *data = payload;
    if (write_line_count(data) || append_history_field(data, "F") ||
        append_history_field(data, path) || append_history_field(data, kind) ||
        append_history_field(data, is_binary ? "1" : "0")) {
        return -1;
    }
    data->line_count_index = data->used++;
    data->line_count = 0;
    return 0;
}

static int report_diff_line(
    char origin, int old_lineno, int new_lineno, const char *content, size_t content_len, void *payload)
{
    history_fields *data = payload;
    const char *kind = origin == '+' ? "added" : origin == '-' ? "deleted" : "context";
    char old_number[32];
    char new_number[32];
    snprintf(old_number, sizeof(old_number), "%d", old_lineno);
    snprintf(new_number, sizeof(new_number), "%d", new_lineno);
    ++data->line_count;
    return append_history_field(data, kind) || append_history_field(data, old_number) ||
        append_history_field(data, new_number) ||
        put_field_bytes(data->env, data->fields, data->used++, content, content_len);
}

JNIEXPORT jobjectArray JNICALL Java_com_novellog_novellog_AndroidGitHistory_diffNative(
    JNIEnv *env, jobject self, jbyteArray path, jbyteArray commit_oid)
{
    (void)self;
    char *path_text = copy_utf8(env, path);
    char *oid_text = copy_utf8(env, commit_oid);
    int result = NOVELLOG_HISTORY_FAILED;
    history_fields data = {env, NULL, 2, -1, 0};
    if (path_text && (!commit_oid || oid_text)) {
        data.fields = new_fields(env, 2 + 5 * NOVELLOG_DIFF_MAX_FILES + 4 * NOVELLOG_DIFF_MAX_LINES);
        if (data.fields) {
            int truncated;
            result = novellog_git_diff(path_text, oid_text,
                report_diff_file, report_diff_line, &data, &truncated);
            if (result == NOVELLOG_HISTORY_OK &&
                (write_line_count(&data) || put_field(env, data.fields, 0, "ok") ||
                 put_field(env, data.fields, 1, truncated ? "1" : "0"))) {
                result = NOVELLOG_HISTORY_FAILED;
            }
        }
    }
    free(path_text);
    free(oid_text);
    return finish_history_fields(&data, result);
}

static const char *sync_error_code(int result)
{
    switch (result) {
        case NOVELLOG_SYNC_AUTH_FAILED:
            return "sync_auth_failed";
        case NOVELLOG_SYNC_PERMISSION_DENIED:
            return "sync_permission_denied";
        case NOVELLOG_SYNC_CERTIFICATE_FAILED:
            return "sync_certificate_failed";
        case NOVELLOG_SYNC_OFFLINE:
            return "sync_offline";
        case NOVELLOG_SYNC_NON_FAST_FORWARD:
            return "sync_non_fast_forward";
        case NOVELLOG_SYNC_NOT_FAST_FORWARD:
            return "sync_not_fast_forward";
        case NOVELLOG_SYNC_DIRTY:
            return "sync_dirty";
        case NOVELLOG_SYNC_STALE:
            return "sync_stale";
        case NOVELLOG_SYNC_BLOCKED:
            return "sync_blocked";
        default:
            return "sync_failed";
    }
}

static void report_fetch(
    const char *branch, const char *head, const char *remote_head,
    size_t ahead, size_t behind, void *data)
{
    review_payload *payload = data;
    JNIEnv *env = payload->env;
    jobjectArray fields = new_fields(env, 5);
    if (!fields) {
        return;
    }
    payload->fields = fields;
    put_field(env, fields, 0, branch);
    put_field(env, fields, 1, head);
    if (remote_head != NULL) {
        put_field(env, fields, 2, remote_head);
    }
    char ahead_text[32];
    char behind_text[32];
    snprintf(ahead_text, sizeof(ahead_text), "%zu", ahead);
    snprintf(behind_text, sizeof(behind_text), "%zu", behind);
    put_field(env, fields, 3, ahead_text);
    put_field(env, fields, 4, behind_text);
}

JNIEXPORT jobjectArray JNICALL Java_com_novellog_novellog_AndroidGitSync_fetchNative(
    JNIEnv *env, jobject self, jbyteArray path, jbyteArray branch,
    jbyteArray token, jbyteArray certificates)
{
    (void)self;
    review_payload fetch_data = {env, NULL};
    char *path_text = copy_utf8(env, path);
    char *branch_text = copy_utf8(env, branch);
    char *token_text = copy_utf8(env, token);
    char *certificates_text = copy_utf8(env, certificates);
    int result = NOVELLOG_SYNC_FAILED;

    if (path_text && branch_text && token_text && certificates_text) {
        result = novellog_sync_fetch(
            path_text, branch_text, token_text, certificates_text, 0,
            report_fetch, &fetch_data);
    }

    wipe_and_free(token_text);
    free(path_text);
    free(branch_text);
    free(certificates_text);

    if (result == NOVELLOG_SYNC_OK && (fetch_data.fields || (*env)->ExceptionCheck(env))) {
        return fetch_data.fields;
    }
    if ((*env)->ExceptionCheck(env)) {
        return NULL;
    }

    jobjectArray failure = new_fields(env, 1);
    if (failure) {
        put_field(env, failure, 0, sync_error_code(result));
    }
    return failure;
}

JNIEXPORT jint JNICALL Java_com_novellog_novellog_AndroidGitSync_pushNative(
    JNIEnv *env, jobject self, jbyteArray path, jbyteArray branch,
    jbyteArray head, jbyteArray token, jbyteArray certificates)
{
    (void)self;
    char *path_text = copy_utf8(env, path);
    char *branch_text = copy_utf8(env, branch);
    char *head_text = copy_utf8(env, head);
    char *token_text = copy_utf8(env, token);
    char *certificates_text = copy_utf8(env, certificates);
    int result = NOVELLOG_SYNC_FAILED;

    if (path_text && branch_text && head_text && token_text && certificates_text) {
        result = novellog_sync_push(
            path_text, branch_text, head_text, token_text, certificates_text, 0);
    }

    wipe_and_free(token_text);
    free(path_text);
    free(branch_text);
    free(head_text);
    free(certificates_text);
    return result;
}

JNIEXPORT jint JNICALL Java_com_novellog_novellog_AndroidGitSync_fastForwardNative(
    JNIEnv *env, jobject self, jbyteArray path, jbyteArray branch,
    jbyteArray head, jbyteArray target)
{
    (void)self;
    char *path_text = copy_utf8(env, path);
    char *branch_text = copy_utf8(env, branch);
    char *head_text = copy_utf8(env, head);
    char *target_text = copy_utf8(env, target);
    int result = NOVELLOG_SYNC_FAILED;

    if (path_text && branch_text && head_text && target_text) {
        result = novellog_sync_fast_forward(
            path_text, branch_text, head_text, target_text);
    }

    free(path_text);
    free(branch_text);
    free(head_text);
    free(target_text);
    return result;
}

JNIEXPORT jintArray JNICALL Java_com_novellog_novellog_AndroidGitDebugLog_lastErrorNative(
    JNIEnv *env, jclass self)
{
    (void)self;
    novellog_git_last_error err = novellog_git_get_last_error();
    jint values[2] = {(jint)err.git_rc, (jint)err.git_error_class};
    jintArray out = (*env)->NewIntArray(env, 2);
    if (out != NULL) {
        (*env)->SetIntArrayRegion(env, out, 0, 2, values);
    }
    return out;
}
