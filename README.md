# dotfiles-manager (`dfm`)

Cross-platform (**macOS & Linux**, **`zsh` / `bash` / `fish`**) dotfiles and package-list manager using **GNU Stow** + any cloud-synced folder (Dropbox, iCloud Drive, Syncthing, OneDrive, or USB) + standalone GitHub repos.

## Features
- **Settings-driven (`config/settings.conf`):** Configure `BACKUP_DIR`, `APPS_DIR`, `SNAPSHOTS_DIR`, `GITHUB_MANIFEST`, and `ENABLED_MANAGERS`.
- **Interactive Dotfiles Tree (`dfm tree` / `core/manage_backup.sh`):**
  - Vim-style tree browser (`j`/`k`, `Ctrl-d`/`Ctrl-u`, `l`/`h` to unfold/fold, `Space` to toggle, `p` to preview, `w` to save) to move configs in `~/` and `~/.config/` into `BACKUP_DIR` and symlink via `stow`.
- **Modular Package Managers (`managers/*.sh`):**
  - Stores **only installation lists** in `apps/` (never binaries) for `brew`, `npm`, `pip`, `uv`, `cargo`, `vscode`, `fisher`, `tpm`, and `yazi`.
  - Add custom managers by copying `managers/example.sh.template`.
- **Standalone GitHub Config Repos (`config/github_repos.txt`):**
  - Keep modular configs (e.g. `nvim`) in their own GitHub repos while snapshotting unpushed edits into `SNAPSHOTS_DIR`.
- **Secret-Safe by Default:**
  - `config/settings.conf`, `config/github_repos.txt`, `dotfiles/`, `apps/`, `repo_snapshots/`, `logs/`, and `user_scripts/` are gitignored.

## Quick Start

1. Copy the example configs:
   ```sh
   cp config/settings.example.conf config/settings.conf
   cp config/github_repos.example.txt config/github_repos.txt
   ```
2. On a brand-new machine, run the first-time bootstrap (installs Homebrew/deps, links `~/.local/bin/dfm`, and runs full restore):
   ```sh
   bash dfm setup
   ```
3. Launch the interactive menu from any shell (`zsh`, `bash`, or `fish`):
   ```sh
   dfm
   ```

## Commands

| Command                 | What it does                                                                        |
| ---                     | ---                                                                                 |
| `dfm`                   | Open interactive `fzf` menu                                                         |
| `dfm setup`             | First-time machine bootstrap (Homebrew, core deps, symlinks, and full restore)      |
| `dfm tree`              | Open interactive dotfiles/folders tree (`[ON]`/`[*ON]`/`[Off]`/`[*Off]`)            |
| `dfm restore`           | Restore **all**: dotfiles symlinks (`stow`) + GitHub repos + saved package lists    |
| `dfm restore dotfiles`  | Re-create symlinks for all dotfiles/dotfolders in `BACKUP_DIR`                      |
| `dfm restore repos`     | Clone/update standalone GitHub repos from `config/github_repos.txt`                 |
| `dfm restore <mgr>`     | Restore saved packages for one manager (e.g. `dfm restore brew`, `dfm restore npm`) |
| `dfm dump [mgr\|all]`   | Export currently installed package lists to `APPS_DIR` (no upgrades)                |
| `dfm update [mgr\|all]` | Upgrade installed packages and refresh lists in `APPS_DIR`                          |
| `dfm snapshot`          | Mirror standalone GitHub repos (excluding `.git`) to `SNAPSHOTS_DIR`                |
| `dfm status`            | Show active `config/settings.conf` paths and manager status                         |
