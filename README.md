# dotfiles-manager (`dfm`)

Cross-platform (**macOS & Linux**, **`zsh` / `bash` / `fish`**) dotfiles and package-list manager using **GNU Stow** + any sync folder (Dropbox, iCloud Drive, Google Drive, Syncthing, OneDrive, or USB) + standalone GitHub repos.

## Features
- **Clean Separation:** `dfm` code lives separately from your personal configs (`~/.config/dfm/`) and your synced backup folder (`BACKUP_DIR`).
- **Instant `curses` Dotfiles Tree (`dfm tree`):**
  - Vim navigation (`j`/`k`, `Ctrl-d`/`Ctrl-u`, `g`/`G`), inline tree (`l`/`h`/`Backspace`), folder zoom (`Enter`), `Space` toggle (`[ON]`/`[*ON]`/`[Off]`/`[*Off]`), `x` delete (`[*Del]`), `s` file sizes, `p` preview, and `i` filter mode.
- **Modular Package Managers (`managers/*.sh`):**
  - Stores **only installation lists** in `APPS_DIR` (never binaries) for `brew`, `npm`, `pip`, `uv`, `cargo`, `vscode`, `tpm`, and `yazi`.
  - Add custom managers in `~/.config/dfm/managers/<name>.sh` (see `managers/example.sh.template`).
- **Standalone GitHub Config Repos (`~/.config/dfm/github_repos.txt`):**
  - Keep modular configs (e.g. `nvim`) in their own GitHub repos while snapshotting unpushed edits into `SNAPSHOTS_DIR`.

## Installation

### 1. Homebrew (macOS & Linuxbrew)
```sh
brew tap cyrusn/tap
brew trust cyrusn/tap
brew install dfm
dfm init
```

### 2. One-Line Installer (Linux & macOS without Homebrew)
```sh
curl -fsSL https://raw.githubusercontent.com/cyrusn/dotfiles-manager/main/core/remote-install.sh | bash
```

### 3. Manual Install (macOS & Linux)
Install dependencies (`stow`, `fzf`, `jq`, `python3`), then:
```sh
git clone https://github.com/cyrusn/dotfiles-manager.git ~/.local/share/dfm
mkdir -p ~/.local/bin && ln -sfn ~/.local/share/dfm/dfm ~/.local/bin/dfm
dfm init
```

## Quick Start

1. Edit `~/.config/dfm/settings.conf` to point `BACKUP_DIR`, `APPS_DIR`, and `SNAPSHOTS_DIR` to your cloud/sync folder (e.g. Dropbox or iCloud).
2. Add any standalone GitHub config repos to `~/.config/dfm/github_repos.txt`.
3. On a new machine, run `dfm setup` (or launch `dfm` interactively from `zsh`, `bash`, or `fish`).

## Commands

| Command | What it does |
| --- | --- |
| `dfm` | Open interactive menu |
| `dfm init` | Create default `~/.config/dfm/settings.conf` & `github_repos.txt` |
| `dfm setup` | First-time machine bootstrap (Homebrew/deps, config init, and full restore) |
| `dfm tree` | Open instant `curses` dotfiles/folders tree |
| `dfm restore` | Restore **all**: dotfiles symlinks (`stow`) + GitHub repos + saved package lists |
| `dfm restore dotfiles` | Re-create symlinks for all dotfiles/dotfolders in `BACKUP_DIR` |
| `dfm restore repos` | Clone/update standalone GitHub repos from `GITHUB_MANIFEST` |
| `dfm restore <mgr>` | Restore saved packages for one manager (e.g. `dfm restore brew`) |
| `dfm dump [mgr\|all]` | Export currently installed package lists to `APPS_DIR` (no upgrades) |
| `dfm update [mgr\|all]` | Upgrade installed packages and refresh lists in `APPS_DIR` |
| `dfm snapshot` | Mirror standalone GitHub repos (excluding `.git`) to `SNAPSHOTS_DIR` |
| `dfm schedule [weekly [day] [HH:MM]\|daily [HH:MM]\|off\|status\|run]` | Configure automatic scheduled updates (`launchd` on macOS, `cron` on Linux) |
| `dfm status` | Show active settings and manager status |
| `dfm --version` | Show current `dfm` version |
