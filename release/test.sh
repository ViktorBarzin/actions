#!/usr/bin/env bash
# Tests for release.sh against a local bare repo standing in for Forgejo.
# Run: release/test.sh   (needs git; downloads svu once if it is not on PATH)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fail=0

# A fresh "Forgejo" remote and a clone of it, with commits given as messages.
setup() {
  rm -rf "$WORK/remote.git" "$WORK/clone"
  git init -q --bare -b master "$WORK/remote.git"
  git init -q -b master "$WORK/clone"
  git -C "$WORK/clone" remote add origin "$WORK/remote.git"
  git -C "$WORK/clone" config user.email t@t; git -C "$WORK/clone" config user.name t
}
commit() { git -C "$WORK/clone" commit -q --allow-empty -m "$1"; }
tag_remote() { git -C "$WORK/clone" tag "$1" "${2:-HEAD}"; git -C "$WORK/clone" push -q origin "refs/tags/$1"; git -C "$WORK/clone" tag -d "$1" >/dev/null; }

run() {
  local out="$WORK/out"; : >"$out"
  rc=0
  (cd "$WORK/clone" && GITHUB_OUTPUT="$out" RELEASE_REMOTE="$WORK/remote.git" "$HERE/release.sh") >"$WORK/log" 2>&1 || rc=$?
  version=$(sed -n 's/^version=//p' "$out"); tag=$(sed -n 's/^tag=//p' "$out")
}
check() { # name, expected, actual
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: want [$2] got [$3]"; cat "$WORK/log"; fail=1; fi
}
on_remote() { git -C "$WORK/remote.git" tag --list "$1" --points-at "$2" | grep -qx "$1" && echo yes || echo no; }

setup; commit "chore: start"
run; check "first release of an untagged repo is a patch" "0.0.1" "$version"
check "tag output carries the v" "v0.0.1" "$tag"
check "the tag is on the remote at HEAD" yes "$(on_remote v0.0.1 "$(git -C "$WORK/clone" rev-parse HEAD)")"

setup; commit "feat: a"; tag_remote v0.3.0; commit "feat: b"
run; check "feat bumps minor" "0.4.0" "$version"

setup; commit "feat: a"; tag_remote v0.3.0; commit "fix: b"
run; check "fix bumps patch" "0.3.1" "$version"

setup; commit "feat: a"; tag_remote v0.3.0; commit "docs: b"
run; check "a commit that asks for nothing still releases a patch" "0.3.1" "$version"

setup; commit "feat: a"; tag_remote v1.2.3
run; check "a re-run on a tagged commit reuses its version" "1.2.3" "$version"
check "and pushes no second tag" "v1.2.3" "$(git -C "$WORK/remote.git" tag --points-at "$(git -C "$WORK/clone" rev-parse HEAD)" | tr '\n' ' ' | sed 's/ $//')"

setup; commit "feat: a"; tag_remote v0.1.0; commit "fix: b"
git -C "$WORK/clone" push -q origin master
# The remote holds v0.2.0 on a commit the clone's tags do not know yet (the
# GitHub mirror lags Forgejo); the release must count it.
git clone -q "$WORK/remote.git" "$WORK/other"; git -C "$WORK/other" -c user.email=t@t -c user.name=t commit -q --allow-empty -m "feat: elsewhere"
git -C "$WORK/other" tag v0.2.0; git -C "$WORK/other" push -q origin refs/tags/v0.2.0; rm -rf "$WORK/other"
run; check "tags only the remote has count" "0.2.1" "$version"

setup; commit "feat: a"; tag_remote v0.1.0; commit "fix: b"; commit "fix: c"
git -C "$WORK/clone" push -q origin master
rm -rf "$WORK/shallow"; git clone -q --depth 1 "file://$WORK/remote.git" "$WORK/shallow"
out="$WORK/out"; : >"$out"
(cd "$WORK/shallow" && GITHUB_OUTPUT="$out" RELEASE_REMOTE="$WORK/remote.git" "$HERE/release.sh") >"$WORK/log" 2>&1 || true
check "a shallow checkout is deepened first" "0.1.1" "$(sed -n 's/^version=//p' "$out")"

setup; commit "feat: a"; tag_remote v0.1.0; commit "fix: b"
git -C "$WORK/clone" push -q origin master
# Another build already released v0.1.1 from a different commit.
git clone -q "$WORK/remote.git" "$WORK/other"; git -C "$WORK/other" reset -q --hard HEAD~1
git -C "$WORK/other" -c user.email=t@t -c user.name=t commit -q --allow-empty -m "fix: racer"
git -C "$WORK/other" tag v0.1.1; rm -rf "$WORK/racer.git"
# Make the racer's tag appear only at push time: a pre-receive hook refuses.
cat >"$WORK/remote.git/hooks/pre-receive" <<'EOF'
#!/bin/sh
while read old new ref; do [ "$ref" = refs/tags/v0.1.1 ] && { echo "tag taken" >&2; exit 1; }; done; exit 0
EOF
chmod +x "$WORK/remote.git/hooks/pre-receive"; rm -rf "$WORK/other"
run; check "a version another build took fails the release" "failed" "$([ "$rc" -ne 0 ] && echo failed || echo "succeeded with $version")"

# Tags that are not versions (archive/..., a bare "v2") are not releases.
setup; commit "feat: a"; tag_remote v0.3.0; tag_remote archive/old-master; tag_remote v2; commit "fix: b"
run; check "non-version tags are ignored" "0.3.1" "$version"

setup; commit "chore: start"; tag_remote archive/old-master; commit "fix: b"
run; check "a repo with only non-version tags starts at 0.0.1" "0.0.1" "$version"

# A repo whose Canonical copy is on GitHub: no RELEASE_REMOTE, so the tag
# goes to the checkout's own origin.
setup; commit "feat: a"; tag_remote v0.1.0; commit "fix: b"
out="$WORK/out"; : >"$out"; rc=0
(cd "$WORK/clone" && unset RELEASE_REMOTE && GITHUB_OUTPUT="$out" "$HERE/release.sh") >"$WORK/log" 2>&1 || rc=$?
check "without RELEASE_REMOTE the tag goes to origin" yes "$(on_remote v0.1.1 "$(git -C "$WORK/clone" rev-parse HEAD)")"

exit $fail
