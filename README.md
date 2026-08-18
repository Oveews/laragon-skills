# laragon-skills

An [agent skill](https://code.claude.com/docs/en/skills) for driving a local
[Laragon](https://laragon.org) stack on Windows — creating and debugging `.test`
sites, switching PHP versions, and finding the config files that actually control
things.

Unofficial and community-maintained. Not affiliated with the Laragon project.

## Why a skill and not an MCP server

Laragon's documented CLI is a single verb:

```
%laragon_root%\laragon reload [apache|nginx]
```

Everything else is local binaries plus filesystem conventions. There is no protocol
to wrap, no auth to broker, and no connection to hold open — so an MCP server here
would be a JSON-RPC shim around commands the agent can already run, costing tokens
in every session and buying nothing.

The gap an agent actually has with Laragon is *knowledge*, not access: which PHP
binary Apache is really executing, which vhost files are regenerated behind your
back, what's listening where. That is what this skill supplies.

It is also plain markdown, so it loads in any harness that can read a directory.

## Contents

```
laragon/
  SKILL.md              # CLI surface, directory model, PHP switching, debug order
  references/
    stack.md            # ports, auth defaults, config file map
```

## Install

Claude Code, personal (all projects):

```bash
cp -r laragon ~/.claude/skills/
```

Per-project:

```bash
cp -r laragon .claude/skills/
```

Other harnesses: point them at `laragon/SKILL.md`. The YAML frontmatter carries the
name and the trigger description; the body is ordinary markdown.

## A few things it gets right that the docs don't cover

- **Apache runs PHP through mod_fcgid, not mod_php.** The active version is set by two
  lines in `etc\apache2\fcgid.conf`, and it is independent of the CLI `php` on your PATH.
  A mismatch is the usual cause of "works in the browser, fails in artisan."
- **`auto.*.conf` vhosts are regenerated.** Hand-edits survive until Laragon next rewrites
  them. Customise in a separate non-`auto.` file.
- **A `.test` hostname does not imply a path under `www\`.** `DocumentRootList` in
  `usr\laragon.ini` can point document roots anywhere on disk.
- **MySQL and Memcached bind to all interfaces**, and MySQL root has no password.
  Fine on a trusted network, less fine on cafe wifi.
- **PostgreSQL uses `trust` auth** — there is no password to get wrong.

## Accuracy

Ports, auth behaviour and config paths were verified against a running install
(logging into MySQL, reading `pg_hba.conf`, checking listening sockets) rather than
taken from documentation. Bundled version numbers are one machine's snapshot and are
labelled as such — the skill instructs the agent to re-read live state instead.

Corrections and additions welcome, particularly from nginx-primary setups, which are
covered more thinly here than the Apache path.

## License

MIT — see [LICENSE](LICENSE).
