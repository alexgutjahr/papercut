# Design

This document explains what papercut is meant to do, how it is built, and why.

## Goal

Agents should work with Paperless-ngx through MCP and never need its REST API. A tool for each of its about 100 endpoints would not achieve that, because the API is made for a web interface that knows its quirks:

- Everything refers to everything else by ID. Agents, like people, think in names.
- Lists contain the full text of each document unless told otherwise, which fills an agent's context quickly.
- Unknown filters are ignored, and so are empty ones. A mistake returns the wrong documents instead of an error.
- Setting tags or custom fields replaces all of them, so a careless update loses data.
- An upload is accepted before it is processed. Whether it worked only shows later, in a task.
- Errors come in at least five shapes, including HTML pages.

papercut therefore offers a small set of tools for the things people do with an archive: find, read, file, add, and throw away.

Out of scope are users and permissions, workflows, mail, saved views, share links, new custom fields, and deleting for good. These set up or endanger the archive, and are better done by a person in the web interface.

## Overview

```text
agent ──MCP──▶ server ──▶ gateway ──▶ tools ──▶ paperless ──▶ server ──REST──▶ Paperless-ngx
```

| Part             | Job                                                                                                    |
| ---------------- | ------------------------------------------------------------------------------------------------------ |
| `server`         | Everything that touches the outside world: HTTP and stdio, environment, clock, signals, REST requests. |
| `core/gateway`   | Who may call the endpoint, and the rules of the protocol.                                              |
| `core/tools`     | The tools: arguments, checks, results, and the list of tools per access level.                         |
| `core/paperless` | What to ask Paperless, how to turn names into IDs and back, and what its errors mean.                  |
| `core/reference` | Writes [the tool reference](tools.md) from the tool definitions.                                       |

`core` holds all decisions and has no permission to use the network, files, the clock or randomness. Blood checks that when it compiles. `server` is the thin layer that provides those things.

## Decisions

**Names instead of IDs.** Wherever a tag, correspondent or similar is expected, text is a name and a number is an ID. Names match exactly, apart from upper and lower case. An unknown name is an error, not a new tag, so typos do not litter the archive. If several objects share a name, the error lists their IDs.

**Changes are relative.** Tools add and remove tags and fields; there is no way to replace all of them by accident. For a single document, papercut reads the current values and writes the new set. A change made by someone else in the few milliseconds between is lost, because the API offers no protection against that. Bulk changes do not have this gap, but they wait in line behind uploads. So papercut uses them for a single document only when it has to: Paperless refuses to save a link to a document that has since been moved to the trash, even if only another custom field changes.

**Bulk changes need IDs.** The API also accepts a filter, and an empty filter means every document. papercut only sends explicit IDs, at most 100 at a time. Paperless makes the changes of one request one after the other and cannot undo them, so each has its own outcome in the result.

**Access levels remove tools.** With `read`, the tools that change something do not exist for the agent, rather than failing when called. The default is `read`. Deleting for good is not available at any level.

**One token on each side.** Agents authenticate to papercut with their own token and never see the one for Paperless. What papercut may do is limited twice: by its access level, and by the permissions of its Paperless user. What that user may not see is shown as private, and does not get in the way of the rest. Anyone who needs different permissions for different agents runs papercut twice.

**No state.** Every HTTP request is handled on its own, without sessions. A restart goes unnoticed, and memory does not grow with the number of clients. The price is that papercut cannot send messages on its own initiative, which none of the tools needs.

**Uploads wait.** `upload_document` waits up to 30 seconds by default for Paperless to finish, because the agent usually needs the new document's ID next. After that, or if it cannot see the task, it returns the task to check later. Not being able to watch is no error: Paperless has the file, and an agent that sees an error would send it again.

**Slow is fine, silent is not.** A transfer may take as long as the largest allowed file needs at 1 Mbit/s, and a minute more. A connection that stops in the middle of a message is closed after 30 seconds.

**Errors say who can fix them.** Some problems the agent can solve, such as an unknown name. Others need the operator, such as a wrong token, and some just need time. Each message says which one it is.

**One definition per tool.** The arguments of a tool are a Blood struct. The JSON schema, the validation and the reference all come from it, so they cannot disagree.

**A static binary in an empty image.** There is no shell and no package manager in the image, it runs without root and with a read-only file system, and there is little to keep up to date.

## Protocol

papercut supports MCP 2026-07-28, which has no handshake, and clients of the revisions 2025-06-18 and 2025-11-25, which do. It offers tools only: no prompts, resources or sampling.

The order of checks for HTTP requests matters. Origin, token and content type are checked before the body is read, so an unknown client cannot make papercut load a large upload into memory. The origin check stops web pages from reaching a papercut on the same machine through DNS rebinding.

Newer clients repeat the method and the name of the tool in headers, so that a proxy can filter by them. papercut compares these with the call it is about to run, so nothing can run under another name.

## Testing

[CONTRIBUTING.md](../CONTRIBUTING.md#tests) describes the three levels of tests.

Dependabot proposes new Paperless versions as pull requests. The end-to-end tests then show whether the API has changed in a way that matters, before anyone updates.

## Risks

- **Blood is a pre-alpha language** with frequent releases. The version is pinned by checksum, and updating it is a deliberate step. All decisions are in `core`, which uses little of the standard library.
- **Blood's TLS code has not been audited.** papercut recommends plain HTTP inside a private network, and logs a warning when it is configured with an `https://` address.
- **Documents can contain instructions for agents.** papercut labels document text as information. It cannot solve the problem, which is why it starts out read-only.

## Later, if needed

- Ready-made images on GitHub's container registry, so that nobody has to build papercut.
- OAuth, for clients that cannot send a fixed token.
