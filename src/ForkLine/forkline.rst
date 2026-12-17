use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::ptr;

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ForkLinePlatform {
    Unknown = 0,
    GitHub = 1,
    GitLab = 2,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ForkLineKind {
    Invalid = 0,
    Repository = 1,
    Group = 2,
    UserOrOrg = 3,
}

#[repr(C)]
pub struct ForkLineResult {
    pub platform: ForkLinePlatform,
    pub kind: ForkLineKind,
    pub namespace: *mut c_char,
    pub name: *mut c_char,
    pub canonical_url: *mut c_char,
    pub is_valid: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AnalyzedLink {
    pub platform: ForkLinePlatform,
    pub kind: ForkLineKind,
    pub namespace: String,
    pub name: String,
    pub canonical_url: String,
}

pub fn analyze_link(raw_url: &str) -> Option<AnalyzedLink> {
    let trimmed = raw_url.trim();
    if trimmed.is_empty() {
        return None;
    }

    let without_scheme = trimmed
        .strip_prefix("https://")
        .or_else(|| trimmed.strip_prefix("http://"))
        .unwrap_or(trimmed);

    let clean_path = without_scheme
        .split(['?', '#'])
        .next()
        .unwrap_or("")
        .trim_end_matches('/')
        .trim_end_matches(".git");

    let mut segments = clean_path.split('/').filter(|s| !s.is_empty());
    let host = segments.next()?.to_lowercase();
    let path_parts: Vec<&str> = segments.collect();

    if host == "github.com" || host == "https://github.com" {
        analyze_github(&path_parts)
    } else if host == "gitlab.com" || host == "https://gitlab.com" || host.contains("gitlab") {
        analyze_gitlab(&host, &path_parts)
    } else {
        None
    }
}

fn analyze_github(parts: &[&str]) -> Option<AnalyzedLink> {
    match parts.len() {
        1 => Some(AnalyzedLink {
            platform: ForkLinePlatform::GitHub,
            kind: ForkLineKind::UserOrOrg,
            namespace: parts[0].to_string(),
            name: String::new(),
            canonical_url: format!("https://github.com{}", parts[0]),
        }),
        n if n >= 2 => {
            let owner = parts[0];
            let repo = parts[1];
            Some(AnalyzedLink {
                platform: ForkLinePlatform::GitHub,
                kind: ForkLineKind::Repository,
                namespace: owner.to_string(),
                name: repo.to_string(),
                canonical_url: format!("https://github.com{}/{}", owner, repo),
            })
        }
        _ => None,
    }
}

fn analyze_gitlab(host: &str, parts: &[&str]) -> Option<AnalyzedLink> {
    if parts.is_empty() {
        return None;
    }

    let clean_host = host.strip_prefix("www.").unwrap_or(host);

    if parts[0] == "groups" && parts.len() >= 2 {
        let group_path = parts[1..].join("/");
        let group_name = parts.last().copied().unwrap_or("").to_string();
        return Some(AnalyzedLink {
            platform: ForkLinePlatform::GitLab,
            kind: ForkLineKind::Group,
            namespace: group_path.clone(),
            name: group_name,
            canonical_url: format!("https://{}/groups/{}", clean_host, group_path),
        });
    }

    if parts.len() == 1 {
        return Some(AnalyzedLink {
            platform: ForkLinePlatform::GitLab,
            kind: ForkLineKind::Group,
            namespace: parts[0].to_string(),
            name: parts[0].to_string(),
            canonical_url: format!("https://{}/{}", clean_host, parts[0]),
        });
    }

    let stop_idx = parts.iter().position(|&p| p == "-").unwrap_or(parts.len());
    let entity_parts = &parts[..stop_idx];

    if entity_parts.len() >= 2 {
        let namespace = entity_parts[..entity_parts.len() - 1].join("/");
        let repo = entity_parts[entity_parts.len() - 1];
        Some(AnalyzedLink {
            platform: ForkLinePlatform::GitLab,
            kind: ForkLineKind::Repository,
            namespace: namespace.clone(),
            name: repo.to_string(),
            canonical_url: format!("https://{}/{}/{}", clean_host, namespace, repo),
        })
    } else {
        None
    }
}

fn to_c_string(s: &str) -> *mut c_char {
    CString::new(s).map(|c| c.into_raw()).unwrap_or(ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn forkline_analyze_url(url_ptr: *const c_char) -> *mut ForkLineResult {
    let input = if url_ptr.is_null() {
        ""
    } else {
        unsafe { CStr::from_ptr(url_ptr).to_str().unwrap_or("") }
    };

    let result = match analyze_link(input) {
        Some(parsed) => ForkLineResult {
            platform: parsed.platform,
            kind: parsed.kind,
            namespace: to_c_string(&parsed.namespace),
            name: to_c_string(&parsed.name),
            canonical_url: to_c_string(&parsed.canonical_url),
            is_valid: true,
        },
        None => ForkLineResult {
            platform: ForkLinePlatform::Unknown,
            kind: ForkLineKind::Invalid,
            namespace: to_c_string(""),
            name: to_c_string(""),
            canonical_url: to_c_string(""),
            is_valid: false,
        },
    };

    Box::into_raw(Box::new(result))
}

#[no_mangle]
pub extern "C" fn forkline_free_result(ptr: *mut ForkLineResult) {
    if ptr.is_null() {
        return;
    }
    unsafe {
        let res = Box::from_raw(ptr);
        if !res.namespace.is_null() {
            let _ = CString::from_raw(res.namespace);
        }
        if !res.name.is_null() {
            let _ = CString::from_raw(res.name);
        }
        if !res.canonical_url.is_null() {
            let _ = CString::from_raw(res.canonical_url);
        }
    }
      }
