import json
from collections import Counter
from pathlib import Path


def collect_extension_counts(node, counter: Counter) -> None:
    """Recursively counts occurrences of the 'file_extension' key."""
    if isinstance(node, dict):
        if "file_extension" in node and isinstance(node["file_extension"], str):
            weight = node.get("count", 1) if isinstance(node.get("count"), int) else 1
            counter[node["file_extension"]] += weight
        for key, value in node.items():
            if key != "most_used_extensions":
                collect_extension_counts(value, counter)
    elif isinstance(node, list):
        for item in node:
            collect_extension_counts(item, counter)


def build_summary(stats_dir: str = "stats", top_n: int = 10) -> None:
    stats_path = Path(stats_dir)
    summary_file = stats_path / "most_used_summary.json"
    counter: Counter[str] = Counter()

    for json_file in stats_path.glob("*.json"):
        if json_file == summary_file:
            continue
        with open(json_file, "r", encoding="utf-8") as f:
            data = json.load(f)
        collect_extension_counts(data, counter)

    total = sum(counter.values())
    ranked = [
        {
            "rank": idx + 1,
            "file_extension": ext,
            "files_count": count,
            "share_percent": round((count / total) * 100, 2) if total else 0.0,
        }
        for idx, (ext, count) in enumerate(counter.most_common(top_n))
    ]

    output = {
        "total_tracked_files": total,
        "top_file_extensions": ranked,
    }

    with open(summary_file, "w", encoding="utf-8") as f:
        json.dump(output, f, indent=2)

    print(f"Top {len(ranked)} Most-Used File Extensions (Total: {total}):")
    for item in ranked:
        print(f"  #{item['rank']} {item['file_extension']:<16} {item['files_count']} ({item['share_percent']}%)")


if __name__ == "__main__":
    build_summary()
