<!--
SPDX-FileCopyrightText: The ilaro Authors
SPDX-License-Identifier: 0BSD
-->

# ilaro

The tools that run [tik](https://github.com/metio/tik)'s agent sessions: they start, end and list the session of a ticket, share a machine's cores between builds, and open and merge the pull requests of tickets.

*ilaro* is Esperanto for a set of tools.

## Status

The repository is new and holds no tool yet. Releases will be signed archives that a machine installs at a pinned digest.

## Development

Tools come from [breto](https://github.com/metio/breto):

```sh
breto run ci-local   # the checks to run before a push
breto run ci-full    # every check, the long-running ones included
```

## License

[0BSD](LICENSE)
