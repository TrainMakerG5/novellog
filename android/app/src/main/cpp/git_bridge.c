#include "git_clone.h"

#include <jni.h>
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
