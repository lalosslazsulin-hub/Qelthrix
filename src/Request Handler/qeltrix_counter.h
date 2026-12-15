#ifndef QELTHRIX_COMMITS_H
#define QELTHRIX_COMMITS_H

#include <stdint.h>
#include <stddef.h>

typedef struct {
    int64_t timestamp;
    const char *author_id;
    const char *file_path;
    uint32_t additions;
    uint32_t deletions;
} QxRawCommit;

typedef struct QxCommitCalculator QxCommitCalculator;

QxCommitCalculator *qx_commits_calculate(const QxRawCommit *events_ptr, size_t count, int64_t bucket_seconds);
size_t qx_commits_total(const QxCommitCalculator *handle);
char *qx_commits_export_json(const QxCommitCalculator *handle);
void qx_commits_free_json(char *json_ptr);
void qx_commits_free(QxCommitCalculator *handle);

#endif
