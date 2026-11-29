# Agent Bootstrap

Engineering effort to manage bootstrapping a new device,
powered by wonderful [`mise bootstrap`](https://mise.jdx.dev/bootstrap.html)

Support both Windows and Linux (including WSL2)

- [Prerequisites](#prerequisites)
- [How to bootstrap](#how-to-bootstrap)
  - [1. Clone the repo](#1-clone-the-repo)
  - [2. Customize](#2-customize)
  - [3. Run `mise bootstrap`](#3-run-mise-bootstrap)
  - [4. To update later](#4-to-update-later)
- [What are not tracked](#what-are-not-tracked)

## Prerequisites

For both Windows and Linux:

- A clean system
- `mise` is installed, use default installation script
- git (needed for cloning this repo, see [How to bootstrap](#how-to-bootstrap))
  - windows: `scoop install git`
  - linux: `sudo apt install git`

For Windows specific:

- `scoop` and `winget` installed, and **configured**
  - if you need `scoop` and `winget` to install tools on different drive, configure it before `mise bootstrap`
- install followings:
  - latest Visual C++ via `winget install Microsoft.VCRedist.2015+.x64`

For linux specific:

- None

For human running this bootstrap, you also need a terminal with nerd fonts

## How to bootstrap

### 1. Clone the repo

You can either clone it to `~/.config/mise` (recommended), or for linux, clone it anywhere

```sh
git clone https://github.com/CX-AIAgents/agent-bootstrap.git ~/.config/mise
cd ~/.config/mise
```

### 2. Customize

Use VSCode to open this repo, and do following customize:

1. [`miserc.local.toml`](miserc.local.toml): set your profile, windows please set "desktop"
2. Copy and fill in the following `.template` files:
   1. [`.env_var.template`](conf.d\dotfiles\.env_var.template): copy `.env_var.template` into `.env_var` at the same folder, and add any API keys.
   2. [`.env_var.windows.template`](conf.d\dotfiles\.env_var.windows.template): same as above, but for windows only.
   3. [`elyterminal-profiles.json.template`](conf.d\dotfiles\terminal\elyterminal-profiles.json.template): copy into `elyterminal-profiles.json` and add your own terminal profiles.
3. Finally, add any `conf.d/zz-*.<os>.local.toml` (such as `conf.d/zz-tools.linux.local.toml` or `conf.d/zz-tools.windows.local.toml`, so `mise` loads it in the final env-local bucket after `.linux.toml`/`.windows.toml` fragments) to customize settings for this current device without being tracked by git.

### 3. Run `mise bootstrap`

Depends on where you clone it, if it is cloned in `~/.config/mise`:

```sh
mise bootstrap
```

If not in `~/.config/mise`:

```sh
mise bootstrap \
  --from https://github.com/CX-AIAgents/agent-bootstrap.git \
  --from-dir /path/to/checkout \
  --config-dir .
```

> The 3 flags are:
>
> - `--from <GIT_URL>` selects the Git repository to bootstrap from. Later runs reuse the checkout.
> - `--from-dir <DIR>` is the directory where you cloned in step 1 so mise uses your customized copy.
> - `--config-dir .` links mise’s global config directory (normally `~/.config/mise`) to your checkout directory. The `.` is relative to the checkout directory you cloned, not your shell’s current directory. The global config directory must be absent, empty, or already linked to that location.

### 4. To update later

To pull repository changes and re-apply bootstrap config:

```sh
mise bootstrap status
mise bootstrap --update
```

`--update` refreshes package metadata, git pull the repo, then apply the config. It’s safe to run multiple times.

To upgrade all installed tools:

```sh
mise run global:update-tools
```

> On Windows, run `global:update-tools` task on Windows Powershell instead of Powershell 7, so that PowerShell 7 update is not blocked by scoop running on PowerShell itself.
>
> If the `desktop` profile is enabled on Windows, `mise bootstrap` also registers the daily `Mise Global Tools Update` scheduled task automatically so that you don't need to run `mise run global:update-tools` manually. Logs are stored in `%LOCALAPPDATA%\mise-update-tools\logs`.
>
> On Linux systems with an active `systemd --user` manager, `mise bootstrap` registers the daily `05:10` `dev.mise.update-tools-daily.timer` unit automatically (and skips it cleanly on environments without `systemd`, such as default WSL2). Inspect runs via `journalctl --user -u dev.mise.update-tools.service`.

## What are not tracked

This repo can track many things but the following are so not tracked by design:

1. Settings of dependencies needed by `mise bootstrap`: such as `scoop` and `winget` settings
2. Anything sensitive: while the `.env_var` has a template file to help you add API keys in env var. Other configs such as SSH, `gws` config files, any AI Agents config files that contains API keys, terminal profiles containing IP addresses, are not tracked.
3. Agent Skills and AGENTS.md: currently are tracked on a dedicated repo, with a dedicated push script to push to common location such as `~/.agents/skills`
4. Services Login: ChatGPT App Login, Pi Coding Agent ChatGPT login, etc. Please login manually after bootstrap.
