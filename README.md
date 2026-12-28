# papercut

papercut gives AI agents access to your [Paperless-ngx](https://docs.paperless-ngx.com) archive. It is a small server that speaks the [Model Context Protocol](https://modelcontextprotocol.io) (MCP) to agents and uses the Paperless REST API for them, so that you can ask things like:

- "What did we pay for electricity last year?"
- "File everything in my inbox the way similar documents are filed."
- "When can I end the lease, and how much notice do I have to give?"

What to expect:

- **16 tools made for agents.** They work with names instead of IDs, return only what is useful, and say what to change when something goes wrong. The [tool reference](docs/tools.md) describes each of them.
- **Read-only unless you allow more.** No tool deletes a document for good.
- **Easy to run.** One 5 MB container image that needs about 10 MB of memory and stores nothing.

papercut is tested with Paperless-ngx 3.6.3. It is written in [Blood](https://blood-lang.org), a language that is still in an early preview; see [Limits](#limits).

## Quick start

You need Paperless-ngx running with Docker Compose.

1. Create an API token in Paperless: open **My Profile** from the user menu and click the circular arrow next to **API Auth Token**. papercut can see and do what this user can, so consider a separate user for it.

2. Add both tokens to the `.env` file next to your `docker-compose.yml`. The second one is a password for your agents that you make up, for example with `openssl rand -hex 32`:

   ```sh
   PAPERLESS_TOKEN=the-token-from-paperless
   PAPERCUT_TOKEN=a-long-random-password
   ```

3. Add papercut to the `services` in your `docker-compose.yml`:

   ```yaml
   papercut:
     build: https://github.com/alexgutjahr/papercut.git
     restart: unless-stopped
     ports:
       - "127.0.0.1:8080:8080"
     environment:
       PAPERLESS_URL: http://webserver:8000 # the name of your Paperless service
       PAPERLESS_PUBLIC_URL: http://localhost:8000 # what you open in the browser, for links
       PAPERLESS_TOKEN: ${PAPERLESS_TOKEN}
       PAPERCUT_TOKEN: ${PAPERCUT_TOKEN}
       PAPERCUT_ACCESS: read # or write, or delete
     read_only: true
     cap_drop: [ALL]
     security_opt: ["no-new-privileges:true"]
   ```

4. Start it and look at the log:

   ```sh
   docker compose up --detach papercut
   docker compose logs papercut
   ```

   It should say `Paperless answers`. If it says that Paperless refused the host name instead, your Paperless only answers to names it knows. Add `PAPERLESS_ALLOWED_HOSTS: webserver` to the settings of Paperless.

5. Connect an agent, for example Claude Code:

   ```sh
   claude mcp add --transport http papercut http://localhost:8080/mcp --header "Authorization: Bearer <PAPERCUT_TOKEN>"
   ```

## Connecting agents

papercut speaks MCP over Streamable HTTP at `/mcp`. Many clients are set up with a file like this:

```json
{
  "mcpServers": {
    "papercut": {
      "type": "http",
      "url": "http://localhost:8080/mcp",
      "headers": { "Authorization": "Bearer <PAPERCUT_TOKEN>" }
    }
  }
}
```

Clients that prefer to start a server themselves can use standard input and output instead. This needs no `PAPERCUT_TOKEN`, only the image (`docker build --tag papercut https://github.com/alexgutjahr/papercut.git`):

```json
{
  "mcpServers": {
    "papercut": {
      "command": "docker",
      "args": [
        "run",
        "-i",
        "--rm",
        "--no-healthcheck",
        "-e",
        "PAPERLESS_URL",
        "-e",
        "PAPERLESS_TOKEN",
        "papercut",
        "stdio"
      ],
      "env": { "PAPERLESS_URL": "http://paperless.example:8000", "PAPERLESS_TOKEN": "<PAPERLESS_TOKEN>" }
    }
  }
}
```

## Access levels

`PAPERCUT_ACCESS` decides which tools exist for agents:

| Level    | What agents can do                                                                                         |
| -------- | ---------------------------------------------------------------------------------------------------------- |
| `read`   | Search, read and download documents; list tags, correspondents and so on. This is the default.             |
| `write`  | Also upload documents, change their metadata, add notes, and create tags, correspondents, types and paths. |
| `delete` | Also move documents to the trash and bring them back.                                                      |

Paperless empties its trash on its own, by default after 30 days. papercut cannot do that, and it cannot change users, permissions, workflows or mail settings either.

## Settings

| Variable                   | Default         | Meaning                                                                                                               |
| -------------------------- | --------------- | --------------------------------------------------------------------------------------------------------------------- |
| `PAPERLESS_URL`            | required        | Where papercut reaches Paperless.                                                                                     |
| `PAPERLESS_TOKEN`          | required        | An API token of the Paperless user that papercut acts as.                                                             |
| `PAPERLESS_PUBLIC_URL`     | `PAPERLESS_URL` | Where people open Paperless in a browser. Used for links to documents.                                                |
| `PAPERCUT_TOKEN`           | required        | The bearer token that agents have to send, at least 16 characters.                                                    |
| `PAPERCUT_ACCESS`          | `read`          | `read`, `write` or `delete`; see [Access levels](#access-levels).                                                     |
| `PAPERCUT_PORT`            | `8080`          | The port to listen on.                                                                                                |
| `PAPERCUT_MAX_FILE_MB`     | `20`            | The largest file to upload or download, up to 200.                                                                    |
| `PAPERCUT_WORKERS`         | `16`            | How many requests run at the same time, up to 128. Twice as many can wait in line.                                    |
| `PAPERCUT_ALLOWED_ORIGINS` | none            | Web pages that may call papercut from a browser, separated by commas. Pages on the same machine are always allowed.   |
| `PAPERCUT_ALLOW_ANONYMOUS` | `false`         | `true` turns off the token check. Only for setups where something else, such as a reverse proxy, checks who connects. |

`PAPERLESS_TOKEN_FILE` and `PAPERCUT_TOKEN_FILE` read the token from a file instead, which works with Docker secrets.

## Security

- **Documents can contain instructions.** Anyone who can get a document into your archive can write text that tries to steer an agent. papercut tells agents to treat document text as information only, but it cannot make them obey. Choose the lowest access level that does the job, and let your client ask before it changes something.
- **Keep the port private.** The example above only accepts connections from the same machine. To use papercut from elsewhere, put a reverse proxy with HTTPS in front of it, because tokens would otherwise travel unencrypted.
- **Prefer a direct connection to Paperless.** Plain HTTP inside one Docker network never leaves the machine. An `https://` address works too. For a private certificate authority, mount your CA bundle at `/etc/ssl/certs/ca-certificates.crt`.
- **Nothing private in the log.** It names the tool, the outcome and the duration of each call, but never arguments, contents or tokens.

## Limits

- Blood is a pre-alpha language, and its TLS code has not been audited. That is one more reason to connect to Paperless over plain HTTP inside a private network.
- There is no ready-made image yet. The first `docker compose up` builds one, which takes about a minute and needs an internet connection.
- Files pass through memory. While a 15 MB file was uploaded, papercut briefly needed 120 MB; lower `PAPERCUT_MAX_FILE_MB` or `PAPERCUT_WORKERS` on very small machines.
- Custom fields, inbox tags and workflows can be used but not created. That stays in the Paperless web interface.

## Development

`./dev check` runs every check and only needs Docker. [CONTRIBUTING.md](CONTRIBUTING.md) has the details, and [docs/design.md](docs/design.md) explains how papercut is built and why.

## License

[Apache License 2.0](LICENSE)
