# Bootstrap Config Directory

By default, mise [`config.toml`](../config.toml) reads this directory and merges the configs.

## Bootstrap Execution Order

Be aware of the `mise bootstrap` execution ordering, based on [Run Order](https://mise.jdx.dev/bootstrap.html#how-it-runs):

<!-- Please keep this table as the exact wording copy from the doc above, tho can be formatted properly -->
| Step | Part (`--only`, `--skip`) | Applies | Hooks |
| --- | --- | --- | --- |
| 1 | `accounts` | [`[bootstrap.users]` and `[bootstrap.groups]`](https://mise.jdx.dev/bootstrap/accounts.html) | |
| 2 | `plugins` | [`[bootstrap.plugins]`](https://mise.jdx.dev/bootstrap/packages/plugins.html) | |
| 3 | `files` | Files and directories with [`phase = "pre-packages"`](https://mise.jdx.dev/bootstrap/files.html) | |
| 4 | `packages` | [`[bootstrap.apt.sources]`](https://mise.jdx.dev/bootstrap/packages/apt.html#sources), then [`[bootstrap.packages]`](https://mise.jdx.dev/bootstrap/packages/) from built-in package managers | `pre-packages`, `post-packages` |
| 5 | `files` | The remaining [`[bootstrap.files]` and `[bootstrap.directories]`](https://mise.jdx.dev/bootstrap/files.html) | |
| 6 | `services` | [`[bootstrap.services]`](https://mise.jdx.dev/bootstrap/services.html), except user services with `requires_tools = true` | |
| 7 | `firewall` | [`[bootstrap.linux.firewall]`](https://mise.jdx.dev/bootstrap/firewall.html) | |
| 8 | `compose` | [`[bootstrap.compose]`](https://mise.jdx.dev/bootstrap/compose.html) | |
| 9 | `repos` | [`[bootstrap.repos]`](https://mise.jdx.dev/bootstrap/repos.html) | `pre-repos`, `post-repos` |
| 10 | `dotfiles` | [`[dotfiles]`](https://mise.jdx.dev/dotfiles.html) | `pre-dotfiles`, `post-dotfiles` |
| 11 | `mise-shell-activate` (`shell`) | [`[bootstrap.mise_shell_activate]`](https://mise.jdx.dev/bootstrap/shell.html) | |
| 12 | `macos-defaults` (`defaults`) | [`[bootstrap.macos.defaults]`](https://mise.jdx.dev/bootstrap/macos-defaults.html) and the other `[bootstrap.macos.*]` keys | `pre-defaults`, `post-defaults` |
| 13 | `macos-launchd-agents` (`launchd`) | [`[bootstrap.macos.launchd.agents]`](https://mise.jdx.dev/bootstrap/launchd.html) | |
| 14 | `linux-systemd-units` (`systemd`) | [`[bootstrap.linux.systemd.units]`](https://mise.jdx.dev/bootstrap/systemd.html) | |
| 15 | `user` | [`[bootstrap.user]`](https://mise.jdx.dev/bootstrap/shell.html#set-your-login-shell) | `pre-user`, `post-user` |
| 16 | `tools` | `[tools]`, as `mise install` would | `pre-tools`, `post-tools` |
| 17 | `packages` | Packages from [package manager plugins](https://mise.jdx.dev/bootstrap/packages/plugins.html) | |
| 18 | `services` | User services with `requires_tools = true` | |
| 19 | `task` | The [`bootstrap` task](https://mise.jdx.dev/bootstrap.html#the-bootstrap-task), if one exists | |
| 20 | `final-hook` | | `final` |

The execution order is not bounded to the ordering of the file numbers.
In fact, the file numbers in this directory are just a reminder of the actual order above.

## Config Loading Order

`mise config ls` can tell the exact active list on the current machine (top to bottom, lowest to highest precedence).

In general the order from lowest to highest precedence would be:

<!-- markdownlint-disable MD029 -->
No environment selection first:

1. `conf.d/*.toml` (includes plain `conf.d/*.local.toml` without an env suffix)
2. `config.toml`

For each activated environment selection (e.g. `<os>`, `desktop`, `<os>-desktop`, from left to right):

3. `conf.d/*.<env>.toml`
4. `config.<env>.toml`

Then:

5. `config.local.toml`

Again for each activated environment selection (e.g. `<os>`, `desktop`, `<os>-desktop`, from left to right):

6. `conf.d/*.<env>.local.toml`
7. `config.<env>.local.toml`
<!-- markdownlint-enable MD029 -->

Within each bucket, configs are loaded alphabetically.

### Merging and Local Override Notes

- Do not put plain `conf.d/*.local.toml` files without an env suffix (such as `conf.d/zz-tools.local.toml`) when overriding tracked OS or profile configs. Because mise treats them as base `conf.d/*.toml` files, they load before `config.toml` and before `conf.d/*.<os>.toml`. Use root `config.local.toml` or env-scoped `conf.d/zz-*.<os>.local.toml` (or `.desktop.local.toml` / `.<os>-desktop.local.toml`) instead.
- `[vars]`, `[tools]`, and `[tasks]` merge by key across loaded files, with later files winning on the same key. But not all fields are merged by key, such as `[bootstrap.services.<name>]` and `[bootstrap.linux.systemd.units.<name>]`. Redeclaring the same `<name>` entry replaces the whole declaration rather than merging keys inside it.
