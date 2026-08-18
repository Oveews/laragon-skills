---
name: laragon
description: Use when working with a local Laragon dev stack on Windows - creating or debugging .test sites, switching PHP versions, editing Apache/nginx vhosts, connecting to MySQL/PostgreSQL/Redis/Memcached, using composer/wp-cli/node from the install, reading Mailpit, running WordPress/wp-cli locally, or when a local site returns 404/500/connection-refused. Triggers on "laragon", ".test site", "local vhost", "which php is apache using", "C:\laragon".
---

# Laragon

Laragon is a Windows local dev stack: a GUI supervisor over a web server, databases
and caches, plus a PHP toolchain, all kept as plain versioned folders under `bin\`.

**Do not assume what a given install contains.** See "Reading an unfamiliar install".

**Its CLI is one verb.** Everything else is done by editing files under
`%laragon_root%\etc` and reloading, or by invoking the install's binaries directly.
Do not look for `laragon db`, `laragon site`, or `laragon php` — they do not exist.

```
%laragon_root%\laragon reload          # reload active web server
%laragon_root%\laragon reload apache
%laragon_root%\laragon reload nginx
```

### `%laragon_root%` is usually not set

The official docs describe `%laragon_root%` as an environment variable. In practice
Laragon exports it only inside its own bundled terminal. In cmd, PowerShell, Git Bash,
or an IDE terminal it is typically **undefined**, and `%laragon_root%\laragon reload`
silently becomes `\laragon reload`. Resolve it before use:

```bash
LARAGON="${laragon_root:-/c/laragon}"     # bash: fall back to the default install
```

```powershell
$Laragon = if ($env:laragon_root) { $env:laragon_root } else { "C:\laragon" }
```

Verify with `test -x "$LARAGON/laragon.exe"` before relying on it.

Undocumented verbs (`start`, `stop`, `ssl`, `enable`) exist in the binary but have no
stable contract — prefer file edits + `reload`, or the tray GUI, over relying on them.

## Orientation: always verify before advising

Versions and the active PHP change. Read the current state rather than assuming:

```bash
cat "$LARAGON/VERSION.txt"
ls "$LARAGON/bin/php"                                    # installed PHP versions
grep FcgidWrapper "$LARAGON/etc/apache2/fcgid.conf"      # PHP Apache actually runs
php -v                                                         # PHP the CLI runs (can differ!)
ls "$LARAGON/etc/apache2/sites-enabled"                   # active vhosts
netstat -ano | grep LISTENING | grep -E ':(80|443|3306|5432|6379|1025|8025|11211)\b'
```

Or run the bundled audit, which does all of the above plus dead-path and vhost checks:

```bash
powershell -ExecutionPolicy Bypass -File scripts/doctor.ps1
```

It is read-only, prints no secrets, and exits non-zero on a real failure.

Further reading:

- `references/stack.md` — layout, ports, auth defaults, config file map
- `references/wordpress.md` — wp-cli, wp_mail/Mailpit, multisite, imported databases

## Directory model

| Path | Role |
|---|---|
| `www\<name>` | site root → served at `http://<name>.test` |
| `etc\apache2\sites-enabled\auto.<host>.conf` | **generated** vhosts — do not hand-edit |
| `etc\apache2\sites-enabled\*.conf` (non-`auto.`) | your own vhosts — safe to edit |
| `etc\apache2\fcgid.conf` | which PHP binary Apache executes |
| `etc\nginx\sites-enabled\` | nginx equivalent (only live when nginx is the active server) |
| `bin\<tool>\<tool>-<version>\` | all tooling, versioned — mixed provenance, see below |
| `bin\laragon\utils\` | Laragon's own helpers: `sqlite3.exe`, `curl.exe`, `openssl`, `telnet.exe`, `hosts.js`, `SendSignal*.exe` — easy to miss |
| `data\` | database data dirs |
| `usr\laragon.ini` | preferences, document-root list — **contains secrets, never paste wholesale** |

## Reading an unfamiliar install

`bin\` is not a product inventory. It is three layers that look identical on disk:

1. **Shipped** with the distribution — and Laragon has editions (a lite build carries
   little more than Apache/MySQL/PHP; a full build carries much more).
2. **Quick-added** through the GUI, sourced from `usr\packages.conf`. That file is the
   catalog of what *this* install can fetch, and it is user-editable.
3. **Hand-installed** — a folder someone dropped into `bin\` themselves. Nothing
   records this. wp-cli is a common example; it is not in the stock catalog.

Consequences for advice:

- Never say "Laragon comes with X". Say "this install has X", after listing `bin\`.
- A tool's presence in `usr\packages.conf` does **not** mean it is installed, and its
  absence does **not** mean it is unavailable — the user may have added it by hand.
- A version outside the catalog's range is a strong hint of a manual install, which
  means updates will not be managed for it and its folder name may not follow the
  usual convention.

```bash
ls "$LARAGON/bin"                                        # what is actually here
grep -oE '^[*]?[A-Za-z0-9._-]+=' "$LARAGON/usr/packages.conf"   # what can be quick-added
```

## Version-pinned paths rot silently

Every tool folder carries its version in the name, so **any** config that points at a
Laragon binary hardcodes a version:

```
C:\laragon\bin\php\php-8.4.14-nts-Win32-vs17-x64\php.exe
```

When that PHP is upgraded the old directory is removed and every external reference
breaks — silently, because editors and language servers usually just fall back to a
default instead of erroring. Check these when a tool "stops seeing" PHP or node:

- IDE settings (`php.validate.executablePath`, `nodejs.path`, interpreter paths)
- injected terminal `PATH` entries
- CI configs, `.bat` wrappers, scheduled tasks
- `etc\apache2\fcgid.conf` itself

Audit by testing existence of each configured path, not by reading it. A path that
looks plausible and a path that exists are different things.

## The rule that causes most confusion

`auto.*.conf` files are regenerated by Laragon from the contents of `www\`.
Editing them works until the next regeneration, then your change vanishes.
To customise a vhost permanently, create a **separate** non-`auto.` conf file in
`sites-enabled\` and let it take precedence, or turn off AutoVirtualHosts.

Auto-generation is smart about framework layout: a project containing `public\`
gets `DocumentRoot` pointed at `www\<name>\public` automatically.

## Common tasks

**New site** — create the folder, reload, open. Laragon writes the vhost and the
hosts entry itself:

```bash
mkdir -p "$LARAGON/www/awesome"
echo '<?php phpinfo();' > "$LARAGON/www/awesome/index.php"
"$LARAGON/laragon" reload
start http://awesome.test
```

**Switching PHP for the web server** — two places, both in `etc\apache2\fcgid.conf`:
`FcgidWrapper` (the `php-cgi.exe` path) and the `FcgidInitialEnv PATH` entry. Change
both to the same version dir, then `laragon reload apache`. This does *not* change the
CLI `php` — that comes from the Windows PATH and is switched via the tray menu.
A version mismatch between web and CLI is a frequent source of "works in the browser,
fails in artisan" bugs; check both.

**Run a specific PHP without switching** — invoke it by absolute path:

```bash
"$LARAGON/bin/php/php-8.5.9-nts-Win32-vs17-x64/php.exe" -v
```

**Databases, mail, caches** — see `references/stack.md` for ports and default
credentials, and for the adminer/phpMyAdmin aliases served by Apache.

## Debugging order for a broken .test site

1. Is the web server actually listening on 80? (`netstat`, above)
2. Does `sites-enabled\auto.<host>.conf` exist, and is its `DocumentRoot` the path you expect?
3. Was the config changed without a `laragon reload`?
4. Does `C:\Windows\System32\drivers\etc\hosts` have the entry? (needs admin to write)
5. Check the Apache error log under `bin\apache\httpd-*\logs\`.
6. 500 with a blank page → PHP fatal; run the entry script under the *same* PHP
   binary from `fcgid.conf` to see the real error.

## Secrets

`usr\laragon.ini` stores third-party tokens (e.g. the ngrok auth token) in plaintext.
Never include its raw contents in a commit, an artifact, a paste, or a bug report.
Read the specific key you need and quote nothing else.
