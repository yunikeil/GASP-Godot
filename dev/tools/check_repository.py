"""Check the tracked tree, including files added with git add -f."""
import ast
from pathlib import Path, PurePosixPath
import posixpath
import re
import subprocess
import sys
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[2]

BLOCKED = {".res", ".scn", ".uasset", ".umap", ".fbx", ".wav", ".pose", ".t3d",
           ".bundle", ".zip", ".pfx", ".pem", ".key", ".mp4", ".log"}
LOCAL_LINK = re.compile(r"\]\(([^)]+)\)")


def git(*args, **kwargs):
    return subprocess.check_output(["git", *args], cwd=ROOT, **kwargs)


def main():
    # Read the index, so local generated files and unstaged edits cannot
    # hide a missing resource or change the result of a pre-commit check.
    files = {}
    for entry in git("ls-files", "-s", "-z").decode("utf-8").rstrip("\0").split("\0"):
        meta, name = entry.split("\t", 1)
        mode, oid, stage = meta.split()
        if stage != "0" or mode not in {"100644", "100755"}:
            raise SystemExit(f"Unexpected index entry: {name}")
        files[name] = oid
    request = "".join(oid + "\n" for oid in files.values()).encode()
    sizes = git("cat-file", "--batch-check=%(objectsize)", input=request).splitlines()
    local = set(git("show", ":dev/tools/local-data.txt").decode("utf-8").splitlines())
    local.add("dev/tools/layout.json")
    problems = []
    for name, size in zip(files, sizes, strict=True):
        path = ROOT / name
        parts = PurePosixPath(name).parts
        if (name in local or path.suffix.lower() in BLOCKED
                or set(parts) & {".godot", ".backups", ".env", "dist"}):
            problems.append(f"Local-only file tracked: {name}")
        if int(size) > 5_000_000:
            problems.append(f"File exceeds the project's 5 MB budget: {name}")
        if path.suffix == ".py":
            ast.parse(git("show", ":" + name), filename=name)
        if path.suffix != ".md":
            continue
        for match in LOCAL_LINK.finditer(git("show", ":" + name).decode("utf-8")):
            url = match.group(1).split("#", 1)[0]
            if not url or url.startswith(("https://", "http://")):
                continue
            target = posixpath.normpath(posixpath.join(posixpath.dirname(name), unquote(url)))
            if target not in files and not any(p.startswith(target + "/") for p in files):
                problems.append(f"{name}: missing tracked link {url}")
    if problems:
        print("\n".join(problems), file=sys.stderr)
        return 1
    print(f"Checked {len(files)} tracked files, local data exclusions and Markdown links.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
