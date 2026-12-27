#!/usr/bin/env bash
# Exercises git_hooks/ and bin/git-hooks-check in throwaway repos.
# Usage: git_hooks/test-hooks.sh
# Everything happens in a temporary folder with a fake HOME and a fake global
# git config, so the real ~/.gitconfig and ~/.git_template are never touched.
# gitleaks is replaced by a stand-in that flags AWS-style key ids, so this tests
# the wiring and exit-code handling, not gitleaks' own detection.
set -u
repo=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/home/.git_template/hooks" "$scratch/stub-bin" "$scratch/git-only-bin"
ln -s "$repo/git_hooks" "$scratch/home/.git_hooks"
ln -s "$repo/git_template.local" "$scratch/home/.git_template.local"
cp -L "$HOME"/.git_template/hooks/* "$scratch/home/.git_template/hooks/"
# Homebrew installs gitleaks beside git, so a PATH without gitleaks needs its
# own folder holding only git.
ln -s "$(command -v git)" "$scratch/git-only-bin/git"
no_gitleaks_path="$scratch/git-only-bin:/usr/bin:/bin"
apple_git=/usr/bin/git

# Like gitleaks, the stand-in reads only added lines, so unstaging a secret
# does not trip it.
cat > "$scratch/stub-bin/gitleaks" <<'EOF'
#!/bin/sh
case " $* " in
  *" --staged "*) content=$(git diff --cached) ;;
  *) log_opts=$(printf '%s\n' "$@" | sed -n 's/^--log-opts=//p')
     content=$(eval "git log -p $log_opts") || exit 1 ;;
esac
if printf '%s' "$content" | grep -Eq '^\+.*AKIA[0-9A-Z]{16}'; then
  echo "Finding: aws-access-token REDACTED"
  exit 1
fi
exit 0
EOF
chmod +x "$scratch/stub-bin/gitleaks"

export HOME=$scratch/home
export GIT_CONFIG_GLOBAL=$HOME/.gitconfig GIT_CONFIG_NOSYSTEM=1
export PATH="$scratch/stub-bin:$PATH"
unset CLAUDECODE CLAUDE_PROJECT_DIR
cat > "$GIT_CONFIG_GLOBAL" <<EOF
[user]
	name = Test
	email = test@example.com
[init]
	defaultBranch = main
	templateDir = $HOME/.git_template
[advice]
	detachedHead = false
EOF
# The real gitconfig.local also holds credentials and aliases, so copy only the
# hook entries under test.
git config --file "$repo/gitconfig.local" --get-regexp '^hook\.' |
  while read -r key value; do git config --file "$GIT_CONFIG_GLOBAL" "$key" "$value"; done

passed=0 failed=0
expect() {
  want=$1 label=$2
  shift 2
  if output=$("$@" 2>&1); then got=ok; else got=fail; fi
  if [ "$got" = "$want" ]; then
    passed=$((passed + 1)); printf 'PASS  %s\n' "$label"
  else
    failed=$((failed + 1)); printf 'FAIL  %s (wanted %s, got %s)\n%s\n' "$label" "$want" "$got" "$output"
  fi
}
expect_output() {
  pattern=$1 label=$2
  shift 2
  output=$("$@" 2>&1)
  if printf '%s' "$output" | grep -Eq "$pattern"; then
    passed=$((passed + 1)); printf 'PASS  %s\n' "$label"
  else
    failed=$((failed + 1)); printf 'FAIL  %s (no match for %s)\n%s\n' "$label" "$pattern" "$output"
  fi
}

expect_silent() {
  label=$1
  shift
  output=$("$@" 2>&1)
  if [ -z "$output" ]; then
    passed=$((passed + 1)); printf 'PASS  %s\n' "$label"
  else
    failed=$((failed + 1)); printf 'FAIL  %s (expected no output)\n%s\n' "$label" "$output"
  fi
}
count_refusals() {
  "$@" 2>&1 | grep -c '^own-repo pre-commit:'
}

new_repo() {
  git init -q "$1"
  git -C "$1" remote add origin "$2"
}
fake_key='AKIA''ABCDEFGHIJKLMNOP'

own=$scratch/own
new_repo "$own" https://github.com/jasonelston/demo.git
git init -q --bare "$scratch/remote.git"
git -C "$own" config remote.origin.pushurl "$scratch/remote.git"

echo "--- pre-commit"
echo one > "$own/a.txt"; git -C "$own" add a.txt
expect ok   "first commit may create main" git -C "$own" commit -qm "chore: start"
echo two >> "$own/a.txt"; git -C "$own" add a.txt
expect fail "second commit on main is refused" git -C "$own" commit -qm "feat: two"
expect_output 'Override once' "human gets the --no-verify override" git -C "$own" commit -qm "feat: two"
expect_output 'Do not bypass' "Claude gets the do-not-bypass line" env CLAUDECODE=1 git -C "$own" commit -qm "feat: two"
git -C "$own" switch -q -c feat/work
expect ok   "commit on a feature branch passes" git -C "$own" commit -qm "feat: two"
printf '<<<<<<< HEAD\nx\n=======\ny\n>>>>>>> other\n' > "$own/conflict.txt"; git -C "$own" add conflict.txt
expect fail "conflict markers are refused" git -C "$own" commit -qm "fix: conflict"
git -C "$own" rm -q --cached conflict.txt; rm "$own/conflict.txt"
printf 'Title\n=======\n' > "$own/heading.md"; git -C "$own" add heading.md
expect ok   "a lone ======= (Markdown heading) passes" git -C "$own" commit -qm "docs: heading"
head -c 2097152 /dev/zero > "$own/big.bin"; git -C "$own" add big.bin
expect fail "a new 2 MiB file is refused" git -C "$own" commit -qm "chore: big"
git -C "$own" rm -q --cached big.bin; rm "$own/big.bin"
echo "key=$fake_key" > "$own/creds.txt"; git -C "$own" add creds.txt
expect fail "a staged secret is refused" git -C "$own" commit -qm "chore: creds"
expect fail "gitleaks missing fails closed" env PATH="$no_gitleaks_path" git -C "$own" commit -qm "chore: creds"
git -C "$own" rm -q --cached creds.txt; rm "$own/creds.txt"

echo "--- commit-msg"
echo 3 >> "$own/a.txt"; git -C "$own" add a.txt
expect fail "free-form message is refused" git -C "$own" commit -qm "Update a"
expect fail "unknown type is refused" git -C "$own" commit -qm "feature: a"
expect fail "header over 100 chars is refused" git -C "$own" commit -qm "fix: $(printf 'x%.0s' $(seq 1 100))"
expect ok   "scoped breaking type passes" git -C "$own" commit -qm "feat(api)!: drop v1"
printf '# comment line from the template\n\nfix(a): from file\n' > "$scratch/msg"
echo 4 >> "$own/a.txt"; git -C "$own" add a.txt
expect ok   "comment lines before the header are skipped" git -C "$own" commit -q --cleanup=strip -F "$scratch/msg"
echo 5 >> "$own/a.txt"; git -C "$own" add a.txt
expect ok   "fixup! passes" git -C "$own" commit -q --fixup=HEAD
git -C "$own" switch -q -c side; git -C "$own" commit -q --allow-empty -m "test: side"
git -C "$own" switch -q feat/work; git -C "$own" commit -q --allow-empty -m "test: work"
expect ok   "git-generated merge message passes" git -C "$own" merge -q --no-ff --no-edit side

echo "--- pre-push"
git -C "$own" push -q origin main 2>/dev/null
expect ok   "first push may create main on an empty remote" true
expect ok   "pushing a feature branch passes" git -C "$own" push -q origin feat/work
git -C "$own" switch -q main
git -C "$own" commit -q --no-verify --allow-empty -m "chore: direct"
expect fail "pushing to an existing remote main is refused" git -C "$own" push -q origin main
git -C "$own" reset -q --hard origin/main
expect fail "deleting the remote main is refused" git -C "$own" push -q origin :main
git -C "$own" switch -q -c feat/leak
echo "key=$fake_key" > "$own/leak.txt"; git -C "$own" add leak.txt
git -C "$own" commit -q --no-verify -m "chore: leak"
expect fail "a --no-verify secret commit is caught at push" git -C "$own" push -q origin feat/leak
expect ok   "push --no-verify skips the guard (documented bypass)" git -C "$own" push -q --no-verify origin feat/leak

echo "--- repo that runs its own secret scan"
self_scanning=$scratch/self-scanning
new_repo "$self_scanning" https://github.com/jasonelston/project-unknown.git
git init -q --bare "$scratch/self-scanning-remote.git"
git -C "$self_scanning" config remote.origin.pushurl "$scratch/self-scanning-remote.git"
git -C "$self_scanning" commit -q --allow-empty -m "chore: start"
git -C "$self_scanning" push -q origin main 2>/dev/null
echo "key=$fake_key" > "$self_scanning/creds.txt"; git -C "$self_scanning" add creds.txt
expect fail "commit on main is still refused" git -C "$self_scanning" commit -qm "chore: creds"
git -C "$self_scanning" switch -q -c feat/work
expect fail "free-form message is still refused" git -C "$self_scanning" commit -qm "Add creds"
expect ok   "a staged secret is left to the repo's own scan" git -C "$self_scanning" commit -qm "chore: creds"
echo "other=$fake_key" >> "$self_scanning/creds.txt"; git -C "$self_scanning" add creds.txt
expect ok   "commit passes without gitleaks installed" env PATH="$no_gitleaks_path" git -C "$self_scanning" commit -qm "chore: more creds"
printf '<<<<<<< HEAD\nx\n=======\ny\n>>>>>>> other\n' > "$self_scanning/conflict.txt"; git -C "$self_scanning" add conflict.txt
expect fail "conflict markers are still refused" git -C "$self_scanning" commit -qm "fix: conflict"
git -C "$self_scanning" rm -q --cached conflict.txt; rm "$self_scanning/conflict.txt"
head -c 2097152 /dev/zero > "$self_scanning/big.bin"; git -C "$self_scanning" add big.bin
expect fail "a new 2 MiB file is still refused" git -C "$self_scanning" commit -qm "chore: big"
git -C "$self_scanning" rm -q --cached big.bin; rm "$self_scanning/big.bin"
expect ok   "pushed secret commits are left to the repo's own scan" git -C "$self_scanning" push -q origin feat/work
expect ok   "push passes without gitleaks installed" env PATH="$no_gitleaks_path" git -C "$self_scanning" push -q origin feat/work:feat/copy
git -C "$self_scanning" switch -q main
git -C "$self_scanning" commit -q --no-verify --allow-empty -m "chore: direct"
expect fail "pushing to an existing remote main is still refused" git -C "$self_scanning" push -q origin main
ssh_clone=$scratch/ssh-clone
new_repo "$ssh_clone" git@github.com:jasonelston/project-unknown.git
git -C "$ssh_clone" commit -q --allow-empty -m "chore: start"
git -C "$ssh_clone" switch -q -c feat/work
echo "key=$fake_key" > "$ssh_clone/creds.txt"; git -C "$ssh_clone" add creds.txt
expect fail "another URL for the same repo is still scanned" git -C "$ssh_clone" commit -qm "chore: creds"

echo "--- scope and coverage"
other=$scratch/other
new_repo "$other" https://github.com/snugco/demo.git
echo "key=$fake_key" > "$other/x.txt"; git -C "$other" add x.txt; git -C "$other" commit -qm "seed"
echo y >> "$other/x.txt"; git -C "$other" add x.txt
expect ok   "repo owned by someone else is left alone" git -C "$other" commit -qm "Update on main"
husky=$scratch/husky
new_repo "$husky" git@github.com:jasonelston/husky-demo.git
git -C "$husky" commit -q --allow-empty -m "chore: start"
git -C "$husky" config core.hooksPath .husky
expect fail "guard runs when core.hooksPath points at a missing .husky" git -C "$husky" commit -q --allow-empty -m "feat: x"
mkdir "$husky/.husky"; printf '#!/bin/sh\necho repo-hook-ran\n' > "$husky/.husky/pre-commit"; chmod +x "$husky/.husky/pre-commit"
git -C "$husky" switch -q -c feat/x
expect_output 'repo-hook-ran' "repo's own husky hook still runs after the guard" git -C "$husky" commit --allow-empty -m "feat: x"
git -C "$own" worktree add -q "$scratch/own-wt" -b feat/wt
echo 6 >> "$scratch/own-wt/a.txt"; git -C "$scratch/own-wt" add a.txt
expect fail "guard runs in a linked worktree" git -C "$scratch/own-wt" commit -qm "bad message"
expect ok   "-c core.hooksPath=/dev/null does not skip the guard" bash -c "! git -C '$own' -c core.hooksPath=/dev/null commit -q --allow-empty -m 'bad message' 2>/dev/null"
git -C "$own" switch -q main
expect_output '^1$' "git 2.56 runs the guard once, not again from the template" count_refusals git -C "$own" commit -q --allow-empty -m "feat: x"
expect_output '^1$' "Apple git $($apple_git version | awk '{print $3}') runs the guard once, through the template fallback" count_refusals "$apple_git" -C "$own" commit -q --allow-empty -m "feat: x"
echo leak > "$own/apple.txt"; echo "key=$fake_key" >> "$own/apple.txt"; git -C "$own" switch -q feat/work; git -C "$own" add apple.txt
expect fail "Apple git: a staged secret is refused through the fallback" "$apple_git" -C "$own" commit -qm "chore: apple"
git -C "$own" rm -q --cached apple.txt; rm "$own/apple.txt"
expect fail "Apple git: a free-form message is refused through the fallback" "$apple_git" -C "$own" commit -q --allow-empty -m "Update stuff"

echo "--- git-hooks-check"
check=$repo/bin/git-hooks-check
expect ok   "check passes on a guarded repo" "$check" "$own"
expect_output 'skip \(origin owner: snugco\)' "check skips a repo owned by someone else" "$check" "$other"
git -C "$husky" config core.hooksPath .missing
expect_output 'missing .*\.missing' "check reports a core.hooksPath that points nowhere" "$check" "$husky"
git -C "$husky" config --unset core.hooksPath
git -C "$own" config hook.own-repo-pre-push.enabled false
expect_output 'pre-push guard is disabled' "check reports a guard disabled in one repo" "$check" "$own"
git -C "$own" config --unset hook.own-repo-pre-push.enabled
expect_silent "session-start is silent on a guarded repo" env CLAUDE_PROJECT_DIR="$own" "$check" --session-start
expect_output 'gitleaks is not installed' "session-start reports a missing gitleaks" env CLAUDE_PROJECT_DIR="$own" PATH="$no_gitleaks_path" "$check" --session-start
expect_silent "session-start is silent outside Jason's repos" env CLAUDE_PROJECT_DIR="$other" "$check" --session-start
rm "$HOME/.git_template.local"
expect_output 'older than 2.54 skips' "check reports a missing old-git fallback" "$check" "$own"
ln -s "$repo/git_template.local" "$HOME/.git_template.local"
pre_template=$scratch/pre-template
git init -q --template= "$pre_template"
git -C "$pre_template" remote add origin https://github.com/jasonelston/old-clone.git
expect_output 'hooks/pre-commit is missing.*init' "check reports a repo cloned before the template (the dotfiles case)" "$check" "$pre_template"
git -C "$pre_template" init -q
expect ok   "re-running git init installs the template wrappers" "$check" "$pre_template"
expect_output '^1$' "after git init, Apple git runs the guard in that repo" count_refusals bash -c "git -C '$pre_template' commit -q --allow-empty -m 'chore: start' && '$apple_git' -C '$pre_template' commit -q --allow-empty -m 'feat: x'"

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
