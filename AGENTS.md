# AGENTS.md

Instructions for AI coding agents working on this NethServer 8 module.

## NethServer skills

General NethServer conventions live in the agent skills of the
[NethServer/agents](https://github.com/NethServer/agents) repository:
module layout, actions and events, backup and restore, UI, Containerfiles,
commits, pull requests and releases. Install them in your agent as that
repository's README explains.

Load the matching skill before you start a task, for example
`nethserver-ns8-module` to change the module code, or `nethserver-admin`
to test it on an NS8 node. Do not copy the skills' rules into this file.

## Module instructions

Read [README.md](README.md) for what this module does, and how to install
and configure it.

Add here only the instructions specific to this module, that the skills
and the README do not cover. For example: the upstream application and
its quirks, the configuration attributes and where they are stored,
external services, how to run the tests, known pitfalls.

## Unit tests

`unit-tests/` holds pytest tests of `imageroot/pypkg`. Run them like the
`test-pypkg.yml` workflow, in the Alpine image with the pinned Unbound:
`podman run --rm -v "$PWD:/src:Z" -w /src docker.io/library/alpine:<alpine_version> sh -c "apk add --no-cache python3 py3-pytest unbound~<unbound_version> drill && UNBOUND_REQUIRED=1 python3 -m pytest -v -p no:cacheprovider unit-tests"`,
with the versions of `build-images.sh`.

## Translations

Translations are made in this repository, without Weblate. A pull request that changes a UI text
or a document updates every language at the same time. English is the source.

- **UI**: every language in `ui/public/i18n/`. No key may be missing or empty.
- **Documentation**: `README.<lang>.md` and `docs/<lang>/`, for `fr`, `es`, `it` and `de`.
  All the pages of `docs/` are translated.
- Keep Mermaid diagrams, code blocks, commands and parameter names in English.
- Use the labels of the UI translation files, and the names the application shows in that language.
- Keep the language line under the title of each page. A new page gets one too.
