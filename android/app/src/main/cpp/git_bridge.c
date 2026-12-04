#include "git_clone.h"
#include "git_history.h"
#include "git_sync.h"

#include <jni.h>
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

static void put_field(JNIEnv *env, jobjectArray fields, jsize index, const char *text)
{
    jsize length = (jsize)strlen(text);
    jbyteArray bytes = (*env)->NewByteArray(env, length);
    if (bytes) {
        (*env)->SetByteArrayRegion(env, bytes, 0, length, (const jbyte *)text);
        if (!(*env)->ExceptionCheck(env)) {
            (*env)->SetObjectArrayElement(env, fields, index, bytes);
        }
        (*env)->DeleteLocalRef(env, bytes);
    }
}

static jobjectArray new_fields(JNIEnv *env, jsize count)
{
    jclass byte_array = (*env)->FindClass(env, "[B");
    return byte_array ? (*env)->NewObjectArray(env, count, byte_array, NULL) : NULL;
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
    if (review.fields || (*env)->ExceptionCheck(env)) {
        return review.fields;
    }
    jobjectArray failure = new_fields(env, 1);
    if (failure) {
        put_field(env, failure, 0,
            result == NOVELLOG_HISTORY_BLOCKED ? "history_blocked" : "history_failed");
    }
    return failure;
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
