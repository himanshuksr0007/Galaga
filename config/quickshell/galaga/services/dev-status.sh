#!/bin/sh
# dev-status.sh DIR -- the git piece's automatic status read (services/Dev).
# The caller sets the safe environment (fsmonitor, hooks, pager, signature
# checks, ext transport and credential helpers all overridden), so nothing
# the repo's own .git/config names can run. One thing cannot be overridden
# that way: filter drivers. git status runs a repo's clean/process filter,
# so when the repo itself (local or worktree scope -- an included file
# reports the scope that included it) defines one, status is skipped and
# only the branch lines are printed, marked guarded=1. The user's own
# global filters are theirs and do not trip the guard.
cd "$1" 2>/dev/null || exit 1
r=$(git rev-parse --show-toplevel 2>/dev/null) || exit 1
cd "$r" || exit 1
echo "root=$r"
echo "remote=$(git config --get remote.origin.url 2>/dev/null)"
if git config --show-scope --name-only --get-regexp '^filter\..*\.(clean|smudge|process)$' 2>/dev/null | grep -qE '^(local|worktree)'; then
    echo guarded=1
    echo "# branch.oid $(git rev-parse -q --verify HEAD 2>/dev/null)"
    echo "# branch.head $(git symbolic-ref -q --short HEAD 2>/dev/null || echo '(detached)')"
    u=$(git rev-parse --abbrev-ref '@{u}' 2>/dev/null) && echo "# branch.upstream $u" &&
        git rev-list --left-right --count 'HEAD...@{u}' 2>/dev/null | { read -r a b; echo "# branch.ab +$a -$b"; }
else
    # --ignore-submodules: a submodule's own config is never entered
    git status --porcelain=v2 -b --ignore-submodules=dirty 2>/dev/null
fi
echo "stash=$(git stash list 2>/dev/null | wc -l)"
echo "log=$(git log -1 --format='%s|%cr' 2>/dev/null)"
