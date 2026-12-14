import hashlib
import json
import os
from collections import Counter
from pathlib import Path

IGNORE_DIRS = {".git", "node_modules", "__pycache__", ".venv", "stats"}


def get_extension_key(filename: str) -> str:
    """Extracts a normalized file extension key, supporting extensionless files."""
    path = Path(filename)
    if path.name.startswith(".") and len(path.suffixes) == 0:
        return path.name.lower()  # e.g., .gitignore, .env
    if not path.suffix:
        return "(no extension)"
    return path.suffix.lower()


def deterministic_color(ext_key: str) -> str:
    """Generates a consistent hex color for a given file extension key."""
    digest = hashlib.sha256(ext_key.encode("utf-8")).hexdigest()
    return f"#{digest[:6]}"


def scan_workspace(root_dir: str = ".", output_path: str = "stats/file_extensions.json") -> dict:
    counts: Counter[str] = Counter()
    total_files = 0

    for current_root, dirs, files in os.walk(root_dir):
        dirs[:] = [d for d in dirs if d not in IGNORE_DIRS]
        for file in files:
            ext_key = get_extension_key(file)
            counts[ext_key] += 1
            total_files += 1

    extensions_list = []
    for ext_key, count in counts.most_common():
        percentage = round((count / total_files) * 100, 2) if total_files else 0.0
        extensions_list.append({
            "file_extension": ext_key,
            "count": count,
            "percentage": percentage,
            "color": deterministic_color(ext_key),
        })

    payload = {
        "total_files": total_files,
        "most_used_extensions": extensions_list,
    }

    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2)

    return payload


if __name__ == "__main__":
    result = scan_workspace()
    print(f"Scanned {result['total_files']} files -> saved to stats/file_extensions.json")
