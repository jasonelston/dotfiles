jasonelston dotfiles
===============

I use [thoughtbot/dotfiles](https://github.com/thoughtbot/dotfiles) and
jasonelston/dotfiles together using [the `*.local` convention][dot-local].

[dot-local]: http://robots.thoughtbot.com/manage-team-and-personal-dotfiles-together-with-rcm

Requirements
------------

Set zsh as my login shell.

    chsh -s /bin/zsh

Install [rcm](https://github.com/mike-burns/rcm).

    brew tap thoughtbot/formulae
    brew install rcm

Install
-------

Clone onto my laptop:

    git clone https://github.com/jasonelston/dotfiles.git ~/dotfiles-local
    git clone https://github.com/thoughtbot/dotfiles.git ~/dotfiles

Symlink dotfiles into `$HOME` (rcm picks files from `dotfiles-local` first
when both repos have the same name, so my customizations win):

    env RCRC=$HOME/dotfiles-local/rcrc rcup

Run the [thoughtbot/laptop](https://github.com/thoughtbot/laptop) script,
which installs Homebrew + base tools and then sources `~/.laptop.local` to
install everything else (Ghostty, sesh, fzf, zoxide, lazygit, tmux, ...) and
create the non-rcm symlinks (Ghostty config, Rex config, Claude Code
keybindings, `sesh-combined-picker` on PATH, tmux plugins via TPM):

    bash <(curl -s https://raw.githubusercontent.com/thoughtbot/laptop/main/mac)

After `laptop` finishes, everything is set up — no manual steps required.
`rcup` and `laptop` can both be re-run safely; they're idempotent.

Architecture notes
------------------

### Tmux

The canonical tmux config lives at `~/dotfiles-local/tmux.conf`. It fully
replaces thoughtbot's tmux.conf so the public repo stays untouched. `rcup`
creates `~/.tmux.conf -> ~/dotfiles-local/tmux.conf` automatically (because
`dotfiles-local` precedes `dotfiles` in `rcrc`'s `DOTFILES_DIRS`).

All `@plugin` declarations live directly in this file — TPM scans it on its
single `run` line at the bottom and installs/loads everything.

### Ghostty

The Ghostty config lives at `~/dotfiles-local/ghostty-config` and is
symlinked to `~/.config/ghostty/config` by `laptop.local` (rcm doesn't
handle XDG paths well). Two macOS keybinds in the file pair with tmux
`user-keys`:

- `Cmd + K` -> sends `\e[1;31337~` -> tmux User0 -> opens the sesh picker
- `Cmd + G` -> sends `\e[1;31338~` -> tmux User1 -> opens lazygit

After editing the Ghostty config, fully relaunch Ghostty (`Cmd + Q` then
reopen). Reload via `Cmd + Shift + ,` covers most settings but `text:`
keybinds reliably apply only on full restart.

### Rex and Claude Code keys

`laptop.local` links two files that depend on each other:

- `~/.config/rex/init.lua` -> `~/dotfiles-local/rex/init.lua`
- `~/.claude/keybindings.json` -> `~/dotfiles-local/claude/keybindings.json`

In Claude Code, `Enter` adds a newline and `Cmd + Enter` sends. Rex uses
`Cmd + Enter` to split a pane by default, so `init.lua` unbinds it and moves the
split to `Cmd + Shift + Enter`. Change both files together, or Claude Code may
have no key that sends.

After editing the Rex config, run `rex config check`, then `rex config reload`
on that Mac.

### Sesh combined picker

`~/dotfiles-local/sesh-combined-picker` is a unified fzf-driven chooser over
tmux sessions, tmux windows (sorted by recent activity), sesh configured
sessions, and zoxide directories. `laptop.local` symlinks it into `~/.bin/`
for command-line use; the tmux bindings (`prefix + K`, `Cmd + K`) point at
the absolute path.

### Scheduled disk cleanup

`laptop.local` runs `setup-cleanup-disk`, which installs
`~/dotfiles-local/cleanup-disk-daily` as the launchd agent
`com.jasonelston.cleanup-disk-daily` (every 6 hours from 03:00, or on wake if the Mac
was asleep). It runs unattended and deletes only what rebuilds itself:

- `node_modules/.cache` under `~/code/github.com`
- the Go build cache, only when it is over 3 GB
- brew, npm, yarn and pip caches, and dev-tool caches in `~/Library/Caches`
- Chrome, Arc and Dia caches, only when that browser is closed
- temp files and `~/Library/Logs` files older than 7 days
- Docker build cache, dangling images, and containers stopped over 7 days
- `mosh-server` processes with no client input for 7 days (the tmux session stays)

It never touches worktrees, Docker volumes, Claude sessions or Playwright
browsers. It reports them instead, at the end of
`~/.local/state/cleanup-disk/<date>.log`. Act on the report with `/cleanup-disk`.

    CLEANUP_DISK_DRY_RUN=1 ~/dotfiles-local/cleanup-disk-daily   # preview
    sh ~/dotfiles-local/setup-cleanup-disk --uninstall           # remove

`zshenv.local` also sets `MOSH_SERVER_NETWORK_TMOUT`, so new `mosh-server`
processes exit by themselves after a week with no contact from their client.

### Git hooks in my repos

`gitconfig.local` registers three hooks (git 2.54+), which git runs in every
repo, worktree and fresh clone, before the repo's own hooks. Each one acts only
when `origin` is `github.com/jasonelston`:

- `pre-commit`: refuses commits on `main` or `master`, merge-conflict markers,
  new files over 1 MiB, and secrets (gitleaks). Fails closed without gitleaks.
- `commit-msg`: refuses a header that is not a Conventional Commit, or is over
  100 characters.
- `pre-push`: refuses updates to the remote default branch, and scans the new
  commits for secrets again.

The scripts are in `git_hooks/`. Apple's `/usr/bin/git` ignores the config, so
`git_template.local/hooks/` runs the same scripts through thoughtbot's template
wrappers. A repo cloned before the template was set up needs `git init` once.

    git-hooks-check ~/code/github.com/jasonelston/*/   # report gaps per repo
    git_hooks/test-hooks.sh                            # run the hook tests

To override a refusal once, rerun the command with `--no-verify`.
