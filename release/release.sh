#!/usr/bin/env bash
# Give the checked-out commit its semver release: the next vX.Y.Z after the
# newest tag, from conventional commits (feat: minor, fix: patch, "!" or
# BREAKING CHANGE: major), and at least a patch when no commit asks for one,
# so every release has its own version. The tag goes to RELEASE_REMOTE, the
# Canonical Forgejo repo: tags pushed to the GitHub mirror are wiped by the
# next mirror sync. A repo kept only on GitHub tags its origin instead.
#
# A commit that already carries a vX.Y.Z tag keeps it, so a re-run releases
# the same version. A push the remote refuses (another build took the
# version first) fails the release; the caller's concurrency group keeps two
# master builds of one repo from racing.
#
# In:  RELEASE_REMOTE  URL of the Canonical repo (with credentials); unset
#                      for a repo whose Canonical copy is on GitHub: the tag
#                      then goes to the checkout's origin (the workflow needs
#                      permissions: contents: write)
#      GITHUB_OUTPUT   file the outputs are appended to
# Out: version=X.Y.Z (image tag), tag=vX.Y.Z (git tag)
set -euo pipefail

SVU_VERSION=3.4.1
SVU_SHA256=7ee8c91998c15109130638dc661a912d5f426e2f8642f6f6c04e6502be920770 # svu_3.4.1_linux_amd64.tar.gz

RELEASE_REMOTE=${RELEASE_REMOTE:-origin}
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is not set}"

# Actions' checkout defaults to one commit with no tags; svu needs the
# history back to the last release and every tag, and Forgejo's tags are the
# complete set.
if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
  git fetch --quiet --unshallow "$RELEASE_REMOTE" HEAD
fi
git fetch --quiet --force "$RELEASE_REMOTE" '+refs/tags/*:refs/tags/*'

tag=$(git tag --points-at HEAD --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1 || true)
if [ -n "$tag" ]; then
  echo "HEAD is already released as $tag"
else
  svu=$(command -v svu || true)
  if [ -z "$svu" ]; then
    dir=$(mktemp -d)
    curl -fsSL -o "$dir/svu.tgz" "https://github.com/caarlos0/svu/releases/download/v$SVU_VERSION/svu_${SVU_VERSION}_linux_amd64.tar.gz"
    echo "$SVU_SHA256  $dir/svu.tgz" | sha256sum -c --quiet -
    tar -xzf "$dir/svu.tgz" -C "$dir" svu
    svu=$dir/svu
  fi
  # Only vX.Y.Z tags are releases: svu stops at any other tag it cannot
  # parse (archive/old-master, v2), and finds no base when none matches.
  if git tag --list 'v[0-9]*.[0-9]*.[0-9]*' | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
    tag=$("$svu" next --always --tag.pattern 'v[0-9]*.[0-9]*.[0-9]*')
  else
    tag=v0.0.1
  fi
  git tag "$tag" HEAD
  git push --quiet "$RELEASE_REMOTE" "refs/tags/$tag"
  echo "released $tag"
fi

echo "tag=$tag" >>"$GITHUB_OUTPUT"
echo "version=${tag#v}" >>"$GITHUB_OUTPUT"
