#!/usr/bin/env python3
import curses
import locale
import os
import subprocess
import sys

EXCLUDED_HOME = {
    ".", "..", ".DS_Store", ".Trash", "Dropbox", ".terminal_settings",
    "Library", "Applications", "Desktop", "Documents", "Downloads",
    "Movies", "Music", "Pictures", "Public", ".git",
}


def load_env():
    home = os.environ["HOME"]
    dotfiles_dir = os.environ["DOTFILES_DIR"]
    manifest_path = os.environ.get("GITHUB_MANIFEST", "")
    github_repos = set()
    if manifest_path and os.path.isfile(manifest_path):
        with open(manifest_path, "r", encoding="utf-8") as f:
            for line in f:
                s = line.strip()
                if s and not s.startswith("#"):
                    github_repos.add(s.split()[0].rstrip("/"))
    return home, dotfiles_dir, github_repos


def fmt_size(num):
    for unit in ("B", "K", "M", "G", "T"):
        if num < 1024 or unit == "T":
            return f"{int(num)}B" if unit == "B" else f"{num:.1f}{unit}"
        num /= 1024.0
    return f"{int(num)}B"


def list_children(home, dotfiles_dir, github_repos, rel_dir):
    names = set()
    df_dir = os.path.join(dotfiles_dir, rel_dir) if rel_dir else dotfiles_dir
    hm_dir = os.path.join(home, rel_dir) if rel_dir else home

    if os.path.isdir(df_dir):
        try:
            for name in os.listdir(df_dir):
                if name in {".", "..", ".DS_Store", ".git"}:
                    continue
                if not rel_dir and name in EXCLUDED_HOME:
                    continue
                rel = f"{rel_dir}/{name}" if rel_dir else name
                if rel in github_repos:
                    continue
                names.add(name)
        except OSError:
            pass

    if os.path.isdir(hm_dir):
        try:
            for name in os.listdir(hm_dir):
                if name in {".", "..", ".DS_Store", ".git"}:
                    continue
                if not rel_dir and name in EXCLUDED_HOME:
                    continue
                rel = f"{rel_dir}/{name}" if rel_dir else name
                if rel in github_repos:
                    continue
                df_path = os.path.join(dotfiles_dir, rel)
                hm_path = os.path.join(home, rel)
                if not os.path.lexists(df_path) and os.path.islink(hm_path):
                    continue
                names.add(name)
        except OSError:
            pass

    def sort_key(n):
        rel = f"{rel_dir}/{n}" if rel_dir else n
        is_d = os.path.isdir(os.path.join(dotfiles_dir, rel)) or os.path.isdir(os.path.join(home, rel))
        return (not is_d, n.lower())

    return sorted(names, key=sort_key)


def build_rows(home, dotfiles_dir, github_repos, root_dir, expanded, pending, show_size, dir_cache):
    rows = []

    def get_children(rd):
        if rd not in dir_cache:
            dir_cache[rd] = list_children(home, dotfiles_dir, github_repos, rd)
        return dir_cache[rd]

    def walk(rel_dir, prefix=""):
        names = get_children(rel_dir)
        total = len(names)
        for idx, name in enumerate(names, 1):
            rel = f"{rel_dir}/{name}" if rel_dir else name
            if rel_dir != root_dir:
                if idx == total:
                    branch = "└── "
                    child_prefix = prefix + "    "
                else:
                    branch = "├── "
                    child_prefix = prefix + "│   "
            else:
                branch = ""
                child_prefix = ""

            df_path = os.path.join(dotfiles_dir, rel)
            hm_path = os.path.join(home, rel)

            is_git_repo = (
                not os.path.lexists(df_path)
                and os.path.isdir(hm_path)
                and os.path.exists(os.path.join(hm_path, ".git"))
            )

            if rel == ".config":
                badge, style = "[Dir] ", "dir"
            elif is_git_repo:
                pend = pending.get(rel)
                if pend == "DEL":
                    badge, style = "[*Del]", "pend_del"
                else:
                    badge, style = "[Git] ", "git"
            else:
                cur = "ON" if os.path.lexists(df_path) else "OFF"
                pend = pending.get(rel)
                if pend == "ON":
                    badge, style = "[*ON] ", "pend_on"
                elif pend == "OFF":
                    badge, style = "[*Off]", "pend_off"
                elif pend == "DEL":
                    badge, style = "[*Del]", "pend_del"
                elif cur == "ON":
                    badge, style = "[ON]  ", "on"
                else:
                    badge, style = "[Off] ", "off"

            is_dir = os.path.isdir(df_path) or os.path.isdir(hm_path)
            size_str = ""
            if is_dir:
                suffix = "/"
                icon = " " if rel in expanded else " "
            else:
                suffix = ""
                icon = "  "
                if show_size:
                    target = df_path if os.path.lexists(df_path) else hm_path
                    try:
                        size_str = f" ({fmt_size(os.lstat(target).st_size)})"
                    except OSError:
                        size_str = ""

            rows.append({
                "rel": rel,
                "tree": f"{prefix}{branch}",
                "badge": badge,
                "style": style,
                "icon": icon,
                "suffix": suffix,
                "size": size_str,
                "is_dir": is_dir,
                "is_git": is_git_repo,
            })

            if is_dir and rel in expanded:
                walk(rel, child_prefix)

    walk(root_dir)
    return rows


def get_preview_lines(home, dotfiles_dir, github_repos, row):
    rel = row["rel"]
    df_path = os.path.join(dotfiles_dir, rel)
    hm_path = os.path.join(home, rel)
    lines = []
    if os.path.lexists(df_path):
        target = df_path
        lines.append(f"Backup: {target}")
    else:
        target = hm_path
        lines.append(f"Local:  {target}")
    if os.path.islink(hm_path):
        lines.append(f"Link:   ~/{rel} -> {os.readlink(hm_path)}")

    if os.path.isdir(target):
        du = subprocess.run(["du", "-sh", target], capture_output=True, text=True)
        if du.returncode == 0 and du.stdout.strip():
            lines.append(f"Size:   {du.stdout.split()[0]}")
        lines.append("-" * 36)
        sub = build_rows(home, dotfiles_dir, github_repos, rel, set(), {}, True, {})
        for r in sub[:60]:
            lines.append(f"{r['badge']} {r['icon']}~/{r['rel']}{r['suffix']}{r['size']}")
    elif os.path.isfile(target):
        try:
            lines.append(f"Size:   {fmt_size(os.lstat(target).st_size)}")
        except OSError:
            pass
        lines.append("-" * 36)
        try:
            with open(target, "r", encoding="utf-8", errors="replace") as f:
                for i, ln in enumerate(f):
                    if i >= 60:
                        break
                    lines.append(ln.rstrip("\n"))
        except OSError:
            pass
    return lines


def save_pending(pending_out_path, pending):
    """Write pending state transitions to the output file for manage_backup.sh."""
    with open(pending_out_path, "w", encoding="utf-8") as f:
        for rel, st in pending.items():
            f.write(f"{st}|{rel}\n")


def run_tui(stdscr, home, dotfiles_dir, github_repos, pending_out_path):
    curses.curs_set(0)
    curses.start_color()
    curses.use_default_colors()

    curses.init_pair(1, curses.COLOR_CYAN, -1)     # [ON]
    curses.init_pair(2, curses.COLOR_WHITE, -1)    # [Off]
    curses.init_pair(3, curses.COLOR_GREEN, -1)    # [*ON]
    curses.init_pair(4, curses.COLOR_YELLOW, -1)   # [*Off]
    curses.init_pair(5, curses.COLOR_RED, -1)      # [*Del]
    curses.init_pair(6, curses.COLOR_BLUE, -1)     # [Dir]
    curses.init_pair(7, 8, -1)                     # Dim gray tree lines (fallback safe)

    italic = getattr(curses, "A_ITALIC", curses.A_BOLD)
    styles = {
        "on": curses.color_pair(1) | curses.A_BOLD,
        "off": curses.color_pair(2) | curses.A_DIM,
        "pend_on": curses.color_pair(3) | italic,
        "pend_off": curses.color_pair(4) | italic,
        "pend_del": curses.color_pair(5) | italic,
        "dir": curses.color_pair(6) | curses.A_BOLD,
        "git": curses.color_pair(4) | curses.A_BOLD,
        "tree": curses.color_pair(2) | curses.A_DIM,
    }

    root_dir = ""
    expanded = set()
    pending = {}
    dir_cache = {}
    show_size = True
    show_preview = False
    filter_mode = False
    confirm_quit = False
    query = ""
    notice = ""
    cursor = 0
    scroll = 0
    preview_cache = ("", [])

    while True:
        all_rows = build_rows(home, dotfiles_dir, github_repos, root_dir, expanded, pending, show_size, dir_cache)
        if query:
            q = query.lower()
            rows = [r for r in all_rows if q in r["rel"].lower()]
        else:
            rows = all_rows

        h, w = stdscr.getmaxyx()
        list_h = max(1, h - 4)
        if rows:
            cursor = max(0, min(cursor, len(rows) - 1))
        else:
            cursor = 0

        if cursor < scroll:
            scroll = cursor
        elif cursor >= scroll + list_h:
            scroll = cursor - list_h + 1

        stdscr.erase()

        # Header (status only)
        sz_lbl = "ON" if show_size else "OFF"
        pv_lbl = "ON" if show_preview else "OFF"
        loc_lbl = f"~/{root_dir}/" if root_dir else "~/"
        hdr = f" dfm tree | {loc_lbl} | Pending: {len(pending)} | Size: {sz_lbl} | Preview: {pv_lbl}"
        stdscr.addnstr(0, 0, hdr.ljust(w), w - 1, curses.A_REVERSE)

        list_w = (w // 2 - 1) if (show_preview and w >= 50) else (w - 1)

        # List rows
        for idx in range(list_h):
            r_idx = scroll + idx
            if r_idx >= len(rows):
                break
            r = rows[r_idx]
            y = idx + 1
            is_cur = (r_idx == cursor)
            prefix_attr = curses.A_REVERSE if is_cur else styles["tree"]
            text_attr = curses.A_REVERSE if is_cur else styles[r["style"]]

            x = 0
            marker = "> " if is_cur else "  "
            stdscr.addnstr(y, x, marker, max(0, list_w - x), text_attr)
            x += len(marker)

            if r["tree"] and x < list_w:
                stdscr.addnstr(y, x, r["tree"], max(0, list_w - x), prefix_attr)
                x += len(r["tree"])

            label = f"{r['badge']} {r['icon']}~/{r['rel']}{r['suffix']}{r['size']}"
            if x < list_w:
                stdscr.addnstr(y, x, label, max(0, list_w - x), text_attr)

        # Preview pane
        if show_preview and w >= 50 and rows:
            cur_row = rows[cursor]
            if preview_cache[0] != cur_row["rel"]:
                preview_cache = (cur_row["rel"], get_preview_lines(home, dotfiles_dir, github_repos, cur_row))
            px = list_w + 1
            pw = max(1, w - px - 2)
            for idx in range(list_h):
                stdscr.addch(idx + 1, list_w, "│", styles["tree"])
                if idx < len(preview_cache[1]):
                    stdscr.addnstr(idx + 1, px + 1, preview_cache[1][idx], pw)

        # Footer / Filter bar (2 lines for complete key hints)
        if confirm_quit:
            ftr1 = f" Unsaved changes ({len(pending)} pending). Quit without saving? (y/N)"
            ftr2 = " y: quit without saving | w: save & exit | any other key: cancel"
            stdscr.addnstr(h - 2, 0, ftr1.ljust(w), w - 1, curses.A_REVERSE)
            stdscr.addnstr(h - 1, 0, ftr2, w - 1, styles["tree"])
        elif filter_mode:
            ftr1 = f" Filter> {query}_   (Enter: keep filter, Esc: clear)"
            ftr2 = " Type to filter paths..."
            stdscr.addnstr(h - 2, 0, ftr1.ljust(w), w - 1, curses.A_REVERSE)
            stdscr.addnstr(h - 1, 0, ftr2, w - 1, styles["tree"])
        else:
            if notice:
                ftr1 = f" {notice}"
                stdscr.addnstr(h - 2, 0, ftr1.ljust(w), w - 1, styles["git"])
            elif query:
                ftr1 = f" Filtered: '{query}' (c: clear, i: edit) | j/k C-d/C-u g/G | l/→: open | h/←/BS: fold/up | Enter: zoom"
                stdscr.addnstr(h - 2, 0, ftr1, w - 1, styles["tree"])
            else:
                ftr1 = " j/k: move | C-d/C-u: half-pg | C-f/C-b: page | g/G: top/end | l/→: open | h/←/BS: fold/up | Enter: zoom"
                stdscr.addnstr(h - 2, 0, ftr1, w - 1, styles["tree"])
            ftr2 = " Space: toggle | x: del | s: size | p: preview | i: filter | c: clear | w: save | q: quit"
            stdscr.addnstr(h - 1, 0, ftr2, w - 1, styles["tree"])

        stdscr.refresh()
        ch = stdscr.get_wch()
        notice = ""

        if confirm_quit:
            if ch in ("y", "Y"):
                return False
            elif ch == "w":
                save_pending(pending_out_path, pending)
                return True
            confirm_quit = False
            continue

        if filter_mode:
            if ch in ("\n", "\r", curses.KEY_ENTER):
                filter_mode = False
            elif ch == "\x1b":
                query = ""
                filter_mode = False
            elif ch in (curses.KEY_BACKSPACE, "\x7f", "\b"):
                query = query[:-1]
                cursor = 0
            elif isinstance(ch, str) and ch.isprintable():
                query += ch
                cursor = 0
            continue

        if ch in ("q", "\x1b"):
            if pending:
                confirm_quit = True
                continue
            return False
        elif ch == "w":
            save_pending(pending_out_path, pending)
            return True
        elif ch in ("j", curses.KEY_DOWN):
            if rows:
                cursor = min(len(rows) - 1, cursor + 1)
        elif ch in ("k", curses.KEY_UP):
            cursor = max(0, cursor - 1)
        elif ch == "\x04":  # Ctrl-D
            if rows:
                cursor = min(len(rows) - 1, cursor + max(1, list_h // 2))
        elif ch == "\x15":  # Ctrl-U
            cursor = max(0, cursor - max(1, list_h // 2))
        elif ch in ("\x06", curses.KEY_NPAGE):  # Ctrl-F / PgDn
            if rows:
                cursor = min(len(rows) - 1, cursor + list_h)
        elif ch in ("\x02", curses.KEY_PPAGE):  # Ctrl-B / PgUp
            cursor = max(0, cursor - list_h)
        elif ch == "g":
            cursor = 0
        elif ch == "G":
            if rows:
                cursor = len(rows) - 1
        elif ch == "s":
            show_size = not show_size
        elif ch in ("p", "?"):
            show_preview = not show_preview
        elif ch in ("i", "/"):
            filter_mode = True
        elif ch == "c":
            query = ""
        elif ch == " " and rows:
            cur_row = rows[cursor]
            rel = cur_row["rel"]
            if cur_row.get("is_git"):
                notice = f"Git repo (~/{rel}): use 'dfm repos add ~/{rel}' instead of stowing .git"
            elif rel != ".config":
                if rel in pending:
                    del pending[rel]
                else:
                    cur = "ON" if os.path.lexists(os.path.join(dotfiles_dir, rel)) else "OFF"
                    pending[rel] = "OFF" if cur == "ON" else "ON"
        elif ch == "x" and rows:
            rel = rows[cursor]["rel"]
            if rel != ".config":
                if pending.get(rel) == "DEL":
                    del pending[rel]
                else:
                    pending[rel] = "DEL"
        elif ch in ("l", curses.KEY_RIGHT) and rows:
            r = rows[cursor]
            if r["is_dir"]:
                expanded.add(r["rel"])
                new_rows = build_rows(home, dotfiles_dir, github_repos, root_dir, expanded, pending, show_size, dir_cache)
                if query:
                    q = query.lower()
                    new_rows = [nr for nr in new_rows if q in nr["rel"].lower()]
                for i, nr in enumerate(new_rows):
                    if nr["rel"] == r["rel"] and i + 1 < len(new_rows):
                        cursor = i + 1
                        break
        elif ch in ("h", curses.KEY_LEFT, curses.KEY_BACKSPACE, "\x7f", "\b"):
            if rows:
                rel = rows[cursor]["rel"]
                if rel in expanded:
                    prefix = rel + "/"
                    expanded = {d for d in expanded if d != rel and not d.startswith(prefix)}
                    continue
                parent = os.path.dirname(rel)
                if parent and parent != root_dir:
                    for i, nr in enumerate(rows):
                        if nr["rel"] == parent:
                            cursor = i
                            break
                    continue
            if root_dir:
                old_root = root_dir
                root_dir = os.path.dirname(root_dir)
                new_rows = build_rows(home, dotfiles_dir, github_repos, root_dir, expanded, pending, show_size, dir_cache)
                cursor = 0
                for i, nr in enumerate(new_rows):
                    if nr["rel"] == old_root:
                        cursor = i
                        break
        elif ch in ("\n", "\r", curses.KEY_ENTER) and rows:
            r = rows[cursor]
            if r["is_dir"]:
                root_dir = r["rel"]
                query = ""
                cursor = 0
                scroll = 0


def print_status(home, dotfiles_dir, github_repos):
    BRIGHT_BLUE = "\033[96m"
    LIGHT_GRAY = "\033[37m"
    DIR_BLUE = "\033[94m"
    GIT_YELLOW = "\033[33m"
    RESET = "\033[0m"
    rows = build_rows(home, dotfiles_dir, github_repos, "", set(), {}, True, {})
    for r in rows:
        if r["style"] == "dir":
            color = DIR_BLUE
        elif r["style"] == "git":
            color = GIT_YELLOW
        elif r["style"] == "on":
            color = BRIGHT_BLUE
        else:
            color = LIGHT_GRAY
        print(f"{color}{r['badge']} {r['icon']}~/{r['rel']}{r['suffix']}{r['size']}{RESET}")


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    home, dotfiles_dir, github_repos = load_env()

    if cmd == "status":
        print_status(home, dotfiles_dir, github_repos)
    elif cmd == "preview":
        raw = sys.argv[2] if len(sys.argv) > 2 else ""
        rel = raw.split("~/", 1)[1].rstrip("/") if "~/" in raw else raw.strip("/")
        if rel:
            for ln in get_preview_lines(home, dotfiles_dir, github_repos, {"rel": rel}):
                print(ln)
    elif cmd == "tui":
        pending_out = sys.argv[2]
        locale.setlocale(locale.LC_ALL, "")
        saved = curses.wrapper(run_tui, home, dotfiles_dir, github_repos, pending_out)
        sys.exit(0 if saved else 2)


if __name__ == "__main__":
    main()
