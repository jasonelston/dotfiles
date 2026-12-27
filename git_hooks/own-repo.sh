# Shared by the personal git hooks in ~/.git_hooks. Sourced, never run.
# POSIX sh, so the same files also work when the thoughtbot template wrappers
# source them on a machine whose git is older than 2.54.
#
# The hooks act only where origin is github.com/jasonelston, so work clones and
# third-party clones keep whatever rules their owners set.

own_repo_owner=jasonelston
hook_name="own-repo $(basename "$0")"

origin_owner() {
  git config --get remote.origin.url |
    sed -nE 's#^([a-z+]+://)?([^@/]+@)?github\.com[:/]([^/]+)/.*#\3#p' |
    tr '[:upper:]' '[:lower:]'
}

is_own_repo() {
  [ "$(origin_owner)" = "$own_repo_owner" ]
}

default_branches() {
  origin_default=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)
  echo "main master ${origin_default#origin/}"
}

is_default_branch() {
  case " $(default_branches) " in
    *" $1 "*) return 0 ;;
  esac
  return 1
}

# Claude Code sets CLAUDECODE=1 in its shell. The agent is told not to bypass,
# because it has done so before (anthropics/claude-code#40117); Jason gets the
# one-off override instead.
refuse() {
  {
    echo "$hook_name: $1"
    echo "  Fix: $2"
    if [ "${CLAUDECODE:-}" = 1 ]; then
      echo "  Do not bypass this hook (--no-verify, -c core.hooksPath, -c hook.*.enabled). If the fix is not yours to make, stop and ask Jason."
    else
      echo "  Override once: rerun the command with --no-verify."
    fi
  } >&2
  exit 1
}

# project-unknown runs its own pinned gitleaks, so a scan here with the
# Homebrew version would repeat that work with a different version.
repo_with_own_secret_scan=https://github.com/jasonelston/project-unknown.git

runs_own_secret_scan() {
  [ "$(git config --get remote.origin.url)" = "$repo_with_own_secret_scan" ]
}

# Fails closed: an unscanned change is the case the scan exists to stop.
require_gitleaks() {
  command -v gitleaks >/dev/null 2>&1 ||
    refuse "gitleaks is not installed, so this change cannot be scanned for secrets." "brew install gitleaks"
}
