#!/usr/bin/env python3
"""Manage standalone GitHub config repositories tracked in github_repos.txt."""
import os
import re
import subprocess
import sys

# Shared parent directories that should receive <repo_name> as a subdirectory
# rather than being cloned directly over.
CONTAINER_DIRS = {"", ".config", ".local", ".local/share"}

MANIFEST_HEADER = """# Standalone GitHub config repositories
# Stored in <BACKUP_ROOT>/github_repos.txt so it syncs with your backup folder.
# Managed via `dfm repos` (or edit manually).
# Format: <path_relative_to_HOME> <git_repo_url>
# Examples:
#   .config/nvim https://github.com/username/nvim
#   .vim         git@github.com:username/vim.git
"""


class Style:
    """Minimal ANSI color helper respecting NO_COLOR, FORCE_COLOR, and TTY."""

    def __init__(self):
        if os.environ.get("NO_COLOR"):
            self.enabled = False
        elif os.environ.get("FORCE_COLOR") not in (None, "", "0"):
            self.enabled = True
        else:
            self.enabled = sys.stdout.isatty()

    def wrap(self, code, text):
        if not self.enabled:
            return text
        return f"\033[{code}m{text}\033[0m"

    def green(self, text):
        return self.wrap("32", text)

    def bold_green(self, text):
        return self.wrap("1;32", text)

    def cyan(self, text):
        return self.wrap("36", text)

    def yellow(self, text):
        return self.wrap("33", text)

    def bold_yellow(self, text):
        return self.wrap("1;33", text)

    def red(self, text):
        return self.wrap("31", text)

    def bold_red(self, text):
        return self.wrap("1;31", text)

    def bold(self, text):
        return self.wrap("1", text)

    def dim(self, text):
        return self.wrap("2", text)


S = Style()


def load_env():
    home = os.path.realpath(os.path.expanduser(os.environ.get("HOME", "~")))
    manifest = os.environ.get("GITHUB_MANIFEST", "")
    backup_dir = os.environ.get("BACKUP_DIR", "")
    backup_root = os.environ.get("BACKUP_ROOT", "")
    if not manifest:
        if backup_root:
            manifest = os.path.join(backup_root, "github_repos.txt")
        else:
            manifest = os.path.join(home, ".local", "share", "dfm-data", "github_repos.txt")
    return home, manifest, backup_dir


def is_git_url(value):
    if not value:
        return False
    lower = value.lower()
    if lower.startswith(("https://", "http://", "ssh://", "git://", "file://", "git@")):
        return True
    # SCP-style SSH URL: user@host:org/repo
    if re.match(r"^[^/\s@]+@[^/\s:]+:.+", value):
        return True
    if lower.endswith(".git") and not os.path.exists(os.path.expanduser(value)):
        return True
    return False


def derive_repo_name(url):
    cleaned = url.strip().rstrip("/")
    # Handle SCP-style git@host:user/repo.git
    if ":" in cleaned and "://" not in cleaned:
        cleaned = cleaned.split(":", 1)[1]
    name = cleaned.rsplit("/", 1)[-1]
    if name.endswith(".git"):
        name = name[:-4]
    name = name.strip()
    if not name or name in (".", ".."):
        return ""
    return name


def strip_dot_slash(path):
    while path.startswith("./"):
        path = path[2:]
    return path


def normalize_url_for_compare(url):
    u = url.strip().rstrip("/")
    if u.endswith(".git"):
        u = u[:-4]
    # Convert git@github.com:user/repo -> github.com/user/repo for loose equivalence checks
    m = re.match(r"^[^@]+@([^:]+):(.+)$", u)
    if m:
        return f"{m.group(1).lower()}/{m.group(2)}"
    u = re.sub(r"^(https?|ssh|git)://", "", u, flags=re.IGNORECASE)
    return u


def normalize_rel_path(raw_path, home, repo_name="", allow_container_append=False):
    """Normalize a user-provided path into a clean path relative to HOME.

    Accepts:
      - relative paths under HOME: `.config/nvim`, `.vim`, `scripts/mytool`
      - tilde paths: `~/.config/nvim`, `~/.vim`, `~/`
      - absolute paths inside HOME: `/Users/me/.config/nvim`

    When `allow_container_append` is True and `repo_name` is set:
      - Passing `~` / `~/` resolves to `<repo_name>` (i.e. `~/<repo_name>`)
      - Passing `~/.config` / `.config` / `~/.local/share` resolves to
        `<container>/<repo_name>`
      - Passing an existing non-git directory with a trailing `/` (e.g. `~/dev/`)
        resolves to `<dir>/<repo_name>`
    """
    if raw_path is None:
        return None, "Target path cannot be empty."
    raw = raw_path.strip()
    if not raw:
        return None, "Target path cannot be empty."
    if "\n" in raw or "\r" in raw:
        return None, "Target path cannot contain newlines."

    had_trailing_slash = raw.endswith("/")

    if raw == "~" or raw == "~/":
        abs_path = home
    elif raw.startswith("~/"):
        abs_path = os.path.normpath(os.path.join(home, raw[2:]))
    elif os.path.isabs(raw):
        # Resolve symlinks on existing parent so macOS /var -> /private/var matches HOME
        abs_path = os.path.normpath(raw)
        if not (abs_path == home or abs_path.startswith(home + os.sep)):
            abs_path = os.path.realpath(abs_path)
    else:
        stripped = strip_dot_slash(raw)
        abs_path = os.path.normpath(os.path.join(home, stripped))

    home_norm = os.path.normpath(home)
    if abs_path == home_norm:
        rel = ""
    elif abs_path.startswith(home_norm + os.sep):
        rel = os.path.relpath(abs_path, home_norm).replace(os.sep, "/")
    else:
        return None, f"Target path must be inside HOME ({home_norm}): {raw_path}"

    if allow_container_append and repo_name:
        if rel in CONTAINER_DIRS:
            rel = f"{rel}/{repo_name}" if rel else repo_name
        elif had_trailing_slash and os.path.basename(rel) != repo_name:
            candidate = os.path.join(home_norm, rel)
            if os.path.isdir(candidate) and not os.path.exists(os.path.join(candidate, ".git")):
                rel = f"{rel}/{repo_name}"

    rel = rel.strip("/")
    if not rel or rel in (".", "..") or rel.startswith("../"):
        return None, "Target path must point to a subdirectory inside HOME (not HOME itself)."
    if any(part == ".." for part in rel.split("/")):
        return None, f"Invalid path traversal in target path: {raw_path}"
    if any(ch.isspace() for ch in rel):
        return None, f"Target path cannot contain whitespace (manifest format limitation): {rel}"

    return rel, None


def read_manifest(manifest_path):
    """Return list of (rel_path, url) tuples from github_repos.txt."""
    entries = []
    if not os.path.isfile(manifest_path):
        return entries
    with open(manifest_path, "r", encoding="utf-8") as f:
        for line in f:
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            parts = s.split(None, 1)
            if len(parts) < 2:
                continue
            rel = parts[0].strip("/")
            url = parts[1].strip()
            if rel and url:
                entries.append((rel, url))
    return entries


def ensure_manifest_file(manifest_path):
    parent = os.path.dirname(manifest_path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    if not os.path.isfile(manifest_path):
        with open(manifest_path, "w", encoding="utf-8") as f:
            f.write(MANIFEST_HEADER)


def append_manifest_entry(manifest_path, rel_path, url):
    ensure_manifest_file(manifest_path)
    needs_newline = False
    if os.path.getsize(manifest_path) > 0:
        with open(manifest_path, "rb") as f:
            f.seek(-1, os.SEEK_END)
            needs_newline = f.read(1) != b"\n"
    with open(manifest_path, "a", encoding="utf-8") as f:
        if needs_newline:
            f.write("\n")
        f.write(f"{rel_path} {url}\n")


def remove_manifest_entry(manifest_path, rel_to_remove):
    if not os.path.isfile(manifest_path):
        return False
    with open(manifest_path, "r", encoding="utf-8") as f:
        lines = f.readlines()

    new_lines = []
    removed = False
    for line in lines:
        s = line.strip()
        if s and not s.startswith("#"):
            parts = s.split(None, 1)
            if parts and parts[0].strip("/") == rel_to_remove:
                removed = True
                continue
        new_lines.append(line)

    if removed:
        with open(manifest_path, "w", encoding="utf-8") as f:
            f.writelines(new_lines)
    return removed


def git_origin_url(repo_dir):
    res = subprocess.run(
        ["git", "-C", repo_dir, "remote", "get-url", "origin"],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        return None
    return res.stdout.strip() or None


def prompt_target_path(repo_name, home):
    """Prompt the user where to clone `repo_name` (defaults to ~/.config/<repo>)."""
    if repo_name.startswith("."):
        plain = repo_name.lstrip(".")
        choices = [repo_name]
        if plain:
            choices.append(f".config/{plain}")
    else:
        choices = [
            f".config/{repo_name}",
            f".{repo_name}",
            repo_name,
        ]

    default_rel = choices[0]
    if not sys.stdin.isatty():
        return default_rel

    print(f"Where should '{S.bold(repo_name)}' be cloned?")
    for idx, ch in enumerate(choices, 1):
        tag = f" {S.dim('(default)')}" if idx == 1 else ""
        print(f"  [{idx}] ~/{ch}{tag}")
    print(f"  {S.dim('Or enter a custom path (e.g. ~/.config, ~/, ~/.local/share/..., ~/tools/...)')}")

    while True:
        try:
            ans = input(f"Target [1]: ").strip()
        except (EOFError, KeyboardInterrupt):
            print("")
            return None

        if ans == "":
            return default_rel
        if ans.isdigit():
            idx = int(ans)
            if 1 <= idx <= len(choices):
                return choices[idx - 1]
            print(S.red(f"Invalid option '{ans}'. Enter 1-{len(choices)} or a path."))
            continue

        rel, err = normalize_rel_path(ans, home, repo_name=repo_name, allow_container_append=True)
        if err:
            print(S.red(f"Error: {err}"))
            continue
        return rel


def check_dotfiles_conflict(rel_path, backup_dir):
    if not backup_dir:
        return False
    return os.path.lexists(os.path.join(backup_dir, rel_path))


def cmd_add(args, home, manifest_path, backup_dir):
    if not args or len(args) > 2:
        print("Usage: dfm repos add <git_url> [target_path]", file=sys.stderr)
        print("       dfm repos add <local_git_dir>", file=sys.stderr)
        return 1

    src = args[0]
    explicit_target = args[1] if len(args) == 2 else None

    if is_git_url(src):
        return add_from_url(src, explicit_target, home, manifest_path, backup_dir)

    # Otherwise treat as an existing local directory to adopt
    if explicit_target is not None:
        print("Error: unexpected second argument when adding a local directory.", file=sys.stderr)
        return 1
    return add_from_local(src, home, manifest_path, backup_dir)


def add_from_url(url, explicit_target, home, manifest_path, backup_dir):
    repo_name = derive_repo_name(url)
    if not repo_name:
        print(f"Error: could not determine repository name from URL: {url}", file=sys.stderr)
        return 1

    if explicit_target is not None:
        rel_path, err = normalize_rel_path(
            explicit_target,
            home,
            repo_name=repo_name,
            allow_container_append=True,
        )
        if err:
            print(f"Error: {err}", file=sys.stderr)
            return 1
    else:
        rel_path = prompt_target_path(repo_name, home)
        if not rel_path:
            print("Cancelled.")
            return 1

    target = os.path.join(home, rel_path)
    entries = read_manifest(manifest_path)

    # Check if already in manifest
    for existing_rel, existing_url in entries:
        if existing_rel == rel_path:
            if normalize_url_for_compare(existing_url) != normalize_url_for_compare(url):
                print(
                    f"Error: ~/{rel_path} is already tracked with a different URL ({existing_url}).",
                    file=sys.stderr,
                )
                print(f"Run `dfm repos rm {rel_path}` first to replace it.", file=sys.stderr)
                return 1
            if os.path.exists(os.path.join(target, ".git")):
                print(f"{S.green('Already tracked & cloned:')} ~/{rel_path} ({existing_url})")
                return 0
            if os.path.exists(target) or os.path.islink(target):
                print(f"Error: ~/{rel_path} exists and is not a git repo.", file=sys.stderr)
                return 1
            print(f"Cloning {url} -> ~/{rel_path}")
            os.makedirs(os.path.dirname(target), exist_ok=True)
            rc = subprocess.run(["git", "clone", url, target]).returncode
            if rc != 0:
                print(f"Error: git clone failed for {url}", file=sys.stderr)
                return rc
            print(f"{S.bold_green('Cloned:')} ~/{rel_path} (already in github_repos.txt)")
            return 0

    # Check conflict with Stow dotfiles backup
    if check_dotfiles_conflict(rel_path, backup_dir):
        print(
            f"Error: ~/{rel_path} is already backed up as a dotfile in {backup_dir}/{rel_path}.",
            file=sys.stderr,
        )
        print("Remove it from `dfm tree` first before tracking it as a standalone repo.", file=sys.stderr)
        return 1

    # Check existing path on disk
    if os.path.exists(os.path.join(target, ".git")):
        existing_origin = git_origin_url(target)
        if existing_origin and normalize_url_for_compare(existing_origin) != normalize_url_for_compare(url):
            print(
                f"Error: ~/{rel_path} is already a git repo pointing to {existing_origin}.",
                file=sys.stderr,
            )
            return 1
        append_manifest_entry(manifest_path, rel_path, url)
        print(f"{S.bold_green('Tracked existing repo:')} ~/{rel_path} -> {url}")
        print(f"Saved to {manifest_path}")
        return 0
    elif os.path.lexists(target):
        print(f"Error: ~/{rel_path} already exists and is not a git repository.", file=sys.stderr)
        return 1

    # Clone first; only write manifest if clone succeeds
    print(f"Cloning {url} -> ~/{rel_path}")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    rc = subprocess.run(["git", "clone", url, target]).returncode
    if rc != 0:
        print(f"Error: git clone failed; not added to {manifest_path}.", file=sys.stderr)
        return rc

    append_manifest_entry(manifest_path, rel_path, url)
    print(f"{S.bold_green('Added:')} ~/{rel_path} -> {url}")
    print(f"Saved to {manifest_path}")
    return 0


def add_from_local(local_arg, home, manifest_path, backup_dir):
    # Support passing relative-to-HOME (e.g. `.config/nvim`) or relative-to-CWD (e.g. `./nvim`)
    expanded = os.path.expanduser(local_arg)
    if os.path.exists(expanded):
        candidate = os.path.realpath(expanded)
    else:
        candidate = os.path.normpath(os.path.join(home, strip_dot_slash(local_arg)))

    if not os.path.isdir(candidate):
        print(f"Error: '{local_arg}' is neither a git URL nor an existing directory.", file=sys.stderr)
        return 1

    if not os.path.exists(os.path.join(candidate, ".git")):
        print(f"Error: '{local_arg}' is not a git repository (no .git found).", file=sys.stderr)
        return 1

    rel_path, err = normalize_rel_path(candidate, home)
    if err:
        print(f"Error: {err}", file=sys.stderr)
        return 1

    origin = git_origin_url(candidate)
    if not origin:
        print(f"Error: ~/{rel_path} has no 'origin' git remote configured.", file=sys.stderr)
        print(f"Add one first: git -C ~/{rel_path} remote add origin <url>", file=sys.stderr)
        return 1

    if check_dotfiles_conflict(rel_path, backup_dir):
        print(
            f"Error: ~/{rel_path} is already backed up as a dotfile in {backup_dir}/{rel_path}.",
            file=sys.stderr,
        )
        print("Remove it from `dfm tree` first before tracking it as a standalone repo.", file=sys.stderr)
        return 1

    entries = read_manifest(manifest_path)
    for existing_rel, existing_url in entries:
        if existing_rel == rel_path:
            if normalize_url_for_compare(existing_url) == normalize_url_for_compare(origin):
                print(f"{S.green('Already tracked:')} ~/{rel_path} -> {existing_url}")
                return 0
            print(
                f"Error: ~/{rel_path} is already tracked with a different URL ({existing_url}).",
                file=sys.stderr,
            )
            return 1

    append_manifest_entry(manifest_path, rel_path, origin)
    print(f"{S.bold_green('Tracked local repo:')} ~/{rel_path} -> {origin}")
    print(f"Saved to {manifest_path}")
    return 0


def repo_git_status(target):
    """Return (state_code, label) for a local repo directory."""
    if not os.path.lexists(target):
        return ("missing", "missing")
    if not os.path.exists(os.path.join(target, ".git")):
        return ("not_git", "not a git repo")

    details = []
    porcelain = subprocess.run(
        ["git", "-C", target, "status", "--porcelain"],
        capture_output=True,
        text=True,
    )
    if porcelain.returncode == 0 and porcelain.stdout.strip():
        changed = len([ln for ln in porcelain.stdout.splitlines() if ln.strip()])
        details.append(f"{changed} dirty")

    ahead_behind = subprocess.run(
        ["git", "-C", target, "rev-list", "--left-right", "--count", "HEAD...@{upstream}"],
        capture_output=True,
        text=True,
    )
    if ahead_behind.returncode == 0 and ahead_behind.stdout.strip():
        parts = ahead_behind.stdout.strip().split()
        if len(parts) == 2:
            ahead, behind = int(parts[0]), int(parts[1])
            if ahead:
                details.append(f"ahead {ahead}")
            if behind:
                details.append(f"behind {behind}")

    if details:
        return ("dirty", ", ".join(details))
    return ("ok", "OK")


def format_state(code, label):
    if code == "ok":
        return S.green(f"[{label}]")
    if code in ("missing", "not_git"):
        return S.red(f"[{label}]")
    return S.yellow(f"[{label}]")


def cmd_list(args, home, manifest_path):
    compact = "--compact" in args
    entries = read_manifest(manifest_path)

    if not entries:
        if compact:
            print("  (none configured)")
        else:
            print(f"No standalone repos tracked in {manifest_path}.")
            print("Add one with: dfm repos <git_url> [target_path]")
        return 0

    max_rel = max(len(f"~/{r}") for r, _ in entries)
    for rel, url in entries:
        target = os.path.join(home, rel)
        code, label = repo_git_status(target)
        badge = format_state(code, label)
        path_col = f"~/{rel}".ljust(max_rel)
        if compact:
            print(f"  {path_col}  {badge}  {S.dim(url)}")
        else:
            print(f"  {S.cyan(path_col)}  {badge}  {url}")
    return 0


def cmd_rm(args, home, manifest_path):
    if len(args) != 1:
        print("Usage: dfm repos rm <path|name|url>", file=sys.stderr)
        return 1

    query = args[0].strip()
    entries = read_manifest(manifest_path)
    if not entries:
        print(f"No repos tracked in {manifest_path}.", file=sys.stderr)
        return 1

    norm_rel, _ = normalize_rel_path(query, home)
    norm_url = normalize_url_for_compare(query)

    # Exact match by rel_path or URL first
    matches = [
        (rel, url)
        for rel, url in entries
        if (norm_rel and rel == norm_rel)
        or rel == query.strip("/")
        or normalize_url_for_compare(url) == norm_url
    ]

    # Fallback: match by basename (e.g. `nvim` -> `.config/nvim`)
    if not matches:
        q_base = query.strip("/")
        matches = [
            (rel, url)
            for rel, url in entries
            if os.path.basename(rel) == q_base or derive_repo_name(url) == q_base
        ]

    if not matches:
        print(f"Error: no tracked repo matching '{query}'.", file=sys.stderr)
        return 1
    if len(matches) > 1:
        print(f"Error: '{query}' matches multiple repos; please specify the path:", file=sys.stderr)
        for rel, url in matches:
            print(f"  ~/{rel}  ({url})", file=sys.stderr)
        return 1

    rel, url = matches[0]
    remove_manifest_entry(manifest_path, rel)
    print(f"{S.bold_yellow('Untracked:')} ~/{rel} ({url})")
    print(f"Local directory ~/{rel} was kept untouched.")
    return 0


def cmd_sync(home, manifest_path):
    if not os.path.isfile(manifest_path):
        print(f"Warning: GITHUB_MANIFEST not found ({manifest_path}); skipping repos.", file=sys.stderr)
        return 0

    entries = read_manifest(manifest_path)
    if not entries:
        print(f"No standalone repos configured in {manifest_path}.")
        print("Add one with: dfm repos <git_url> [target_path]")
        return 0

    failed = 0
    for rel, url in entries:
        target = os.path.join(home, rel)
        if os.path.exists(os.path.join(target, ".git")):
            print(f"Updating ~/{rel}...")
            res = subprocess.run(["git", "-C", target, "pull", "--ff-only"])
            if res.returncode != 0:
                print(
                    f"{S.yellow('Warning:')} skipped pull for ~/{rel} (dirty or diverged)",
                    file=sys.stderr,
                )
        elif os.path.lexists(target):
            print(
                f"{S.yellow('Warning:')} ~/{rel} exists and is not a git repo; skipping.",
                file=sys.stderr,
            )
        else:
            print(f"Cloning {url} -> ~/{rel}")
            os.makedirs(os.path.dirname(target), exist_ok=True)
            res = subprocess.run(["git", "clone", url, target])
            if res.returncode != 0:
                print(f"{S.red('Error:')} failed to clone {url}", file=sys.stderr)
                failed = 1
    return failed


def usage():
    print(
        """Usage: dfm repos [command] [args]

Commands:
  (no args) | sync             Clone missing repos and fast-forward pull existing ones
  add <url> [target_path]      Clone a repo and track it in github_repos.txt
                               (prompts for ~/.config/<name>, ~/.<name>, ~/<name>, or custom path)
  add <local_git_dir>          Track an existing local git repo by its 'origin' URL
  <url> [target_path]          Shorthand for `dfm repos add <url> [target_path]`
  <local_git_dir>              Shorthand for `dfm repos add <local_git_dir>`
  list | ls | status           Show tracked repos and local git status
  rm | remove <path|name|url>  Untrack a repo from github_repos.txt (keeps local files)
  snapshot                     Mirror tracked repos (excluding .git) to SNAPSHOTS_DIR"""
    )


def main():
    home, manifest_path, backup_dir = load_env()
    args = sys.argv[1:]

    if not args:
        return cmd_sync(home, manifest_path)

    sub = args[0]
    rest = args[1:]

    if sub in ("-h", "--help", "help"):
        usage()
        return 0
    if sub in ("sync", "pull", "update"):
        return cmd_sync(home, manifest_path)
    if sub in ("list", "ls", "status"):
        return cmd_list(rest, home, manifest_path)
    if sub == "add":
        return cmd_add(rest, home, manifest_path, backup_dir)
    if sub in ("rm", "remove", "delete", "del"):
        return cmd_rm(rest, home, manifest_path)

    # Shorthand: `dfm repos <url> [target_path]` or `dfm repos <local_git_dir>`
    expanded = os.path.expanduser(sub)
    home_candidate = os.path.join(home, strip_dot_slash(sub))
    if is_git_url(sub) or os.path.isdir(expanded) or os.path.isdir(home_candidate):
        return cmd_add(args, home, manifest_path, backup_dir)

    print(f"Unknown repos command or path: {sub}", file=sys.stderr)
    usage()
    return 1


if __name__ == "__main__":
    sys.exit(main())
