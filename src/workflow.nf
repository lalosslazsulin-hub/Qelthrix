#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

params.repo_url = ""
params.branch   = "main"
params.outdir   = "./qelthrix_output"

process CLONE_AND_EXTRACT_LOG {
    tag "${repo_name}"

    input:
    tuple val(repo_name), val(repo_url), val(branch)

    output:
    tuple val(repo_name), path("${repo_name}_raw_commits.txt")

    script:
    """
    git clone --branch ${branch} --single-branch ${repo_url} repo_dir
    cd repo_dir
    git log --reverse --pretty=format:"COMMIT|%H|%at|%an" --name-status > ../${repo_name}_raw_commits.txt
    """
}

process CALCULATE_COMMIT_METRICS {
    tag "${repo_name}"
    publishDir "${params.outdir}/${repo_name}", mode: 'copy'

    input:
    tuple val(repo_name), path(raw_log)

    output:
    tuple val(repo_name), path("${repo_name}_metrics.json"), path("${repo_name}_events.tsv")

    script:
    """
    python3 - << 'EOF'
    import json
    import os
    from collections import Counter

    total_commits = 0
    authors = Counter()
    extensions = Counter()
    events = []

    current_hash = None
    current_ts = None

    with open("${raw_log}", "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            if line.startswith("COMMIT|"):
                parts = line.split("|")
                if len(parts) >= 4:
                    total_commits += 1
                    current_hash = parts[1]
                    current_ts = parts[2]
                    authors[parts[3]] += 1
            elif current_hash and "\\t" in line:
                status_parts = line.split("\\t")
                action = status_parts[0][0]
                filepath = status_parts[-1]
                
                basename = os.path.basename(filepath)
                if "." in basename and not basename.startswith("."):
                    ext = "." + basename.rsplit(".", 1)[-1].lower()
                elif basename.startswith(".") and basename.count(".") > 1:
                    ext = "." + basename.rsplit(".", 1)[-1].lower()
                else:
                    ext = "(none)"
                
                extensions[ext] += 1
                events.append(f"{current_ts}\\t{current_hash}\\t{action}\\t{filepath}\\t{ext}")

    metrics = {
        "source": "${repo_name}",
        "total_commits": total_commits,
        "unique_contributors": len(authors),
        "top_contributors": dict(authors.most_common(10)),
        "extension_counts": dict(extensions.most_common())
    }

    with open("${repo_name}_metrics.json", "w", encoding="utf-8") as out_json:
        json.dump(metrics, out_json, indent=2)

    with open("${repo_name}_events.tsv", "w", encoding="utf-8") as out_tsv:
        out_tsv.write("timestamp\\thash\\taction\\tpath\\textension\\n")
        for ev in events:
            out_tsv.write(ev + "\\n")
    EOF
    """
}

workflow QELTHRIX_COMMIT_PIPELINE {
    take:
    repo_ch // tuple(repo_name, repo_url, branch)

    main:
    raw_logs_ch = CLONE_AND_EXTRACT_LOG(repo_ch)
    metrics_ch  = CALCULATE_COMMIT_METRICS(raw_logs_ch)

    emit:
    metrics = metrics_ch
}

workflow {
    if (!params.repo_url) {
        error "Please provide --repo_url (e.g., nextflow run qelthrix_commits.nf --repo_url https://github.com)"
    }

    def name = file(params.repo_url).baseName
    input_ch = Channel.of(tuple(name, params.repo_url, params.branch))

    QELTHRIX_COMMIT_PIPELINE(input_ch)
}
