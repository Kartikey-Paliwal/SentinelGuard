#!/bin/sh
# M0.1 runtime verification probe for Chainguard Checks.
# POSIX sh. Continues after individual probe failures.
# Does not print credentials, tokens, or unrelated environment variables.

FAILED=0
WORKDIR=/var/tmp/m0-runtime-probe
mkdir -p "$WORKDIR"

record_failure() {
  FAILED=1
}

run_probe() {
  label=$1
  shift
  out_file="$WORKDIR/stdout"
  err_file="$WORKDIR/stderr"
  : > "$out_file"
  : > "$err_file"

  "$@" >"$out_file" 2>"$err_file"
  rc=$?

  echo "PROBE: $label"
  echo "COMMAND: $*"
  echo "EXIT: $rc"
  echo "STDOUT:"
  cat "$out_file"
  echo "STDERR:"
  cat "$err_file"
  echo "END_PROBE: $label"
  echo

  if [ "$rc" -ne 0 ]; then
    record_failure
  fi

  return "$rc"
}

resolve_rev() {
  git rev-parse "$1" 2>/dev/null || true
}

check_object() {
  name=$1
  sha=$2

  echo "OBJECT: $name"
  if [ -z "$sha" ]; then
    echo "STATUS: unresolved"
    echo "EXIT: 1"
    echo
    record_failure
    return 1
  fi

  echo "SHA: $sha"
  run_probe "E.git cat-file -e $name" git cat-file -e "${sha}^{commit}"
}

echo "M0.1 runtime verification probe"
echo "PWD=$(pwd)"
echo

# A. Python
run_probe "A.python3 --version" python3 --version

# B. Git
run_probe "B.git --version" git --version

# C. Chainguard base revision presence. Never guess a SHA.
echo "PROBE: C.CHAINGUARD_BASE_REVISION"
if [ "${CHAINGUARD_BASE_REVISION+set}" = "set" ] && [ -n "$CHAINGUARD_BASE_REVISION" ]; then
  echo "STATUS: present"
  echo "VALUE: $CHAINGUARD_BASE_REVISION"
  echo "EXIT: 0"
  BASE_AVAILABLE=1
else
  if [ "${CHAINGUARD_BASE_REVISION+set}" = "set" ]; then
    echo "STATUS: set-but-empty"
  else
    echo "STATUS: missing"
  fi
  echo "VALUE:"
  echo "EXIT: 1"
  BASE_AVAILABLE=0
  record_failure
fi
echo "END_PROBE: C.CHAINGUARD_BASE_REVISION"
echo

# D. Git revision relationships, each independent.
run_probe "D.git rev-parse HEAD" git rev-parse HEAD
HEAD_SHA=$(resolve_rev HEAD)

run_probe "D.git rev-parse HEAD^1" git rev-parse "HEAD^1"
HEAD1_SHA=$(resolve_rev "HEAD^1")

run_probe "D.git rev-parse HEAD^2" git rev-parse "HEAD^2"
HEAD2_SHA=$(resolve_rev "HEAD^2")

# E. Git object availability. Only test revisions that actually resolved.
echo "PROBE: E.git object availability"
echo

if [ "$BASE_AVAILABLE" -eq 1 ]; then
  check_object "CHAINGUARD_BASE_REVISION" "$CHAINGUARD_BASE_REVISION"
else
  echo "OBJECT: CHAINGUARD_BASE_REVISION"
  echo "STATUS: skipped-missing-base"
  echo "EXIT: 1"
  echo
  record_failure
fi

check_object "HEAD" "$HEAD_SHA"
check_object "HEAD^1" "$HEAD1_SHA"
check_object "PR_HEAD_HEAD^2" "$HEAD2_SHA"

echo "END_PROBE: E.git object availability"
echo

# F. Diff against the documented base revision and the test-merge HEAD.
echo "PROBE: F.git diff --name-status CHAINGUARD_BASE_REVISION HEAD"
if [ "$BASE_AVAILABLE" -eq 1 ]; then
  run_probe "F.git diff --name-status" git diff --name-status "$CHAINGUARD_BASE_REVISION" HEAD
else
  echo "STATUS: skipped-missing-base"
  echo "COMMAND: git diff --name-status \"\$CHAINGUARD_BASE_REVISION\" HEAD"
  echo "EXIT: 1"
  echo "STDOUT:"
  echo "STDERR: CHAINGUARD_BASE_REVISION is missing; diff was not run"
  echo
  record_failure
fi
echo "END_PROBE: F.git diff --name-status CHAINGUARD_BASE_REVISION HEAD"
echo

if [ "$FAILED" -ne 0 ]; then
  echo "PROBE_RESULT: FAIL"
  exit 1
fi

echo "PROBE_RESULT: PASS"
exit 0
