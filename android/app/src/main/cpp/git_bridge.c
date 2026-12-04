#include "git_clone.h"
#include "git_history.h"

#include <jni.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>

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

    if (token_text) {
        volatile char *secret = token_text;
        size_t length = strlen(token_text);
        for (size_t i = 0; i < length; i++) {
            secret[i] = 0;
        }
    }
    free(url_text);
    free(branch_text);
    free(path_text);
    free(token_text);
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
