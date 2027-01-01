# actions

GitHub Actions shared by the builds of our apps. The Canonical repo is
`viktor/actions` on Forgejo; `ViktorBarzin/actions` on GitHub is its mirror,
and workflows use it from there.

## release

Gives a master build its semver release. It computes the next `vX.Y.Z` from
the commit messages since the last release (`feat:` bumps the minor, `fix:`
the patch, `!` or `BREAKING CHANGE:` the major) with
[svu](https://github.com/caarlos0/svu), and releases at least a patch when no
commit asks for one, so every master build has its own version. It pushes the
tag to the Canonical Forgejo repo, because the next mirror sync wipes a tag
pushed to GitHub. A commit that is already released keeps its version, so a
re-run of the same build releases nothing new.

```yaml
  build:
    # One master release at a time per repo: two builds would compute the
    # same version, and the second tag push would fail.
    concurrency: { group: release-${{ github.repository }}, cancel-in-progress: false }
    outputs:
      image_tag: ${{ steps.release.outputs.version }}
    steps:
      - uses: actions/checkout@v6
      - id: release
        if: github.ref == 'refs/heads/master'
        uses: ViktorBarzin/actions/release@v1.1.0
        with:
          forgejo-token: ${{ secrets.FORGEJO_GIT_TOKEN }}
      - uses: docker/build-push-action@v7
        with:
          tags: |
            ghcr.io/viktorbarzin/<app>:${{ steps.release.outputs.version }}
```

Outputs: `version` (`X.Y.Z`, the image tag the deploy sets) and `tag`
(`vX.Y.Z`). Input `forgejo-repo` defaults to `viktor/<GitHub repo name>`. A
repo kept only on GitHub leaves out `forgejo-token`: the tag goes to GitHub,
and the job needs `permissions: contents: write`.

Tests: `release/test.sh` runs the script against a local bare repo.
