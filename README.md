# dotfiles-manager (`dfm`)

Cross-platform (**macOS & Linux**, **`zsh` / `bash` / `fish`**) dotfiles and package-list manager using **GNU Stow** + any sync folder (Dropbox, iCloud Drive, Google Drive, Syncthing, OneDrive, or USB) + standalone GitHub repos.

## Features
- **Single Backup Path (`BACKUP_ROOT`):** `~/.config/dfm/settings.conf` only stores your backup path (`BACKUP_ROOT`). Everything synced (`dotfiles/`, `apps/`, `repo_snapshots/`, `logs/`, `github_repos.txt`, optional `setup.sh` and custom `managers/`) lives inside that one folder — on a new machine, just point `dfm` to your synced backup path and restore everything.
- **Instant `curses` Dotfiles Tree (`dfm tree`):**
  - Vim navigation (`j`/`k`, `Ctrl-d`/`Ctrl-u`, `g`/`G`), inline tree (`l`/`h`/`Backspace`), folder zoom (`Enter`), `Space` toggle (`[ON]`/`[*ON]`/`[Off]`/`[*Off]`), `x` delete (`[*Del]`), `s` file sizes, `p` preview, and `i` filter mode.
- **Modular Package Managers (`managers/*.sh`):**
  - Stores **only installation lists** in `<BACKUP_ROOT>/apps` (never binaries) for `brew`, `npm`, `pip`, `uv`, `cargo`, `vscode`, `tpm`, and `yazi`.
  - Add custom managers in `<BACKUP_ROOT>/managers/<name>.sh` (see `managers/example.sh.template`).
- **Standalone GitHub Config Repos (`dfm repos`, `<BACKUP_ROOT>/github_repos.txt`):**
  - Keep git-managed configs (e.g. `~/.config/nvim`, `~/.vim`, `~/.oh-my-zsh`) in their own GitHub repos so `.git/` stays local and never corrupts in cloud sync, while optionally snapshotting unpushed edits into `<BACKUP_ROOT>/repo_snapshots`.
- **Interactive Symlink Repair (`dfm fix`):**
  - Detects dead symlinks and symlinks not pointing to your current `BACKUP_DIR`, and asks before removing or relinking them.

## Installation

### 1. Homebrew (macOS & Linuxbrew)
```sh
brew tap cyrusn/tap
brew trust cyrusn/tap
brew install dfm
dfm config ~/Dropbox/dfm-backup
```

### 2. One-Line Installer (Linux & macOS without Homebrew)
```sh
curl -fsSL https://raw.githubusercontent.com/cyrusn/dotfiles-manager/main/core/remote-install.sh | bash
```

### 3. Manual Install (macOS & Linux)
Install dependencies (`stow`, `python3`, optional `jq`), then:
```sh
git clone https://github.com/cyrusn/dotfiles-manager.git ~/.local/share/dfm
mkdir -p ~/.local/bin && ln -sfn ~/.local/share/dfm/dfm ~/.local/bin/dfm
dfm config ~/Dropbox/dfm-backup
```

## Quick Start

1. Point `dfm` to your cloud/sync folder (e.g. Dropbox, iCloud, or Syncthing):
   ```sh
   dfm config ~/Dropbox/dfm-backup
   ```
2. Track any standalone GitHub config repos (prompts for `~/.config/<name>`, `~/.<name>`, `~/<name>`, or any custom path):
   ```sh
   dfm repos https://github.com/username/nvim        # interactive target prompt (default: ~/.config/nvim)
   dfm repos https://github.com/username/vim ~/.vim  # explicit path outside ~/.config
   dfm repos add ~/.config/nvim                      # adopt an already-cloned local git repo
   ```
3. On a new machine, once your sync folder is ready, run `dfm setup ~/Dropbox/dfm-backup` (or `dfm config ~/Dropbox/dfm-backup && dfm restore`).

## Commands

| Command | What it does |
| --- | --- |
| `dfm` / `dfm --help` | Show version, active backup path, and available commands |
| `dfm config [path]` | Show or set `BACKUP_ROOT` in `~/.config/dfm/settings.conf` |
| `dfm init [path]` | Create default `settings.conf` and `<BACKUP_ROOT>/github_repos.txt` |
| `dfm setup [path]` | First-time machine bootstrap (Homebrew/deps, backup path config, and full restore) |
| `dfm tree` | Open instant `curses` dotfiles/folders tree |
| `dfm restore` | Restore **all**: dotfiles symlinks (`stow`) + GitHub repos + saved package lists |
| `dfm restore dotfiles` | Re-create symlinks for all dotfiles/dotfolders in `BACKUP_DIR` |
| `dfm restore repos` | Clone/update standalone GitHub repos from `GITHUB_MANIFEST` |
| `dfm repos [sync]` | Clone missing standalone GitHub repos and pull existing ones |
| `dfm repos <url> [path]` | Clone & track a GitHub repo (prompts for `~/.config/<name>`, `~/.<name>`, `~/<name>`, or custom path if omitted; passing `~/.config` or `~/` places it inside that directory) |
| `dfm repos add <local_dir>` | Track an already-cloned local git repo by reading its `origin` URL |
| `dfm repos list` | List tracked repos with local git status (`OK`, `dirty`, `ahead`, `missing`) |
| `dfm repos rm <target>` | Untrack a repo from `github_repos.txt` (keeps local directory untouched) |
| `dfm restore <mgr>` | Restore saved packages for one manager (e.g. `dfm restore brew`) |
| `dfm dump [mgr\|all]` | Export currently installed package lists to `APPS_DIR` (no upgrades) |
| `dfm update [mgr\|all]` | Upgrade installed packages and refresh lists in `APPS_DIR` |
| `dfm snapshot` | Mirror standalone GitHub repos (excluding `.git`) to `SNAPSHOTS_DIR` |
| `dfm fix` | Check and interactively fix dead or mismatched symlinks |
| `dfm schedule [weekly [day] [HH:MM]\|daily [HH:MM]\|off\|status\|run]` | Configure automatic scheduled updates (`launchd` on macOS, `cron` on Linux) |
| `dfm status` | Show active settings, manager status, and symlink warnings |
| `dfm --version` | Show current `dfm` version |
