# Contributing

Everything runs in containers, so Docker is all you need. `./dev` lists the tasks.

## Every change

1. Run `./dev fmt` to format, and `./dev docs` if you changed a tool.
2. Run `./dev check`. It takes a few seconds once the toolbox image is built, and `./dev hooks` makes git run it before each commit.
3. Run `./dev e2e` if you changed how papercut talks to Paperless or to agents. It takes about a minute.

Pull requests run both on GitHub, the end-to-end tests on x86-64 and on ARM.

## Tests

A change in behavior comes with a test.

- **Unit tests** sit next to the code in `*_tests.blood`. They are deterministic, because `core` [cannot reach the outside world](docs/design.md#overview). Paperless is played by a script (`paperless.Api.Script`) that expects exact requests in an exact order.
- **End-to-end tests** in `e2e/tests` use every tool against a real Paperless-ngx, as a user with the permissions that the [README](README.md#a-separate-paperless-user) lists. Paperless ignores filters it does not know, so a new search filter needs a search there whose result would be different without it.
- The **MCP conformance suite** runs as part of `./dev e2e`. `e2e/conformance/expected-failures.yaml` lists the checks that do not apply to papercut.

## Checks

| Files                      | Formatter                            | Linters                                                                                                                                                                  |
| -------------------------- | ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Blood                      | none yet, see below                  | the compiler, `blood lint` (advice counts as an error) and its search for dead code                                                                                      |
| Shell scripts              | [shfmt](https://github.com/mvdan/sh) | [ShellCheck](https://www.shellcheck.net)                                                                                                                                 |
| Dockerfiles                | [dprint](https://dprint.dev)         | [hadolint](https://github.com/hadolint/hadolint)                                                                                                                         |
| GitHub workflows           | dprint                               | [actionlint](https://github.com/rhysd/actionlint), [zizmor](https://docs.zizmor.sh) for security                                                                         |
| Markdown, YAML, JSON, TOML | dprint                               | [lychee](https://lychee.cli.rs) for links between our own documents                                                                                                      |
| All files                  | none                                 | [editorconfig-checker](https://editorconfig-checker.github.io), [typos](https://github.com/crate-ci/typos), [gitleaks](https://github.com/gitleaks/gitleaks) for secrets |

All of them are pinned by checksum in the `Dockerfile`, so a check gives the same result everywhere.

Blood has no formatter so far ([anomalyco/blood#1166](https://github.com/anomalyco/blood/issues/1166)). Until it does, `.editorconfig` covers whitespace and reviews cover the rest.

Not used, on purpose:

- **Image scanners** such as Trivy: the image holds one static binary and no packages, so there is nothing for them to look up.
- **markdownlint and yamlfmt**: dprint already covers both formats.
- **Hook managers** such as Lefthook: the only hook is one line long.

## Adding a tool

Add it to the `Tool` enum in `core/tools/tool.blood`. The compiler then points out everything that is missing: access level, description, schemas and handler. After that, `./dev docs` adds it to the reference.

## Updating dependencies

Dependabot updates the pinned images, actions and the conformance suite. Three downloads need a manual update of version and checksums in the `Dockerfile`: Blood, dprint and typos. For Blood, also change `toolchain` in `workspace.blood` and run `./dev shell`, then `blood pkg lock`.
