import asyncio
import hashlib
import os
import re
from collections import Counter
from datetime import datetime, timezone
from enum import Enum
from typing import Dict, List, Literal, Optional
from uuid import uuid4

import httpx
from fastapi import BackgroundTasks, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

app = FastAPI(title="Qelthrix Visualization Coordinator", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


class JobStatus(str, Enum):
    QUEUED = "queued"
    CHECKING = "checking"
    COMPLETED = "completed"
    FAILED = "failed"


class VisualizationRequest(BaseModel):
    provider: Literal["github", "gitlab"]
    target: str = Field(
        ...,
        description="GitHub 'owner/repo' or GitLab group path/ID (e.g., 'gitlab-org/gl-infra')",
    )
    branch: Optional[str] = None
    max_commits: int = Field(default=200, ge=1, le=2000)
    webhook_url: Optional[str] = Field(
        default=None,
        description="Optional callback URL to push the completed payload to your app",
    )


class CommitEvent(BaseModel):
    sha: str
    author: str
    author_color: str
    timestamp: str
    project: str
    file_path: str
    extension: str
    action: Literal["A", "M", "D"]


class ExtensionStat(BaseModel):
    extension: str
    count: int
    percentage: float
    color_hex: str


class FinishedVisualization(BaseModel):
    job_id: str
    provider: Literal["github", "gitlab"]
    target: str
    active_date: str
    total_commits: int
    top_extensions: List[ExtensionStat]
    commits_over_time: Dict[str, int]
    events: List[CommitEvent]


class JobState(BaseModel):
    job_id: str
    provider: Literal["github", "gitlab"]
    target: str
    status: JobStatus
    progress: float = 0.0
    message: str = "Queued"
    result: Optional[FinishedVisualization] = None


# In-memory state store (replace with Redis/SQLite for multi-worker deployments)
JOBS: Dict[str, JobState] = {}
ACTIVE_TARGETS: Dict[str, str] = {}  # Maps "provider:target" -> active job_id


def deterministic_color(seed: str) -> str:
    digest = hashlib.sha256(seed.encode("utf-8")).hexdigest()
    return f"#{digest[:6]}"


def extract_extension(filepath: str) -> str:
    base = os.path.basename(filepath)
    if "." not in base or base.startswith(".") and base.count(".") == 1:
        return base if base.startswith(".") else "(no ext)"
    return f".{base.rsplit('.', 1)[-1].lower()}"


async def fetch_github_repo(
    client: httpx.AsyncClient, job: JobState, repo: str, max_commits: int
) -> List[CommitEvent]:
    headers = {"Accept": "application/vnd.github+json"}
    if token := os.getenv("GITHUB_TOKEN"):
        headers["Authorization"] = f"Bearer {token}"

    job.message = f"Checking GitHub repository {repo}..."
    resp = await client.get(
        f"https://github.com{repo}/commits",
        params={"per_page": min(max_commits, 100)},
        headers=headers,
    )
    if resp.status_code != 200:
        raise RuntimeError(f"GitHub API error {resp.status_code}: {resp.text[:120]}")

    commits_meta = resp.json()[:max_commits]
    events: List[CommitEvent] = []

    for idx, item in enumerate(commits_meta):
        sha = item["sha"]
        author = item["commit"]["author"]["name"]
        ts = item["commit"]["author"]["date"]

        detail_resp = await client.get(
            f"https://github.com{repo}/commits/{sha}", headers=headers
        )
        if detail_resp.status_code == 200:
            files = detail_resp.json().get("files", [])
            for f in files:
                status_map = {"added": "A", "removed": "D"}
                action = status_map.get(f.get("status", "modified"), "M")
                fname = f["filename"]
                events.append(
                    CommitEvent(
                        sha=sha[:12],
                        author=author,
                        author_color=deterministic_color(f"{job.job_id}:{author}"),
                        timestamp=ts,
                        project=repo,
                        file_path=fname,
                        extension=extract_extension(fname),
                        action=action,
                    )
                )

        job.progress = round(((idx + 1) / max(len(commits_meta), 1)) * 90, 1)
        job.message = f"Checked {idx + 1}/{len(commits_meta)} commits in {repo}"

    return events


async def fetch_gitlab_group(
    client: httpx.AsyncClient, job: JobState, group: str, max_commits: int
) -> List[CommitEvent]:
    headers = {}
    if token := os.getenv("GITLAB_TOKEN"):
        headers["PRIVATE-TOKEN"] = token

    encoded_group = group.replace("/", "%2F")
    job.message = f"Checking GitLab group {group}..."
    proj_resp = await client.get(
        f"https://gitlab.com{encoded_group}/projects",
        params={"include_subgroups": "true", "per_page": 50},
        headers=headers,
    )
    if proj_resp.status_code != 200:
        raise RuntimeError(f"GitLab API error {proj_resp.status_code}: {proj_resp.text[:120]}")

    projects = proj_resp.json()
    if not projects:
        return []

    per_project_limit = max(1, max_commits // len(projects))
    events: List[CommitEvent] = []

    for p_idx, proj in enumerate(projects):
        pid = proj["id"]
        ppath = proj["path_with_namespace"]
        job.message = f"Scanning project {ppath} ({p_idx + 1}/{len(projects)})..."

        c_resp = await client.get(
            f"https://gitlab.com{pid}/repository/commits",
            params={"per_page": per_project_limit},
            headers=headers,
        )
        if c_resp.status_code != 200:
            continue

        for commit in c_resp.json():
            sha = commit["id"]
            author = commit["author_name"]
            ts = commit["committed_date"]

            diff_resp = await client.get(
                f"https://gitlab.com{pid}/repository/commits/{sha}/diff",
                headers=headers,
            )
            if diff_resp.status_code == 200:
                for d in diff_resp.json():
                    fpath = d.get("new_path") or d.get("old_path") or "unknown"
                    action: Literal["A", "M", "D"] = (
                        "A" if d.get("new_file") else "D" if d.get("deleted_file") else "M"
                    )
                    events.append(
                        CommitEvent(
                            sha=sha[:12],
                            author=author,
                            author_color=deterministic_color(f"{job.job_id}:{author}"),
                            timestamp=ts,
                            project=ppath,
                            file_path=fpath,
                            extension=extract_extension(fpath),
                            action=action,
                        )
                    )

        job.progress = round(((p_idx + 1) / len(projects)) * 90, 1)

    return events


async def process_visualization_job(job_id: str, req: VisualizationRequest) -> None:
    job = JOBS[job_id]
    job.status = JobStatus.CHECKING
    target_key = f"{req.provider}:{req.target}"

    try:
        async with httpx.AsyncClient(timeout=30.0) as client:
            if req.provider == "github":
                events = await fetch_github_repo(client, job, req.target, req.max_commits)
            else:
                events = await fetch_gitlab_group(client, job, req.target, req.max_commits)

            # Sort chronologically for Qelthrix timeline playback
            events.sort(key=lambda e: e.timestamp)

            # Compute extension & timeline statistics
            ext_counts = Counter(e.extension for e in events)
            total_files = max(sum(ext_counts.values()), 1)
            top_extensions = [
                ExtensionStat(
                    extension=ext,
                    count=count,
                    percentage=round((count / total_files) * 100, 2),
                    color_hex=deterministic_color(ext),
                )
                for ext, count in ext_counts.most_common(12)
            ]

            commits_by_day: Counter = Counter()
            seen_shas = set()
            for e in events:
                if e.sha not in seen_shas:
                    seen_shas.add(e.sha)
                    commits_by_day[e.timestamp[:10]] += 1

            finished = FinishedVisualization(
                job_id=job_id,
                provider=req.provider,
                target=req.target,
                active_date=events[-1].timestamp if events else datetime.now(timezone.utc).isoformat(),
                total_commits=len(seen_shas),
                top_extensions=top_extensions,
                commits_over_time=dict(sorted(commits_by_day.items())),
                events=events,
            )

            job.result = finished
            job.status = JobStatus.COMPLETED
            job.progress = 100.0
            job.message = "Visualization data ready"

            # Push finished result to your app if a webhook/callback URL was supplied
            if req.webhook_url:
                await client.post(req.webhook_url, json=finished.model_dump())

    except Exception as exc:
        job.status = JobStatus.FAILED
        job.message = str(exc)
    finally:
        if ACTIVE_TARGETS.get(target_key) == job_id:
            del ACTIVE_TARGETS[target_key]


@app.post("/api/v1/visualize", response_model=JobState)
async def start_visualization(req: VisualizationRequest, background_tasks: BackgroundTasks):
    """Starts checking a GitHub repository or GitLab group (or attaches to an active check)."""
    clean_target = re.sub(r"^https?://(github\.com|gitlab\.com)/", "", req.target).strip("/")
    req.target = clean_target
target_key = f"{req.provider}:{clean_target}"
# Deduplicate if Qelthrix is already checking this exact repo or group
if existing_id := ACTIVE_TARGETS.get(target_key):
if existing_id in JOBS:
return JOBS[existing_id]
job_id = str(uuid4())
job = JobState(
job_id=job_id,
provider=req.provider,
target=clean_target,
status=JobStatus.QUEUED,
message=f"Queued {req.provider} target: {clean_target}",
)
JOBS[job_id] = job
ACTIVE_TARGETS[target_key] = job_id
background_tasks.add_task(process_visualization_job, job_id, req)
return job
@app.get("/api/v1/active", response_model=List[JobState])
async def list_currently_checking():
"""Returns every repository or GitLab group Qelthrix is currently checking."""
return [JOBS[jid] for jid in ACTIVE_TARGETS.values() if jid in JOBS]
@app.get("/api/v1/jobs/{job_id}", response_model=JobState)
async def get_job_status(job_id: str):
"""Polls status and retrieves the finished JSON payload for the iOS/macOS app."""
if job_id not in JOBS:
raise HTTPException(status_code=404, detail="Visualization job not found")
return JOBS[job_id]
if name == "main":
import uvicorn
uvicorn.run("qelthrix_server:app", host="0.0.0.0", port=8000, reload=True)
