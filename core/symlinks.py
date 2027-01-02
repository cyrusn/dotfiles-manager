#!/usr/bin/env python3
"""Manage, restore, and interactively fix symlinks belonging to dfm's backup."""
import argparse
from datetime import datetime
import difflib
import filecmp
import os
import sys

SKIP_ROOT_NAMES = {".DS_Store", ".git"}
SKIP_ANY_NAMES = {".DS_Store"}
# Shared parent directories that should remain real directories (never folded into a single symlink)
SHARED_DIRS = {".config", ".ssh", ".local", ".local/bin", ".local/share"}
EXCLUDED_HOME_DOTS = {
    ".", "..", ".DS_Store", ".Trash", ".git", ".dropbox",
    ".CFUserTextEncoding", ".localized",
}
EXCLUDED_CONFIG_DIRS = {".git", ".DS_Store", "cache", "Cache", "Caches"}
MAX_CMP_BYTES = 5 * 1024 * 1024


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


def pretty_path(path, home):
    if not path:
        return ""
    if path == home:
        return "~"
    prefix = home.rstrip(os.sep) + os.sep
    if path.startswith(prefix):
        return "~/" + path[len(prefix):]
    return path


def fmt_size(num):
    val = float(num)
    for unit in ("B", "K", "M", "G", "T"):
        if val < 1024 or unit == "T":
            return f"{int(val)}B" if unit == "B" else f"{val:.1f}{unit}"
        val /= 1024.0
    return f"{int(val)}B"


def fmt_mtime(ts):
    return datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M")


def describe_target(path):
    if not path or not os.path.exists(path):
        return "(missing)"
    try:
        st = os.stat(path)
    except OSError:
        return "(unreadable)"
    mtime = fmt_mtime(st.st_mtime)
    if os.path.isdir(path):
        try:
            count = sum(1 for n in os.listdir(path) if n not in SKIP_ANY_NAMES)
        except OSError:
            count = 0
        noun = "item" if count == 1 else "items"
        return f"(dir, {count} {noun}, {mtime})"
    return f"(file, {fmt_size(st.st_size)}, {mtime})"


def dir_diff_lists(cur_dir, bkp_dir, max_entries=200):
    only_cur = []
    only_bkp = []
    modified = []

    def walk_cmp(dcmp, prefix=""):
        if len(only_cur) + len(only_bkp) + len(modified) >= max_entries:
            return
        for name in sorted(dcmp.left_only):
            if name in SKIP_ROOT_NAMES:
                continue
            only_cur.append(f"{prefix}{name}")
        for name in sorted(dcmp.right_only):
            if name in SKIP_ROOT_NAMES:
                continue
            only_bkp.append(f"{prefix}{name}")
        for name in sorted(dcmp.diff_files + dcmp.funny_files):
            if name in SKIP_ROOT_NAMES:
                continue
            modified.append(f"{prefix}{name}")
        for sub_name, sub_dcmp in sorted(dcmp.subdirs.items()):
            if sub_name in SKIP_ROOT_NAMES:
                continue
            walk_cmp(sub_dcmp, f"{prefix}{sub_name}/")

    dcmp = filecmp.dircmp(cur_dir, bkp_dir, ignore=[".DS_Store", ".git"])
    walk_cmp(dcmp)
    return only_cur, only_bkp, modified


def compare_paths(current_path, backup_path):
    """Return (status_code, human_summary) comparing current_path vs backup_path."""
    if not current_path or not os.path.exists(current_path):
        return ("dead", "Dead symlink -> can relink to backup")
    if not backup_path or not os.path.exists(backup_path):
        return ("missing_backup", "Backup target missing")

    cur_is_dir = os.path.isdir(current_path)
    bkp_is_dir = os.path.isdir(backup_path)
    if cur_is_dir != bkp_is_dir:
        return ("type_mismatch", "TYPE MISMATCH (file vs directory)")

    if cur_is_dir:
        only_cur, only_bkp, modified = dir_diff_lists(current_path, backup_path)
        total = len(only_cur) + len(only_bkp) + len(modified)
        if total == 0:
            return ("identical", "IDENTICAL directory")
        return ("differs", f"DIFFERS ({total} item(s) differ)")

    try:
        cur_st = os.stat(current_path)
        bkp_st = os.stat(backup_path)
        if cur_st.st_size == bkp_st.st_size and cur_st.st_size <= MAX_CMP_BYTES:
            if filecmp.cmp(current_path, backup_path, shallow=False):
                return ("identical", "IDENTICAL content")
        if bkp_st.st_mtime > cur_st.st_mtime + 1:
            return ("differs", "DIFFERS (Backup is newer)")
        if cur_st.st_mtime > bkp_st.st_mtime + 1:
            return ("differs", "DIFFERS (Current is newer)")
        return ("differs", "DIFFERS")
    except OSError:
        return ("differs", "DIFFERS (unable to compare)")


def format_status_text(code, text):
    if code == "identical":
        return S.bold_green(text)
    if code in ("dead", "type_mismatch", "missing_backup"):
        return S.bold_red(text)
    return S.bold_yellow(text)


def is_binary_file(path):
    try:
        with open(path, "rb") as f:
            chunk = f.read(8192)
        return b"\x00" in chunk
    except OSError:
        return False


def show_diff(current_path, backup_path, home, max_lines=80):
    """Print an inline colored diff between current_path and backup_path."""
    print("")
    if not os.path.exists(current_path):
        print(f"  {S.red('Current target does not exist (dead symlink).')}")
        print("")
        return

    cur_is_dir = os.path.isdir(current_path)
    bkp_is_dir = os.path.isdir(backup_path)
    if cur_is_dir != bkp_is_dir:
        print(f"  {S.bold_red('Cannot diff: one side is a file and the other is a directory.')}")
        print("")
        return

    if cur_is_dir:
        only_cur, only_bkp, modified = dir_diff_lists(current_path, backup_path)
        if not only_cur and not only_bkp and not modified:
            print(f"  {S.green('Directories are identical.')}")
        else:
            print(f"  {S.bold('Directory diff (Current vs Backup):')}")
            shown = 0
            for rel in only_cur:
                if shown >= max_lines:
                    break
                print(f"    {S.red('- only in current: ' + rel)}")
                shown += 1
            for rel in only_bkp:
                if shown >= max_lines:
                    break
                print(f"    {S.green('+ only in backup:  ' + rel)}")
                shown += 1
            for rel in modified:
                if shown >= max_lines:
                    break
                print(f"    {S.yellow('~ modified:        ' + rel)}")
                shown += 1
            total = len(only_cur) + len(only_bkp) + len(modified)
            if total > shown:
                print(f"    {S.dim(f'... ({total - shown} more difference(s) omitted)')}")
        print("")
        return

    if is_binary_file(current_path) or is_binary_file(backup_path):
        if filecmp.cmp(current_path, backup_path, shallow=False):
            print(f"  {S.green('Binary files are identical.')}")
        else:
            print(f"  {S.yellow('Binary files differ:')} current {describe_target(current_path)} vs backup {describe_target(backup_path)}")
        print("")
        return

    try:
        with open(current_path, "r", encoding="utf-8", errors="replace") as f:
            cur_lines = f.readlines()
        with open(backup_path, "r", encoding="utf-8", errors="replace") as f:
            bkp_lines = f.readlines()
    except OSError as exc:
        print(f"  {S.red(f'Unable to read files for diff: {exc}')}")
        print("")
        return

    diff_lines = list(
        difflib.unified_diff(
            cur_lines,
            bkp_lines,
            fromfile=f"current: {pretty_path(current_path, home)}",
            tofile=f"backup:  {pretty_path(backup_path, home)}",
            n=3,
        )
    )
    if not diff_lines:
        print(f"  {S.green('Files are identical (no differences).')}")
        print("")
        return

    for idx, line in enumerate(diff_lines):
        if idx >= max_lines:
            remaining = len(diff_lines) - idx
            print(f"  {S.dim(f'... ({remaining} more diff line(s) omitted)')}")
            break
        clean = line.rstrip("\n")
        if clean.startswith("---") or clean.startswith("+++"):
            print(f"  {S.bold(clean)}")
        elif clean.startswith("@@"):
            print(f"  {S.cyan(clean)}")
        elif clean.startswith("+"):
            print(f"  {S.green(clean)}")
        elif clean.startswith("-"):
            print(f"  {S.red(clean)}")
        else:
            print(f"  {S.dim(clean)}")
    print("")


def is_within_lexical(abs_path, root):
    if not root:
        return False
    norm_root = os.path.normpath(root)
    norm_path = os.path.normpath(abs_path)
    if norm_root == os.sep:
        return norm_path.startswith(os.sep)
    return norm_path == norm_root or norm_path.startswith(norm_root + os.sep)


def is_within_path(abs_target, root):
    if not root:
        return False
    if is_within_lexical(abs_target, root):
        return True
    real_root = os.path.realpath(root)
    if is_within_lexical(abs_target, real_root):
        return True
    parent = os.path.dirname(abs_target)
    if os.path.exists(parent):
        resolved = os.path.join(os.path.realpath(parent), os.path.basename(abs_target))
        if is_within_lexical(resolved, real_root):
            return True
    return False


def link_abs_target(link_path, raw_target):
    if os.path.isabs(raw_target):
        return os.path.normpath(raw_target)
    return os.path.normpath(os.path.join(os.path.dirname(link_path), raw_target))


def should_skip_backup_entry(name, rel_dir):
    if not rel_dir and name in SKIP_ROOT_NAMES:
        return True
    return name in SKIP_ANY_NAMES


def scan_symlinks(home, backup_dir, old_backup_dir=None):
    """Return issues strictly for items in BACKUP_DIR (or dead links pointing into backup)."""
    issues = []
    seen_links = set()

    def walk_backup(rel_dir=""):
        df_dir = os.path.join(backup_dir, rel_dir) if rel_dir else backup_dir
        if not os.path.isdir(df_dir):
            return
        try:
            entries = sorted(os.listdir(df_dir))
        except OSError:
            return
        for name in entries:
            if should_skip_backup_entry(name, rel_dir):
                continue
            rel = f"{rel_dir}/{name}" if rel_dir else name
            df_path = os.path.join(backup_dir, rel)
            hm_path = os.path.join(home, rel)

            if os.path.islink(hm_path):
                seen_links.add(hm_path)
                raw = os.readlink(hm_path)
                expected_real = os.path.realpath(df_path)
                if not os.path.exists(hm_path):
                    issues.append({
                        "kind": "DEAD_RELINK",
                        "link": hm_path,
                        "rel": rel,
                        "current_raw": raw,
                        "expected": df_path,
                        "action": "remove dead symlink and relink to backup",
                    })
                elif os.path.realpath(hm_path) != expected_real:
                    issues.append({
                        "kind": "WRONG",
                        "link": hm_path,
                        "rel": rel,
                        "current_raw": raw,
                        "expected": df_path,
                        "action": "remove symlink and relink to backup",
                    })
            elif os.path.isdir(hm_path) and os.path.isdir(df_path):
                walk_backup(rel)

    if backup_dir and os.path.isdir(backup_dir):
        walk_backup()

    def inspect_backup_dead_link(hm_path):
        if hm_path in seen_links:
            return
        if os.path.exists(hm_path):
            return
        seen_links.add(hm_path)
        raw = os.readlink(hm_path)
        abs_target = link_abs_target(hm_path, raw)

        points_to_backup = is_within_path(abs_target, backup_dir) or (
            old_backup_dir and is_within_path(abs_target, old_backup_dir)
        )
        if not points_to_backup:
            return

        rel = os.path.relpath(hm_path, home)
        issues.append({
            "kind": "DEAD",
            "link": hm_path,
            "rel": rel,
            "current_raw": raw,
            "expected": None,
            "action": "remove dead backup symlink",
        })

    try:
        for name in sorted(os.listdir(home)):
            if not name.startswith(".") or name in EXCLUDED_HOME_DOTS:
                continue
            hm_path = os.path.join(home, name)
            if os.path.islink(hm_path):
                inspect_backup_dead_link(hm_path)
    except OSError:
        pass

    cfg_dir = os.path.join(home, ".config")
    if os.path.isdir(cfg_dir) and not os.path.islink(cfg_dir):
        try:
            for name in sorted(os.listdir(cfg_dir)):
                if name in EXCLUDED_CONFIG_DIRS:
                    continue
                p1 = os.path.join(cfg_dir, name)
                if os.path.islink(p1):
                    inspect_backup_dead_link(p1)
                elif os.path.isdir(p1):
                    try:
                        for sub in sorted(os.listdir(p1)):
                            if sub in EXCLUDED_CONFIG_DIRS:
                                continue
                            p2 = os.path.join(p1, sub)
                            if os.path.islink(p2):
                                inspect_backup_dead_link(p2)
                    except OSError:
                        pass
        except OSError:
            pass

    return issues


def colored_badge(kind):
    raw_map = {
        "LINKED": ("[LINKED]  ", S.bold_green),
        "RELINKED": ("[RELINKED]", S.bold_green),
        "OK": ("[OK]      ", S.cyan),
        "BACKUP": ("[BACKUP]  ", S.yellow),
        "UNLINKED": ("[UNLINKED]", S.yellow),
        "REMOVED": ("[REMOVED] ", S.yellow),
        "SKIPPED": ("[SKIPPED] ", S.yellow),
        "CONFLICT": ("[CONFLICT]", S.bold_yellow),
        "WRONG": ("[WRONG]       ", S.bold_yellow),
        "DEAD_RELINK": ("[DEAD->RELINK]", S.bold_red),
        "DEAD": ("[DEAD]        ", S.bold_red),
        "ERROR": ("[ERROR]   ", S.bold_red),
    }
    label, fn = raw_map.get(kind, (f"[{kind}]", S.bold))
    return fn(label)


def print_issue_card(item, home, idx=None, total=None):
    prefix = S.dim(f"[{idx}/{total}] ") if idx is not None else ""
    p = S.bold(pretty_path(item["link"], home))
    print(f"  {prefix}{colored_badge(item['kind'])} {p}")

    if item["kind"] == "WRONG":
        cur_real = os.path.realpath(item["link"])
        cur_meta = S.dim(describe_target(cur_real))
        bkp_meta = S.dim(describe_target(item["expected"]))
        print(f"        {S.dim('Current:')} {pretty_path(item['current_raw'], home)}  {cur_meta}")
        print(f"        {S.dim('Backup: ')} {pretty_path(item['expected'], home)}  {bkp_meta}")
        code, status_txt = compare_paths(cur_real, item["expected"])
        print(f"        {S.dim('Status: ')} {format_status_text(code, status_txt)}")
    elif item["kind"] == "DEAD_RELINK":
        bkp_meta = S.dim(describe_target(item["expected"]))
        print(f"        {S.dim('Current:')} {S.red(item['current_raw'] + '  (broken link)')}")
        print(f"        {S.dim('Backup: ')} {pretty_path(item['expected'], home)}  {bkp_meta}")
        print(f"        {S.dim('Status: ')} {S.bold_red('Dead symlink -> can relink to backup')}")
    else:
        print(f"        {S.dim('Target: ')} {S.red(item['current_raw'] + '  (missing)')}")
        print(f"        {S.dim('Action: ')} {item['action']}")


def print_conflict_card(hm_path, df_path, home, idx=None, total=None):
    prefix = S.dim(f"[{idx}/{total}] ") if idx is not None else ""
    p = S.bold(pretty_path(hm_path, home))
    cur_meta = S.dim(describe_target(hm_path))
    bkp_meta = S.dim(describe_target(df_path))
    code, status_txt = compare_paths(hm_path, df_path)
    print(f"  {prefix}{colored_badge('CONFLICT')} {p}")
    print(f"        {S.dim('Current:')} {pretty_path(hm_path, home)}  {cur_meta}")
    print(f"        {S.dim('Backup: ')} {pretty_path(df_path, home)}  {bkp_meta}")
    print(f"        {S.dim('Status: ')} {format_status_text(code, status_txt)}")


def print_issues(issues, home):
    total = len(issues)
    for idx, item in enumerate(issues, 1):
        print_issue_card(item, home, idx=idx, total=total)


def prompt_user(msg):
    try:
        return input(msg).strip().lower()
    except (EOFError, KeyboardInterrupt):
        print("")
        return ""


def unique_backup_name(path):
    candidate = f"{path}.bak"
    idx = 1
    while os.path.lexists(candidate):
        candidate = f"{path}.bak.{idx}"
        idx += 1
    return candidate


def create_symlink(df_path, hm_path):
    os.makedirs(os.path.dirname(hm_path), exist_ok=True)
    os.symlink(df_path, hm_path)


def cmd_status(home, backup_dir, old_backup_dir):
    issues = scan_symlinks(home, backup_dir, old_backup_dir)
    if not issues:
        return 0
    print("")
    print(S.bold_yellow("=== Symlink Issues (Warning) ==="))
    print_issues(issues, home)
    hint = "Run 'dfm fix' to review and fix these symlinks."
    print(f"  {S.dim(hint)}")
    return 0


def cmd_fix(home, backup_dir, old_backup_dir, relink_after, quiet_ok):
    issues = scan_symlinks(home, backup_dir, old_backup_dir)
    if not issues:
        if not quiet_ok:
            print(S.green("No dead or mismatched backup symlinks found."))
        return 0

    print("")
    print(S.bold_yellow(f"Found {len(issues)} backup symlink issue(s):"))
    print_issues(issues, home)

    if not sys.stdin.isatty():
        print(S.dim("Non-interactive shell detected; run 'dfm fix' interactively to review and fix."))
        return 0

    has_diffable = any(item["kind"] == "WRONG" for item in issues)
    mode_hint = "[a]ll / [i]nteractive (with diff) / [N]o" if has_diffable else "[a]ll / [i]nteractive / [N]o"
    choice = prompt_user(f"\n{S.bold('Fix these symlink issues?')} {mode_hint}: ")
    to_apply = []
    if choice in ("a", "all", "y", "yes"):
        to_apply = issues
    elif choice in ("i", "interactive"):
        total = len(issues)
        for idx, item in enumerate(issues, 1):
            p = pretty_path(item["link"], home)
            can_diff = item["kind"] == "WRONG" and item["expected"] and os.path.exists(item["link"])
            verb = "Relink" if item["kind"] in ("WRONG", "DEAD_RELINK") else "Remove dead"
            opts = "[y]es / [n]o / [d]iff / [q]uit [N]" if can_diff else "[y]es / [n]o / [q]uit [N]"
            quit_all = False
            while True:
                ans = prompt_user(f"  {S.dim(f'[{idx}/{total}]')} {verb} {S.bold(p)}? {opts}: ")
                if can_diff and ans in ("d", "diff"):
                    show_diff(os.path.realpath(item["link"]), item["expected"], home)
                    continue
                if ans in ("y", "yes"):
                    to_apply.append(item)
                elif ans in ("q", "quit"):
                    quit_all = True
                break
            if quit_all:
                print(S.dim("Stopped reviewing remaining symlinks."))
                break
    else:
        print(S.dim("Skipped symlink fixes."))
        return 0

    fixed_count = 0
    for item in to_apply:
        p = pretty_path(item["link"], home)
        try:
            os.unlink(item["link"])
            fixed_count += 1
            if item["kind"] in ("WRONG", "DEAD_RELINK") and relink_after and item["expected"]:
                create_symlink(item["expected"], item["link"])
                print(f"{colored_badge('RELINKED')} {p} {S.dim('->')} {pretty_path(item['expected'], home)}")
            elif item["kind"] in ("WRONG", "DEAD_RELINK"):
                print(f"{colored_badge('REMOVED')} {p} {S.dim('(queued for relink)')}")
            else:
                print(f"{colored_badge('REMOVED')} {p} {S.dim('(dead backup symlink)')}")
        except OSError as exc:
            print(f"{colored_badge('ERROR')} {p}: {exc}", file=sys.stderr)

    if fixed_count > 0:
        print(S.green(f"Fixed {fixed_count} symlink(s)."))
    return 0


def backup_root_has_direct_dotfiles(backup_root, backup_dir):
    if not backup_root or not os.path.isdir(backup_root):
        return False
    try:
        for name in os.listdir(backup_root):
            if name in SKIP_ROOT_NAMES or name == "dotfiles":
                continue
            if name.startswith("."):
                return True
    except OSError:
        pass
    return False


def cmd_restore(home, backup_dir, quiet_ok):
    """Restore all dotfiles symlinks from BACKUP_DIR into HOME with colored logging."""
    if not backup_dir or not os.path.isdir(backup_dir):
        print(S.yellow(f"Backup directory does not exist: {pretty_path(backup_dir, home)}"))
        return 0

    # First check and interactively fix any dead/wrong backup symlinks
    cmd_fix(home, backup_dir, old_backup_dir=None, relink_after=False, quiet_ok=True)

    linked = 0
    already_ok = 0
    conflicts = []
    skipped = 0
    interactive = sys.stdin.isatty()

    def walk_restore(rel_dir=""):
        nonlocal linked, already_ok, skipped
        df_dir = os.path.join(backup_dir, rel_dir) if rel_dir else backup_dir
        try:
            entries = sorted(os.listdir(df_dir))
        except OSError as exc:
            print(f"{colored_badge('ERROR')} cannot read {df_dir}: {exc}", file=sys.stderr)
            return

        for name in entries:
            if should_skip_backup_entry(name, rel_dir):
                continue
            rel = f"{rel_dir}/{name}" if rel_dir else name
            df_path = os.path.join(backup_dir, rel)
            hm_path = os.path.join(home, rel)
            pretty_hm = pretty_path(hm_path, home)
            pretty_df = pretty_path(df_path, home)

            df_is_dir = os.path.isdir(df_path) and not os.path.islink(df_path)

            # Keep shared directories (.config, .ssh, .local, ...) as real directories
            if df_is_dir and rel in SHARED_DIRS:
                if os.path.islink(hm_path):
                    if os.path.exists(hm_path) and os.path.realpath(hm_path) == os.path.realpath(df_path):
                        already_ok += 1
                        if not quiet_ok:
                            print(f"{colored_badge('OK')} {pretty_hm}")
                        continue
                    skipped += 1
                    print(f"{colored_badge('SKIPPED')} {pretty_hm} {S.dim(f'(symlink points elsewhere: {os.readlink(hm_path)})')}")
                    continue
                if os.path.exists(hm_path) and not os.path.isdir(hm_path):
                    conflicts.append((hm_path, df_path, "existing file blocks shared directory"))
                    print(f"{colored_badge('CONFLICT')} {pretty_hm} {S.dim('(existing file blocks directory)')}")
                    continue
                os.makedirs(hm_path, exist_ok=True)
                walk_restore(rel)
                continue

            if not os.path.lexists(hm_path):
                try:
                    create_symlink(df_path, hm_path)
                    linked += 1
                    print(f"{colored_badge('LINKED')} {pretty_hm} {S.dim('->')} {pretty_df}")
                except OSError as exc:
                    skipped += 1
                    print(f"{colored_badge('ERROR')} {pretty_hm}: {exc}", file=sys.stderr)
                continue

            if os.path.islink(hm_path):
                if os.path.exists(hm_path) and os.path.realpath(hm_path) == os.path.realpath(df_path):
                    already_ok += 1
                    if not quiet_ok:
                        print(f"{colored_badge('OK')} {pretty_hm}")
                else:
                    skipped += 1
                    print(f"{colored_badge('SKIPPED')} {pretty_hm} {S.dim(f'(symlink points elsewhere: {os.readlink(hm_path)})')}")
                continue

            # Existing real directory in HOME + directory in BACKUP_DIR -> descend and link children
            if df_is_dir and os.path.isdir(hm_path):
                walk_restore(rel)
                continue

            # Existing real file/dir conflicts with backup item
            reason = "existing file" if not os.path.isdir(hm_path) else "existing directory"
            conflicts.append((hm_path, df_path, reason))
            code, status_txt = compare_paths(hm_path, df_path)
            print(f"{colored_badge('CONFLICT')} {pretty_hm} {S.dim(f'({reason})')} - {format_status_text(code, status_txt)}")

    walk_restore()

    if linked == 0 and already_ok == 0 and skipped == 0 and not conflicts:
        print(S.bold_yellow(f"Backup dotfiles directory is empty: {pretty_path(backup_dir, home)}"))
        backup_root = os.environ.get("BACKUP_ROOT", "")
        if backup_root_has_direct_dotfiles(backup_root, backup_dir):
            print(
                S.yellow(
                    f"Hint: {pretty_path(backup_root, home)} contains dotfiles directly. "
                    f"Move them into {pretty_path(backup_dir, home)} or point BACKUP_ROOT to its parent."
                )
            )
        else:
            print(S.dim("Add dotfiles with 'dfm tree' or check your backup path with 'dfm config'."))
        return 0

    if conflicts and interactive:
        print("")
        print(S.bold_yellow(f"Found {len(conflicts)} existing file conflict(s):"))
        total_c = len(conflicts)
        for idx, (hm_path, df_path, _) in enumerate(conflicts, 1):
            print_conflict_card(hm_path, df_path, home, idx=idx, total=total_c)

        ans = prompt_user(
            f"\n{S.bold('Back up conflicting file(s) to *.bak and create symlinks?')} "
            "[a]ll / [i]nteractive (with diff) / [N]o: "
        )
        to_resolve = []
        if ans in ("a", "all", "y", "yes"):
            to_resolve = conflicts
        elif ans in ("i", "interactive"):
            for idx, (hm_path, df_path, reason) in enumerate(conflicts, 1):
                p = pretty_path(hm_path, home)
                quit_all = False
                while True:
                    c_ans = prompt_user(
                        f"  {S.dim(f'[{idx}/{total_c}]')} Back up {S.bold(p)} to .bak and link? "
                        "[y]es / [n]o / [d]iff / [q]uit [N]: "
                    )
                    if c_ans in ("d", "diff"):
                        show_diff(hm_path, df_path, home)
                        continue
                    if c_ans in ("y", "yes"):
                        to_resolve.append((hm_path, df_path, reason))
                    elif c_ans in ("q", "quit"):
                        quit_all = True
                    break
                if quit_all:
                    print(S.dim("Stopped reviewing remaining conflicts."))
                    break

        resolved_paths = set()
        for hm_path, df_path, _ in to_resolve:
            p = pretty_path(hm_path, home)
            bak_path = unique_backup_name(hm_path)
            try:
                os.rename(hm_path, bak_path)
                create_symlink(df_path, hm_path)
                linked += 1
                resolved_paths.add(hm_path)
                print(f"{colored_badge('BACKUP')} {p} {S.dim('->')} {pretty_path(bak_path, home)}")
                print(f"{colored_badge('LINKED')} {p} {S.dim('->')} {pretty_path(df_path, home)}")
            except OSError as exc:
                print(f"{colored_badge('ERROR')} {p}: {exc}", file=sys.stderr)

        conflicts = [c for c in conflicts if c[0] not in resolved_paths]

    remaining_conflicts = len(conflicts)
    if not quiet_ok or linked > 0 or remaining_conflicts > 0 or skipped > 0:
        parts = [
            S.bold_green(f"{linked} linked") if linked > 0 else S.dim(f"{linked} linked"),
            S.cyan(f"{already_ok} already OK") if already_ok > 0 else S.dim(f"{already_ok} already OK"),
        ]
        if remaining_conflicts:
            parts.append(S.bold_yellow(f"{remaining_conflicts} conflict(s)"))
        if skipped:
            parts.append(S.yellow(f"{skipped} skipped"))
        print(f"{S.bold('Restore summary:')} {', '.join(parts)}")
    return 0


def cmd_unlink(home, backup_dir):
    """Remove all symlinks in HOME corresponding to items in BACKUP_DIR."""
    if not backup_dir or not os.path.isdir(backup_dir):
        return 0
    removed = 0

    def walk_unlink(rel_dir=""):
        nonlocal removed
        df_dir = os.path.join(backup_dir, rel_dir) if rel_dir else backup_dir
        try:
            entries = sorted(os.listdir(df_dir))
        except OSError:
            return
        for name in entries:
            if should_skip_backup_entry(name, rel_dir):
                continue
            rel = f"{rel_dir}/{name}" if rel_dir else name
            df_path = os.path.join(backup_dir, rel)
            hm_path = os.path.join(home, rel)
            if os.path.islink(hm_path):
                if os.path.exists(hm_path) and os.path.realpath(hm_path) == os.path.realpath(df_path):
                    os.unlink(hm_path)
                    removed += 1
                    print(f"{colored_badge('UNLINKED')} {pretty_path(hm_path, home)}")
            elif os.path.isdir(hm_path) and os.path.isdir(df_path):
                walk_unlink(rel)

    walk_unlink()
    print(S.yellow(f"Removed {removed} backup symlink(s)."))
    return 0


def main():
    parser = argparse.ArgumentParser(description="Manage, restore, and fix dfm backup symlinks.")
    parser.add_argument("command", choices=["status", "fix", "restore", "unlink"])
    parser.add_argument("--old-backup", default=None, help="Previous BACKUP_DIR to also match dead links")
    parser.add_argument("--no-stow", action="store_true", help="Remove broken/wrong links without relinking yet")
    parser.add_argument("--quiet-ok", action="store_true", help="Reduce output for already-OK items")
    args = parser.parse_args()

    home = os.environ["HOME"]
    backup_dir = os.environ.get("BACKUP_DIR", "")

    if args.command == "status":
        sys.exit(cmd_status(home, backup_dir, args.old_backup))
    elif args.command == "fix":
        sys.exit(
            cmd_fix(
                home=home,
                backup_dir=backup_dir,
                old_backup_dir=args.old_backup,
                relink_after=not args.no_stow,
                quiet_ok=args.quiet_ok,
            )
        )
    elif args.command == "restore":
        sys.exit(cmd_restore(home, backup_dir, quiet_ok=args.quiet_ok))
    elif args.command == "unlink":
        sys.exit(cmd_unlink(home, backup_dir))


if __name__ == "__main__":
    main()
