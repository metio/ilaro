<!--
SPDX-FileCopyrightText: The ilaro Authors
SPDX-License-Identifier: 0BSD
-->

# ilaro

The tools that run [tik](https://github.com/metio/tik)'s agent sessions: they start, end and list the session of a ticket, share a machine's cores between builds, and open and merge the pull requests of tickets.

*ilaro* is Esperanto for a set of tools.

## What a release contains

Every [release](https://github.com/metio/ilaro/releases) is named by the time it was made, such as `2026.12.31120000`, and has three files:

| File | Content |
|---|---|
| `ilaro-<version>.tar.gz` | the tools |
| `SHA256SUMS` | the SHA-256 digest of the archive |
| `SHA256SUMS.bundle` | the [cosign](https://github.com/sigstore/cosign) signature of `SHA256SUMS` |

The archive holds one directory, `ilaro-<version>/`, with `bin/`, `LICENSE` and `README.md`. The tools in `bin/` are shell scripts for macOS and Linux:

| Tool | What it does |
|---|---|
| `tik-rerun-mini` | starts the failed, cancelled and timed-out workflow runs of a pull request again, once per workflow and head, when the ticket's diagnosis permits it |

The comment at the top of each tool describes its arguments and exit codes.

## What a release does not contain

`tik-rerun-mini` needs these on the machine:

- `tik-claude-mini` in `~/.local/share/metio/bin`
- `gh` and `jq` on `PATH`
- `lockf`, which macOS has, or `flock`, which Linux has in util-linux
- the GitHub tokens `read-token` and `rerun-token`, each with mode 0600, in the directory `~/.local/state/metio/github` with mode 0700

## Verify and install a release

These commands need `gh` and `cosign`. They download the latest release, check its signature and its digest, and unpack it only when both checks pass. On Linux, write `sha256sum` in place of `shasum -a 256`:

```sh
version=$(gh release view --repo metio/ilaro --json tagName --jq .tagName) &&
  gh release download "$version" --repo metio/ilaro --dir "ilaro-$version" &&
  cd "ilaro-$version" &&
  cosign verify-blob --bundle SHA256SUMS.bundle \
    --certificate-identity https://github.com/metio/ilaro/.github/workflows/release.yml@refs/heads/main \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com \
    SHA256SUMS &&
  shasum -a 256 --check SHA256SUMS &&
  tar -xzf "ilaro-$version.tar.gz"
```

The tools are then in `ilaro-<version>/bin` of the current directory; put that directory on `PATH`, or copy the tools to one that is.

The signature proves that the release workflow on the branch `main` of this repository built these bytes. It does not say that anybody reviewed them, so a machine should pin the version and the digest of a release somebody has read.

## Development

The tools for development come from [breto](https://github.com/metio/breto), which also runs the checks:

- `breto run ci-local` runs the checks a push needs: the lints and the test of every tool.
- `breto run ci-full` runs what CI runs: `ci-local` and `test-package`.
- `breto run test` runs the test of every tool.
- `breto run test-package` packs the last commit as a release does and tests the unpacked tools.

To add a tool, put an executable file in `bin/` and its test in `tests/<tool>.test.sh`. The test takes the path of the tool as its argument. Everything in `bin/` ships with the next release, and a tool without a test fails `breto run test`.

A merge to `main` that changes a shipped file, the packing script or the release workflow makes a release.

## License

[0BSD](LICENSE)
