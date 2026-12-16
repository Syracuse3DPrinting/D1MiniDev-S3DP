#!/usr/bin/env bash
# Refuse AI attribution in commit messages and pull request text, and commits made with a
# personal email address where a noreply one is expected.
#
#   attribution-check.sh --commit-msg FILE     one commit message (the commit-msg hook)
#   attribution-check.sh --identity            the address git would commit with right now
#   attribution-check.sh --commits REV...      every commit `git rev-list REV...` names
#   attribution-check.sh --pre-push            the ref lines git feeds a pre-push hook on stdin
#   attribution-check.sh --text FILE           any text, such as a pull request body (- is stdin)
#   attribution-check.sh --strip FILE          print the text with attribution lines removed
#   attribution-check.sh --files               list tracked files that carry attribution shapes
#   attribution-check.sh --ci                  a GitHub Actions run (reads the event from env)
#
# Exit 0 clean, 1 attribution or a wrong address found, 2 used wrongly.
#
# Only the shapes tools actually write are matched: a co-author trailer naming an assistant, a
# "Generated with/by <assistant>" line, a session link. Code that calls a model API, a CLAUDE.md
# file, or prose that mentions an assistant by name does not match.
#
# The address rule covers your own commits only: a commit whose author or committer name is
# this clone's user.name must use an address matching the pattern below. Other people's
# commits are never judged. Change the pattern per clone with
#   git config attribution.email-pattern '<extended regex>'      ('.' turns the rule off)
# An address listed in attribution.old-email (any number of values, usually global) is refused
# under any name, which is how a retired address is counted in old history.
set -uo pipefail

AGENTS='Claude|Anthropic|Copilot|Codex|OpenAI|ChatGPT|Gemini|Cursor|Devin|Aider|Windsurf|Cline'
PATTERN="^[[:space:]>*-]*Co-Authored-By:.*(${AGENTS})"
PATTERN+="|Generated (with|by) \\[?(${AGENTS}|an? AI([^a-z]|\$)|AI([^a-z]|\$))"
PATTERN+='|claude\.(ai|com)/(code|claude-code)'
PATTERN+='|^[[:space:]>*-]*Claude-Session:'
PATTERN+='|noreply@anthropic\.com'
PATTERN+='|chatgpt\.com/codex'
DEFAULT_EMAIL='(@users\.noreply\.github\.com|^noreply@github\.com)$'

die() { echo "attribution-check: $*" >&2; exit 2; }

email_pattern() {
  local p
  p=$(git config --get attribution.email-pattern 2>/dev/null) || p=""
  printf '%s' "${p:-$DEFAULT_EMAIL}"
}

# Prints the offending lines of the text on stdin; succeeds when there are any.
bad_lines() { grep -Ein -- "$PATTERN"; }

check_text() {  # $1 file or -, $2 what to call it
  local found
  if [ "$1" = "-" ]; then found=$(bad_lines); else found=$(bad_lines < "$1"); fi
  [ -z "$found" ] && return 0
  {
    echo "AI attribution in $2:"
    printf '%s\n' "$found" | sed 's/^/  line /'
    echo "Remove it: no co-author trailer for an assistant, no \"Generated with\" line, no session link."
  } >&2
  return 1
}

check_identity() {
  local email pat
  email=$(git var GIT_COMMITTER_IDENT 2>/dev/null | sed -E 's/^.*<([^>]*)>.*$/\1/')
  pat=$(email_pattern)
  [ -z "$email" ] && return 0
  printf '%s' "$email" | grep -Eiq -- "$pat" && return 0
  {
    echo "This clone would commit with an address that is not a noreply one."
    echo "Set it:  git config user.email '<id>+<login>@users.noreply.github.com'"
    echo "(GitHub shows yours under Settings, Emails.)"
  } >&2
  return 1
}

check_commits() {  # rev-list arguments
  local revs sha rc=0 me pat old body an ae cn ce
  revs=$(git rev-list "$@" 2>/dev/null) || die "git rev-list $* failed"
  me=$(git config --get user.name 2>/dev/null) || me=""
  pat=$(email_pattern)
  # Addresses this machine has retired, under whatever name they were used:
  #   git config --global --add attribution.old-email someone@example.com
  old=$(git config --get-all attribution.old-email 2>/dev/null) || old=""
  for sha in $revs; do
    body=$(git log -1 --format=%B "$sha")
    if printf '%s\n' "$body" | grep -Eiq -- "$PATTERN"; then
      echo "$sha attribution: $(printf '%s\n' "$body" | grep -Ei -m1 -- "$PATTERN" | cut -c1-80)"
      rc=1
    fi
    IFS=$'\037' read -r an ae cn ce < <(git log -1 --format='%an%x1f%ae%x1f%cn%x1f%ce' "$sha")
    if [ -n "$old" ] && printf '%s\n%s\n' "$ae" "$ce" | grep -Fxiq -- "$old"; then
      echo "$sha address: made with an address this machine lists as retired"
      rc=1
    elif [ -n "$me" ] && {
           { [ "$an" = "$me" ] && ! printf '%s' "$ae" | grep -Eiq -- "$pat"; } ||
           { [ "$cn" = "$me" ] && ! printf '%s' "$ce" | grep -Eiq -- "$pat"; }; }; then
      echo "$sha address: made as $me with an address that is not a noreply one"
      rc=1
    fi
  done
  return $rc
}

check_pre_push() {
  local zero=0000000000000000000000000000000000000000 rc=0 lref lsha rref rsha
  while read -r lref lsha rref rsha; do
    [ -z "${lsha:-}" ] || [ "$lsha" = "$zero" ] && continue
    if [ "$rsha" != "$zero" ] && git cat-file -e "$rsha^{commit}" 2>/dev/null; then
      check_commits "$rsha..$lsha" || rc=1
    else
      check_commits "$lsha" --not --remotes || rc=1
    fi
  done
  if [ $rc -ne 0 ]; then
    echo "Push refused: the commits above carry AI attribution or a personal address." >&2
    echo "Reword or re-author them (git rebase -i, git commit --amend --reset-author), then push again." >&2
  fi
  return $rc
}

strip_text() {  # $1 file or -
  local src=$1
  [ "$src" = "-" ] && src=/dev/stdin
  # Drop the offending lines and any robot-emoji line that held only the tool's name, then
  # the blank lines and rules left dangling at the end.
  { grep -Eiv -- "$PATTERN" < "$src" || true; } | awk '
    { lines[NR] = $0 }
    END {
      n = NR
      while (n > 0 && lines[n] ~ /^[[:space:]]*(-{3,}|\*{3,}|_{3,})?[[:space:]]*$/) n--
      for (i = 1; i <= n; i++) print lines[i]
    }'
}

check_files() {
  # Advisory: a person has to read each hit. A statement about AI use that the owner asked
  # for, vendored code and this checker itself all match and are all fine.
  git grep -nIEi -e "$PATTERN" -- . ':!*.lock' ':!*lock.json' ':!*.min.*' ':!*.map' ':!*.svg'
  [ $? -eq 1 ]
}

check_ci() {
  local zero=0000000000000000000000000000000000000000 rc=0 base head
  if [ "${GITHUB_EVENT_NAME:-}" = "pull_request" ]; then
    printf '%s\n\n%s\n' "${PR_TITLE:-}" "${PR_BODY:-}" | check_text - "the pull request title or body" || rc=1
    base=${PR_BASE_SHA:-}; head=${PR_HEAD_SHA:-}
    if [ -n "$base" ] && [ -n "$head" ] && git cat-file -e "$head^{commit}" 2>/dev/null; then
      check_commits "$base..$head" || rc=1
    fi
    return $rc
  fi
  base=${PUSH_BEFORE:-}; head=${GITHUB_SHA:-HEAD}
  if [ -n "$base" ] && [ "$base" != "$zero" ] && git cat-file -e "$base^{commit}" 2>/dev/null; then
    check_commits "$base..$head" || rc=1
  elif [ -n "${DEFAULT_BRANCH:-}" ] && [ "${GITHUB_REF_NAME:-}" != "$DEFAULT_BRANCH" ] &&
       git rev-parse -q --verify "origin/$DEFAULT_BRANCH" >/dev/null; then
    check_commits "$head" --not "origin/$DEFAULT_BRANCH" || rc=1
  else
    check_commits -n 50 "$head" || rc=1     # a new or force-pushed default branch
  fi
  return $rc
}

mode=${1:-}
[ $# -gt 0 ] && shift
case "$mode" in
  --commit-msg)
    [ $# -eq 1 ] && [ -f "$1" ] || die "--commit-msg needs the message file"
    { grep -v '^#' "$1" || true; } | check_text - "the commit message" ;;
  --identity) check_identity ;;
  --commits) [ $# -ge 1 ] || die "--commits needs rev-list arguments"; check_commits "$@" ;;
  --pre-push) check_pre_push ;;
  --text) [ $# -eq 1 ] || die "--text needs a file or -"; check_text "$1" "the text" ;;
  --strip) [ $# -eq 1 ] || die "--strip needs a file or -"; strip_text "$1" ;;
  --files) check_files ;;
  --ci) check_ci ;;
  *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
