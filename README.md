# dotfiles-manager (`dfm`)

Cross-platform (**macOS & Linux**, **`zsh` / `bash` / `fish`**) dotfiles and package-list manager using **GNU Stow** + any cloud-synced folder (Dropbox, iCloud Drive, Syncthing, OneDrive) + standalone GitHub repos.

## Features
- **Settings-driven (`settings.conf`):** Configure `BACKUP_DIR`, `APPS_DIR`, `SNAPSHOTS_DIR`, `GITHUB_MANIFEST`, and `ENABLED_MANAGERS`.
- **Interactive Dotfiles Tree (`dfm tree` / `manage_backup.sh`):**
  - Vim-style tree browser (`j`/`k`, `Ctrl-d`/`Ctrl-u`, `l`/`h` to unfold/fold, `Space` to toggle, `w` to save) to move configs in `~/` and `~/.config/` into `BACKUP_DIR` and symlink via `stow`.
- **Modular Package Managers (`managers/*.sh`):**
  - Stores **only installation lists** in `apps/` (never binaries) for `brew`, `npm`, `pip`, `uv`, `cargo`, `vscode`, `fisher`, `tpm`, and `yazi`.
  - Add custom managers by copying `managers/example.sh.template`.
- **Standalone GitHub Config Repos (`github_repos.txt`):**
  - Keep modular configs (e.g. `nvim`) in their own GitHub repos while snapshotting unpushed edits into `SNAPSHOTS_DIR`.
- **Secret-Safe by Default:**
  - `settings.conf`, `dotfiles/`, `apps/`, `repo_snapshots/`, `github_repos.txt`, and `logs/` are gitignored.

## Quick Start

1. Copy the example configs:
   ```sh
   cp settings.example.conf settings.conf
   cp github_repos.example.txt github_repos.txt
   ```
2. Run the bootstrap script (links `~/.local/bin/dfm`, installs dependencies, stows dotfiles, clones GitHub repos, and restores package lists):
   ```sh
   bash install.sh
   ```
3. Launch the interactive manager from any shell (`zsh`, `bash`, or `fish`):
   ```sh
   dfm
   ```
   Or run subcommands directly: `dfm tree`, `dfm export`, `dfm update`, `dfm install`, `dfm repos`, `dfm snapshot`, `dfm status`.
