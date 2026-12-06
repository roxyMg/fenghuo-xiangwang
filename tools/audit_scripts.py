"""Read-only source inventory and repository conventions; no third-party packages.

Godot remains the authority for GDScript parsing and runtime checks. This audit
checks source hygiene and literal script references without loading any scenes.
"""

import argparse
import ast
import json
import re
from pathlib import Path


SOURCE_DIRS = ("scripts", "tests", "tools")
SOURCE_SUFFIXES = {".gd", ".py", ".ps1"}
SNAKE_CASE = re.compile(r"_?[a-z][a-z0-9]*(?:_[a-z0-9]+)*\Z")
PASCAL_CASE = re.compile(r"[A-Z][A-Za-z0-9]*\Z")


def mask_gd(text: str) -> str:
    """Mask strings/comments, retaining newlines and offsets for diagnostics."""
    result = list(text)
    index = 0
    while index < len(text):
        if text[index] == "#":
            end = text.find("\n", index)
            end = len(text) if end < 0 else end
        elif text[index] in "\"'":
            quote = text[index]
            delimiter = quote * 3 if text.startswith(quote * 3, index) else quote
            end = index + len(delimiter)
            while end < len(text):
                if text[end] == "\\":
                    end += 2
                elif text.startswith(delimiter, end):
                    end += len(delimiter)
                    break
                else:
                    end += 1
        else:
            index += 1
            continue
        for cursor in range(index, min(end, len(text))):
            if text[cursor] != "\n":
                result[cursor] = " "
        index = end
    return "".join(result)


def has_inline_body(code: str) -> bool:
    """Recognize compact branches/getters, excluding typed vars and dictionaries."""
    stripped = code.lstrip()
    if not stripped.startswith(":") and not re.match(r"(?:[\w.]+|func\s+\w+)\b", stripped):
        return False
    if re.match(r"(?:(?:static\s+)?var|const|signal|class_name|extends)\b", stripped):
        return False
    depth = 0
    colon = -1
    for index, character in enumerate(stripped):
        if character in "([{":
            depth += 1
        elif character in ")]}":
            depth -= 1
        elif character == ":" and depth == 0:
            colon = index
    return depth == 0 and colon >= 0 and bool(stripped[colon + 1:].strip())


def audit(root: Path) -> dict:
    issues = []
    inventory = []
    references = 0

    def issue(path: Path, line: int, rule: str) -> None:
        issues.append({"path": path.relative_to(root).as_posix(), "line": line, "rule": rule})

    files = sorted(path for directory in SOURCE_DIRS
                   for path in (root / directory).rglob("*")
                   if path.is_file() and path.suffix in SOURCE_SUFFIXES)
    for path in files:
        raw = path.read_bytes()
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            issue(path, 1, "source must be UTF-8")
            continue
        if raw.startswith(b"\xef\xbb\xbf"):
            issue(path, 1, "UTF-8 BOM")
        if b"\r" in raw:
            issue(path, 1, "line endings must be LF")
        if text and not text.endswith("\n"):
            issue(path, len(text.splitlines()), "missing final newline")
        if not SNAKE_CASE.fullmatch(path.stem):
            issue(path, 1, "filename must be snake_case")
        lines = text.splitlines()
        for number, line in enumerate(lines, 1):
            if line.rstrip() != line:
                issue(path, number, "trailing whitespace")
        record = {"path": path.relative_to(root).as_posix(), "lines": len(lines),
                  "functions": 0, "long_lines": sum(len(line) > 100 for line in lines)}
        if path.suffix == ".py":
            try:
                tree = ast.parse(text, filename=str(path))
                record["functions"] = sum(isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
                                          for node in ast.walk(tree))
            except SyntaxError as error:
                issue(path, error.lineno or 1, f"Python syntax: {error.msg}")
        if path.suffix == ".gd":
            code = mask_gd(text)
            depth = 0
            for number, line in enumerate(code.splitlines(), 1):
                indentation = re.match(r"[ \t]*", lines[number - 1]).group()
                if line.strip() and " " in indentation:
                    issue(path, number, "GDScript indentation must use tabs")
                if ";" in line:
                    issue(path, number, "one statement per line")
                if depth == 0 and has_inline_body(line):
                    issue(path, number, "expand inline branch/getter body")
                depth += sum(line.count(character) for character in "([{") \
                    - sum(line.count(character) for character in ")]}")
                declaration = re.match(r"\s*(?:static\s+)?(func|signal|class_name)\s+(\w+)", line)
                if declaration:
                    kind, name = declaration.groups()
                    convention = PASCAL_CASE if kind == "class_name" else SNAKE_CASE
                    if not convention.fullmatch(name):
                        issue(path, number, f"{kind} name does not follow repository convention")
                    record["functions"] += kind == "func"
            for match in re.finditer(r'''\b(?:preload|load)\(\s*["'](res://[^"']+\.gd)["']''', text):
                if code[match.start():match.start() + 4].strip():
                    references += 1
                    if not (root / match.group(1)[6:]).is_file():
                        issue(path, text.count("\n", 0, match.start()) + 1,
                              f"missing script: {match.group(1)}")
        inventory.append(record)
    for directory in ("scenes", "data"):
        for path in sorted((root / directory).rglob("*")):
            if path.suffix not in {".tscn", ".tres"}:
                continue
            for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                for reference in re.findall(r'path="res://([^"\n]+\.gd)"', line):
                    references += 1
                    if not (root / reference).is_file():
                        issue(path, number, f"missing script: res://{reference}")
    return {"files": inventory, "script_references": references, "issues": issues}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--json", type=Path, help="optional inventory/report output")
    args = parser.parse_args()
    report = audit(args.root.resolve())
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    for finding in report["issues"]:
        print("{path}:{line}: {rule}".format(**finding))
    print(f"Script audit: {len(report['files'])} files, "
          f"{sum(item['lines'] for item in report['files'])} lines, "
          f"{report['script_references']} script references, {len(report['issues'])} issues")
    print("Largest files (size is informational, not a failure):")
    for item in sorted(report["files"], key=lambda entry: entry["lines"], reverse=True)[:5]:
        print(f"  {item['path']}: {item['lines']} lines / {item['functions']} functions")
    return 1 if report["issues"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
