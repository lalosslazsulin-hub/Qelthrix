#ifndef QELTHRIX_FORKLINE_H
#define QELTHRIX_FORKLINE_H

#include <stdbool.h>
#include <stdint.h>

typedef enum {
    FORKLINE_PLATFORM_UNKNOWN = 0,
    FORKLINE_PLATFORM_GITHUB = 1,
    FORKLINE_PLATFORM_GITLAB = 2
} ForkLinePlatform;

typedef enum {
    FORKLINE_KIND_INVALID = 0,
    FORKLINE_KIND_REPOSITORY = 1,
    FORKLINE_KIND_GROUP = 2,
    FORKLINE_KIND_USER_OR_ORG = 3
} ForkLineKind;

typedef struct {
    ForkLinePlatform platform;
    ForkLineKind kind;
    char *namespace_name;
    char *name;
    char *canonical_url;
    bool is_valid;
} ForkLineResult;

ForkLineResult *forkline_analyze_url(const char *url_ptr);
void forkline_free_result(ForkLineResult *ptr);

#endif
