use std::collections::{BTreeMap, HashMap, HashSet};
use std::ffi::{CStr, CString};
use std::os::raw::c_char;

/// Raw commit event passed from Swift or C into Rust.
#[repr(C)]
pub struct QxRawCommit {
    pub timestamp: i64,
    pub author_id: *const c_char,
    pub file_path: *const c_char,
    pub additions: u32,
    pub deletions: u32,
}

/// Aggregated commit statistics ready for the Qelthrix UI and timeline.
#[derive(Debug, Default)]
pub struct CommitMetrics {
    pub total_commits: usize,
    pub total_file_changes: usize,
    pub total_additions: u64,
    pub total_deletions: u64,
    pub unique_authors: usize,
    pub min_timestamp: i64,
    pub max_timestamp: i64,
    /// Map of file extension (e.g., "rs", "swift", "none") -> change count
    pub extension_counts: HashMap<String, usize>,
    /// Map of time bucket (timestamp aligned to bucket_seconds) -> commit count
    pub timeline_buckets: BTreeMap<i64, usize>,
}

/// Opaque handle exposed over the C ABI.
pub struct QxCommitCalculator {
    metrics: CommitMetrics,
}

impl CommitMetrics {
    /// Computes commit metrics, extension frequencies, and time-series buckets.
    /// `bucket_seconds` controls timeline granularity (e.g., 86400 for daily buckets).
    pub fn calculate(events: &[QxRawCommit], bucket_seconds: i64) -> Self {
        let mut metrics = CommitMetrics::default();
        if events.is_empty() {
            return metrics;
        }

        let bucket_size = bucket_seconds.max(1);
        let mut authors = HashSet::new();
        // Track unique commit timestamps per author to separate multi-file changes from commit counts
        let mut unique_commit_keys = HashSet::new();

        metrics.min_timestamp = i64::MAX;
        metrics.max_timestamp = i64::MIN;

        for event in events {
            let ts = event.timestamp;
            metrics.min_timestamp = metrics.min_timestamp.min(ts);
            metrics.max_timestamp = metrics.max_timestamp.max(ts);
            metrics.total_file_changes += 1;
            metrics.total_additions += event.additions as u64;
            metrics.total_deletions += event.deletions as u64;

            let author = unsafe {
                if event.author_id.is_null() {
                    "unknown".to_string()
                } else {
                    CStr::from_ptr(event.author_id)
                        .to_string_lossy()
                        .into_owned()
                }
            };
            authors.insert(author.clone());

            // Group file events sharing the exact same (timestamp, author) as one logical commit
            if unique_commit_keys.insert((ts, author)) {
                metrics.total_commits += 1;
                let bucket = (ts / bucket_size) * bucket_size;
                *metrics.timeline_buckets.entry(bucket).or_insert(0) += 1;
            }

            let path = unsafe {
                if event.file_path.is_null() {
                    ""
                } else {
                    CStr::from_ptr(event.file_path).to_str().unwrap_or("")
                }
            };

            let ext = extract_extension(path);
            *metrics.extension_counts.entry(ext).or_insert(0) += 1;
        }

        metrics.unique_authors = authors.len();
        metrics
    }

    /// Returns file extensions sorted descending by frequency.
    pub fn sorted_extensions(&self) -> Vec<(&String, &usize)> {
        let mut list: Vec<_> = self.extension_counts.iter().collect();
        list.sort_by(|a, b| b.1.cmp(a.1).then_with(|| a.0.cmp(b.0)));
        list
    }

    /// Serializes metrics into a compact JSON string for Swift/TypeScript UI layers.
    pub fn to_json(&self) -> String {
        let exts_json: Vec<String> = self
            .sorted_extensions()
            .into_iter()
            .map(|(ext, count)| format!(r#"{{"ext":"{}","count":{}}}"#, escape_json(ext), count))
            .collect();

        let buckets_json: Vec<String> = self
            .timeline_buckets
            .iter()
            .map(|(ts, count)| format!(r#"{{"timestamp":{},"commits":{}}}"#, ts, count))
            .collect();

        format!(
            r#"{{"total_commits":{},"total_file_changes":{},"total_additions":{},"total_deletions":{},"unique_authors":{},"min_timestamp":{},"max_timestamp":{},"extensions":[{}],"activity":[{}]}}"#,
            self.total_commits,
            self.total_file_changes,
            self.total_additions,
            self.total_deletions,
            self.unique_authors,
            if self.min_timestamp == i64::MAX { 0 } else { self.min_timestamp },
            if self.max_timestamp == i64::MIN { 0 } else { self.max_timestamp },
            exts_json.join(","),
            buckets_json.join(",")
        )
    }
}

fn extract_extension(path: &str) -> String {
    let filename = path.rsplit('/').next().unwrap_or(path);
    match filename.rsplit_once('.') {
        Some((stem, ext)) if !stem.is_empty() && !ext.is_empty() => ext.to_lowercase(),
        _ => "none".to_string(),
    }
}

fn escape_json(input: &str) -> String {
    input.replace('\\', "\\\\").replace('"', "\\\"")
}

// --- C-ABI Exports for Swift / C Bridging ---

#[no_mangle]
pub unsafe extern "C" fn qx_commits_calculate(
    events_ptr: *const QxRawCommit,
    count: usize,
    bucket_seconds: i64,
) -> *mut QxCommitCalculator {
    let slice = if events_ptr.is_null() || count == 0 {
        &[]
    } else {
        std::slice::from_raw_parts(events_ptr, count)
    };

    let metrics = CommitMetrics::calculate(slice, bucket_seconds);
    Box::into_raw(Box::new(QxCommitCalculator { metrics }))
}

#[no_mangle]
pub unsafe extern "C" fn qx_commits_total(handle: *const QxCommitCalculator) -> usize {
    handle.as_ref().map_or(0, |h| h.metrics.total_commits)
}

#[no_mangle]
pub unsafe extern "C" fn qx_commits_export_json(handle: *const QxCommitCalculator) -> *mut c_char {
    let Some(calc) = handle.as_ref() else {
        return std::ptr::null_mut();
    };
    CString::new(calc.metrics.to_json())
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn qx_commits_free_json(json_ptr: *mut c_char) {
    if !json_ptr.is_null() {
        let _ = CString::from_raw(json_ptr);
    }
}

#[no_mangle]
pub unsafe extern "C" fn qx_commits_free(handle: *mut QxCommitCalculator) {
    if !handle.is_null() {
        let _ = Box::from_raw(handle);
    }
}

