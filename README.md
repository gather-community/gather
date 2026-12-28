# Gather

The App for Community - https://info.gather.coop

## Platform

Ruby on Rails applications are best developed and run on Linux, Unix, or Mac OS. Development is also possible, though not recommended, on Windows. See the [Rails website](http://rubyonrails.org/) for more information.

Gather is a Ruby on Rails application with some client-side JavaScript for dynamic view elements. HTML is rendered server-side. [SCSS](http://sass-lang.com/) is used for styling.

Development is supported on Linux and macOS. Windows is not supported.

## Quick Start

The easiest way to get started is with VS Code and Dev Containers:

1. Install [Docker](https://www.docker.com/) and [VS Code](https://code.visualstudio.com/)
2. Install the [Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers)
3. Clone and open the project:
   ```bash
   git clone https://github.com/gather-community/gather.git
   code gather
   ```
4. When prompted, click "Reopen in Container" (or run `Dev Containers: Reopen in Container` from the command palette)
5. Once the container is built, run:
   ```bash
   mise setup
   ```

## Host Setup for Claude Code & GitHub (Dev Container)

The dev container wires up the Claude Code extension and the `gh` CLI using credentials and environment variables that live on your **host** machine, forwarded in via `devcontainer.json`. Docker reads these when the container is built or started, so set them up _before_ you "Reopen in Container" — otherwise the build fails on a missing bind-mount source, or the integration comes up silently unauthenticated.

This is the only manual host setup required. SSL certificate trust and the Docker network are configured automatically by `.devcontainer/setup.sh` (it runs on the host as `initializeCommand`), and `*.gatherdev.org` resolves to `127.0.0.1` via public DNS — none of that needs your attention. Skip this whole section if you don't use Claude Code or `gh` inside the container; the app itself runs without any of it.

### Claude Code

| Host item                                          | Purpose                                                                                                                                                                                                                |
| -------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `~/.claude/.gather-devcontainer.credentials.json`  | Claude credentials for this dev container, kept separate from your host `~/.claude/.credentials.json`. **The file must exist before the first container start** — Docker creates a _directory_ in its place if it's missing, which breaks Claude Code. |
| `~/.claude/projects` (directory)                   | Persists Claude conversation memory per project across container rebuilds.                                                                                                                                              |

Create the placeholder file and directory once (Claude Code populates the credentials on first login):

```bash
mkdir -p ~/.claude/projects
touch ~/.claude/.gather-devcontainer.credentials.json
```

### GitHub (`gh` CLI via GitHub App)

Inside the container, `gh` authenticates with a short-lived GitHub App installation token (minted by `bin/gh-token`, wired into a shell wrapper by `.devcontainer/post-create.sh`). It needs the App's ID and private key from the host:

| Host env var                     | Purpose                                                                                                                                                          |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `GITHUB_GATHER_AI_APP_ID`        | The GitHub App's numeric ID (exposed in the container as `GITHUB_APP_ID`).                                                                                        |
| `GITHUB_GATHER_AI_APP_KEY_PATH`  | Absolute path to the App's private-key `.pem` file on the host; bind-mounted to `~/.ssh/github-bot-key.pem`. **The file must exist** or the container build fails on the missing mount source. |

Add to your host shell profile (e.g. `~/.zshrc`):

```bash
export GITHUB_GATHER_AI_APP_ID=123456
export GITHUB_GATHER_AI_APP_KEY_PATH="$HOME/.ssh/gather-github-app.pem"
```

Get the App ID and download a private key from the GitHub App's settings page (ask a maintainer for access). After exporting these and rebuilding the container, `gh` commands authenticate automatically.

### Optional: Discourse (forum announcements)

Only needed if you use `bin/post_announcement` to post to the support forum. These host env vars are forwarded into the container — set them in your host shell profile if you need them:

```bash
export DISCOURSE_BASE_URL=https://support.forum.gather.coop
export DISCOURSE_BOT_API_KEY=...
export DISCOURSE_BOT_USERNAME=Gather_Bot
export DISCOURSE_ANNOUNCEMENTS_CATEGORY_ID=...
```

## System Dependencies

We recommend using [mise](https://mise.jdx.dev/) for managing tool versions and running configuration tasks. The project includes a `mise.toml` that installs Ruby, Node.js, and other required tools automatically.

### Required Tools

| Tool                       | Purpose             |
| -------------------------- | ------------------- |
| Ruby (see `.ruby-version`) | Application runtime |
| Node.js (see `.nvmrc`)     | JavaScript tooling  |
| libvips 8.8+               | Image processing    |

### Optional Tools

| Tool        | Purpose                                                           |
| ----------- | ----------------------------------------------------------------- |
| Docker      | Only required if using the repo's `compose.yml` for data services |
| Mailcatcher | Email testing. Runs as a Docker service, and dev mail goes there by default. If you run it locally instead (`gem install mailcatcher`), set `smtp.address: localhost` in `config/settings.local.yml`. |
| Mailman 3   | Mailing list integration (see below)                              |

## Setup Stages

Run individual setup stages with:

```bash
mise deps    # Check dependencies
mise conf    # Generate configuration
mise data    # Setup data services and database
mise ssl     # Configure SSL certificates
```

The `mise data` stage will create an admin user for development. If you need to reset the admin password later, run `mise data` again and select "Reset super admin password".

## Running the Application

1. **Start data services** (PostgreSQL, Redis, Elasticsearch):

   ```bash
   docker compose up -d
   ```

   If you're using your own data services, ensure they're running and configured in `config/database.yml` and `config/settings.local.yml`. The `mise data` task will attempt to start Docker Compose services if it can't connect to the configured hosts.

2. **Run tests** to verify everything is working:

   ```bash
   bundle exec rspec
   ```

3. **Start the application**:
   ```bash
   bin/dev           # Start Rails server with foreman
   bin/delayed_job run  # Start background job processor (separate terminal)
   ```
   Job logs go to `log/development.log`. The `log/delayed_job.log` file contains only initialization and job state information.

## Running Multiple Dev Envs

Multiple clones of the repo (e.g. `gather1`, `gather2`) can run simultaneously on the same machine. Each gets its own isolated Docker network and database, named after the workspace folder.

Each new instance adds about 3 GB of memory. Ensure your Docker is configured to allow this. Mailman is kept small by default to help with this (see [Mailman 3 Setup](#mailman-3-setup)).

### How isolation works

The devcontainer joins a network named `<folder>-network` (e.g. `gather2-network`). Docker services started by `docker compose up -d` join the same network, so the devcontainer can reach them by hostname (`postgres`, `redis`, `elasticsearch`, `mailman-core`) without any host port bindings. Services in different instances are on separate networks and cannot see each other.

```
┌──────────────────────────────── Mac Host ──────────────────────────────────────────────┐
│                                                                                         │
│   Browser :3000 :3001 ◄── VS Code (process-detect)   :1080 :8000 ◄── Docker host bind  │
│             (one port per dev env)                     (opt-in, one dev env at a time)  │
│                          │                                │      │                       │
└──────────────────────────┼────────────────────────────────┼──────┼─────────────────── ─ ┘
                           │                                │      │
     ┌─────────────────────┼──── gather1-network ───────────┼──────┼─────────────────┐
     │                     │                                │      │                 │
     │  ┌──────────────────▼────────────────────┐  ┌───────▼──┐ ┌─▼───────────┐    │
     │  │        gather1 devcontainer            │  │mailcatch │ │ mailman-web │    │
     │  │   Rails :3000    Selenium :4444        │  │:1025/1080│ │    :8000    │    │
     │  └──────────────────────────────────────┘  └──────────┘ └─────────────┘    │
     │  postgres:5432  redis:6379  elasticsearch:9200  mailman-core:8001           │
     └───────────────────────────────────────────────────────────────────────────────┘

     ┌──────────────────────── gather2-network ─────────────────────────────────────────┐
     │                                                                                   │
     │  ┌──────────────────────────────────────┐  ┌──────────┐ ┌─────────────┐         │
     │  │        gather2 devcontainer           │  │mailcatch │ │ mailman-web │         │
     │  │   Rails :3001    Selenium :4444       │  │:1025/1080│ │    :8000    │         │
     │  └──────────────────────────────────────┘  └──────────┘ └─────────────┘         │
     │  postgres:5432  redis:6379  elasticsearch:9200  mailman-core:8001                │
     └─────────────────────────────────────────────────────────────────────────────────┘
```

All dev envs are symmetrical — no host port bindings for any service. The devcontainer is on the same Docker network, so services are reachable by hostname (`psql -h postgres`, `redis-cli -h redis`, etc.) from the devcontainer terminal without any host bindings.

**Rails** runs inside the devcontainer, on port 3000 by default. VS Code detects the process binding and forwards it to the same port on the host automatically (`remote.autoForwardPortsSource: "process"` in `devcontainer.json`).

### Setting up a secondary instance

Replacing N with a unique suffix of your choice, run:

```
git clone https://github.com/gather-community/gather.git gatherN
cd gatherN
code .
```

Inside the container, run:

```
mise setup
```

Then give the instance its own Rails port, so it doesn't clash with the others on the Mac. Pick one no other instance uses (e.g. 3001, 3002) and add it to `config/settings.local.yml`:

```yaml
url:
  port: 3001
```

`bin/dev` starts Thin on that port, and the app uses the same setting to build its URLs (`https://gatherdev.org:3001`). `mise conf` keeps it when it regenerates the file.

### Tearing down a dev env

To fully remove a dev environment and free up all its Docker resources, run from your Mac terminal in the project directory:

```bash
bin/teardown
```

This removes:

- All Docker Compose services and their data volumes (postgres, redis, elasticsearch, mailcatcher, mailman-\*)
- The devcontainer
- The gem bundle volume (`<name>-bundle`)
- The Docker network (`<name>-network`)
- The entire gatherN directory

### Checking for port conflicts

`bin/dev` checks automatically whether its port is already claimed before starting Rails. If another dev env owns it, you'll see which one and be told to stop it or pick a different port.

### Exposing sibling container UIs

Mailcatcher and the Mailman web UI are sibling containers — VS Code can't port-forward them. When you need to view one in a browser, run the command below. `bin/mailman-web` also starts the Mailman web UI, which is off by default.

```bash
bin/mailcatcher       # http://localhost:1080  (SMTP: localhost:1025)
bin/mailman-web       # http://localhost:8000
```

This recreates that container with a host port binding. If another dev env already has that port bound, the script will report which container owns it and how to stop it. Only one dev env can expose each service at a time.

To remove the binding when done:

```bash
bin/mailcatcher stop
bin/mailman-web stop
```

## Secrets & Configuration

Gather does not use Rails encrypted credentials. Secrets are managed through two files:

`config/settings.local.yml` (gitignored, generated by `mise conf` from the template at `config/templates/settings.local.yml`). Add any local overrides and secrets here.

Never commit secrets to the repository. When adding a new secret, document it with a blank value in `config/templates/settings.local.yml` (this file is checked in) so other developers know what to configure.

## Rails Console

When using the Rails console, set a tenant first:

```ruby
CH.tenant(1)  # Use Community ID 1
```

## Common Shortcuts

Short scripts in `bin/` for frequent tasks:

```bash
bin/c    # rails console
bin/db   # rails dbconsole (psql)
bin/dm   # db:migrate
bin/dr   # db:rollback (accepts STEP=n)
bin/dmr  # db:migrate:redo (accepts STEP=n)
```

## Caching

Caching is off by default in development. Enable temporarily with:

```bash
CACHE=1 rails server
```

## Linters

We use eslint, rubocop, and scss_lint. The CI system enforces these—PRs won't be approved until issues are resolved.

## Troubleshooting

### Elasticsearch 403 Errors

Reset and re-populate the index:

```bash
bin/rails search:reindex
```

## Texting (Telnyx) in Dev

Only required if working on texting setup. It's behind the `messaging` feature flag, and only US communities can set it up.

Telnyx has no sandbox for 10DLC registration, and every brand or campaign submitted to the real API is billed ($4.50 and $15). So in dev, Gather talks to a fake Telnyx instead ([lib/dev/telnyx_stub.ru](lib/dev/telnyx_stub.ru)). It keeps everything in memory and charges nothing. The Stripe side still runs, in test mode.

1. Start the fake Telnyx and leave it running:

   ```bash
   bin/telnyx-stub
   ```

2. Point dev at it in `config/settings.local.yml`, then restart the Rails server. (The program page's opt-in screenshots show placeholders in dev until the real ones are committed.)

   ```yaml
   telnyx:
     base_url: http://127.0.0.1:4010
   ```

3. Turn on the flag in the console: `FeatureFlag.find_or_create_by!(name: "messaging").update!(status: true)`.

4. Run a job worker (`bin/delayed_job run`). It submits the brand once the setup payment has gone through.

5. Setup charges the community's Gather subscription in Stripe, so the community needs an active one with a payment method (a test card such as 4242 4242 4242 4242). Follow the Texting link in the page footer (admins only) and fill in the setup form.

In dev, nothing checks pending registrations with Telnyx on a schedule. To have them checked, run:

```bash
bin/rails "jobs:enqueue[Messaging::AdvanceRegistrationsJob]"
```

### Test EINs

Like Stripe's test cards, these EINs make the fake Telnyx fail on purpose. Any other EIN succeeds: the brand is verified at once, and the campaign is approved 2 minutes after it's submitted. Set `TELNYX_STUB_DELAY` (seconds) when starting the fake to change the wait.

| EIN | What the fake Telnyx does | Where the registration ends up |
| --- | --- | --- |
| `00-0000001` | Refuses the brand (400) | Failed at once |
| `00-0000002` | Server error (500) on every brand request | Stays waiting while the job retries |
| `00-0000003` | Brand registration fails | Failed, with a reason |
| `00-0000004` | Brand OK, but the EIN isn't verified | Failed, with a reason |
| `00-0000005` | Brand pending for 2 minutes, then verified | Brand pending, then a normal campaign |
| `00-0000006` | Refuses the campaign (400) | Failed after the brand is accepted |
| `00-0000007` | Carriers reject the campaign after 2 minutes | Failed, with a reason |
| `00-0000008` | The Campaign Registry fails the campaign after 2 minutes | Failed, with a reason |

Once the campaign is approved, the next check buys the community a number from the fake Telnyx and links it to the campaign, which approves the registration and emails the admins. The fake has numbers in every area code except `555`. Request 555 to see the fallback to a number in the community's state.

The fake Telnyx sends no status webhooks, so `telnyx.public_key` can stay blank in dev. Real Telnyx sends them to `/telnyx/webhooks`, signed with the account's key (see [Telnyx::WebhooksController](app/controllers/telnyx/webhooks_controller.rb)).

### Starting over

To try setup again on the same community (with another test EIN, say), reset it:

```bash
bin/rails "dev:reset_texting[test-achok]"
```

This cancels the community's monthly texting package in Stripe and deletes its registration, package and texting ledger. It only runs in development with a Stripe test key.

If you run several dev envs, give each its own port with `TELNYX_STUB_PORT` and match it in `base_url`.

## Mailman 3 Setup

Only required if working on mailing list integration.

Mailman has two Docker containers in `docker-compose.yml`:

- **`mailman-core`** runs Mailman itself, including the REST API that Gather talks to. `mise data` (or `docker compose up -d`) starts it with the other services.
- **`mailman-web`** runs the Postorius and HyperKitty web UIs. Gather doesn't need it, so it's behind a compose profile and doesn't start unless you ask for it.

### Keeping Mailman small

Both images are x86-only, so on Apple Silicon they run under emulation, and each Mailman process uses 60–80 MB. A full Mailman uses about 1.15 GB per dev env, which adds up when you run several. So by default:

- **Only the REST API runs in `mailman-core`.** The mail-handling runners (`in`, `out`, `lmtp`, `pipeline`, `archive`, `digest` and so on) are turned off by [docker/mailman-core-rest-only.cfg](docker/mailman-core-rest-only.cfg). This brings `mailman-core` from about 940 MB to about 190 MB. Lists, members and settings all sync as usual. Mail Mailman generates (welcome notices, list posts) waits in its queue instead of being sent, but dev Mailman has no mail server to send it to anyway.
- **`mailman-web` is off.** That saves another 200 MB or so.

To run the full set of runners, for example to follow a post through Mailman's pipeline:

```bash
MAILMAN_REST_ONLY=false docker compose up -d --force-recreate mailman-core
```

Run the same command without `MAILMAN_REST_ONLY=false` to go back.

To start the web UI, use `bin/mailman-web` (which also exposes it on the Mac; see below) or `docker compose --profile mailman-web up -d`. Then run `mise data` to set the Postorius admin password: username `admin`, password `gather-mailman-dev`. Stop it again with `bin/mailman-web stop`.

### Inspecting list state (Postorius web UI)

Run `bin/mailman-web` first to start the web UI and bind port 8000, then `mise data` if you haven't set the admin password yet. Visit [http://localhost:8000/postorius/](http://localhost:8000/postorius/) and log in as `admin` / `gather-mailman-dev`. From here you can browse domains, lists, and memberships.

### Inspecting list state (REST API)

All REST API calls use HTTP Basic auth with `restadmin` / `restpass`. Run these from inside the devcontainer using `mailman-core` as the hostname (mailman-core has no host port binding, so these commands won't work from the Mac terminal).

```bash
# List all mailing lists
curl -u restadmin:restpass http://mailman-core:8001/3.1/lists

# Show a specific list (replace list@domain with the actual address)
curl -u restadmin:restpass http://mailman-core:8001/3.1/lists/list@domain

# Show all members of a list
curl -u restadmin:restpass "http://mailman-core:8001/3.1/lists/list@domain/roster/member?count=100&page=1"

# Show nonmembers (allowed senders) of a list
curl -u restadmin:restpass "http://mailman-core:8001/3.1/lists/list@domain/roster/nonmember?count=100&page=1"

# Show a specific membership by ID
curl -u restadmin:restpass http://mailman-core:8001/3.1/members/MEMBER_ID
```

### Making modifications (REST API)

```bash
# Add a member to a list
curl -u restadmin:restpass -X POST http://mailman-core:8001/3.1/members \
  -d "list_id=list.domain&subscriber=user@example.com&role=member&pre_verified=true&pre_confirmed=true&pre_approved=true"

# Update a membership (e.g. set moderation_action to accept)
curl -u restadmin:restpass -X PATCH http://mailman-core:8001/3.1/members/MEMBER_ID \
  -d "moderation_action=accept"

# Delete a membership
curl -u restadmin:restpass -X DELETE http://mailman-core:8001/3.1/members/MEMBER_ID

# Update list settings
curl -u restadmin:restpass -X PATCH http://mailman-core:8001/3.1/lists/list@domain/config \
  -d "advertised=false"
```

### Viewing logs

```bash
docker compose logs mailman-core      # Mailman core logs (REST API, delivery, errors)
docker compose logs mailman-web       # Postorius web UI logs
docker compose logs -f mailman-core   # Follow logs in real time
```

### Dropping into a shell

```bash
docker compose exec mailman-core bash
```

## VS Code

When using Dev Containers, extensions and settings are installed and configured automatically.

If working locally without a Dev Container, install these recommended extensions:

**Ruby/Rails:**

- `Shopify.ruby-lsp` - Ruby language server
- `Shopify.ruby-extensions-pack` - Ruby extensions pack
- `KoichiSasada.vscode-rdbg` - Ruby debugger
- `rubocop.vscode-rubocop` - RuboCop linting
- `aliariff.vscode-erb-beautify` - ERB formatting

**JavaScript/TypeScript:**

- `dbaeumer.vscode-eslint` - ESLint
- `esbenp.prettier-vscode` - Prettier formatting
- `marcoroth.stimulus-lsp` - Stimulus (Hotwire) support
- `bradlc.vscode-tailwindcss` - Tailwind CSS

**Utilities:**

- `hverlin.mise-vscode` - mise integration
- `ckolkman.vscode-postgres` - PostgreSQL client
- `ms-azuretools.vscode-docker` - Docker support
- `foxundermoon.shell-format` - Shell script formatting
- `timonwong.shellcheck` - Shell script linting
- `EditorConfig.EditorConfig` - EditorConfig support

**Recommended settings** (`.vscode/settings.json`):

```json
{
  "editor.tabSize": 2,
  "editor.formatOnSave": true,
  "editor.defaultFormatter": "esbenp.prettier-vscode",
  "[ruby]": {
    "editor.defaultFormatter": "Shopify.ruby-lsp"
  },
  "[erb]": {
    "editor.defaultFormatter": "aliariff.vscode-erb-beautify"
  },
  "[shellscript]": {
    "editor.defaultFormatter": "foxundermoon.shell-format"
  },
  "files.associations": {
    "*.html.erb": "erb"
  }
}
```

## Acknowledgements

This project is happily tested with BrowserStack!

[![Tested with BrowserStack](https://www.browserstack.com/images/layout/browserstack-logo-600x315.png)](https://www.browserstack.com)
