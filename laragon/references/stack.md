# Laragon stack reference

Two kinds of fact live in this file, and they age very differently:

- **Stable** — install layout, config file locations, port assignments, auth defaults,
  and the auto-vhost conventions. These have held across Laragon releases and are safe
  to rely on.
- **Volatile** — the version numbers in the table below. They are one install's
  snapshot, recorded only to show the *shape* of `bin\<tool>\<tool>-<version>\`.
  Never quote them at a user. Read `ls bin/php` and friends instead.

Ports and credentials below were verified against a running install rather than copied
from documentation. Where a claim could not be verified it says so.

## Ports (verified listening)

| Port | Service | Bind |
|---|---|---|
| 80 | Apache (or nginx, whichever is active) | all interfaces |
| 443 | Apache SSL — `etc\apache2\httpd-ssl.conf` | all interfaces |
| 3306 | MySQL | all interfaces |
| 5432 | PostgreSQL | localhost only |
| 6379 | Redis | localhost only |
| 11211 | Memcached | all interfaces |
| 1025 | Mailpit SMTP | localhost only |
| 8025 | Mailpit web UI → http://localhost:8025 | all interfaces |

Only one of Apache/nginx binds 80 at a time. Which one is active is set in the tray
GUI and reflected in `usr\laragon.ini`.

## Default credentials

Laragon ships databases wide open for local use:

- **MySQL** — user `root`, **empty password** (verified by login, not assumed)
- **PostgreSQL** — user `postgres`, `trust` auth in `data\postgresql\pg_hba.conf` for
  local + `127.0.0.1/32` + `::1/128`. Under `trust` **no password is checked at all** —
  any string is accepted, and clients that require a non-empty password can send anything.
  Do not tell users "the password is postgres"; there isn't one.
- **Redis / Memcached** — no auth

These are development defaults on a workstation. They are only safe because 5432/6379
bind to localhost. Note that **3306 and 11211 bind to all interfaces** — on an untrusted
network that exposes a passwordless MySQL. Worth flagging to the user if they work from
cafes or shared wifi.

Point applications at `127.0.0.1` rather than `localhost` when a driver resolves
`localhost` to a named pipe or to IPv6 `::1` and fails.

## Tooling present on one install

Everything lives under `bin\<tool>\<tool>-<version>\`. This is **one machine's mix**,
not a product inventory — some shipped with the distribution, some were quick-added from
`usr\packages.conf`, some were installed by hand. Nothing on disk records which is which.
Read as an illustration of layout only; **your set and versions will differ**:

| Tool | Version |
|---|---|
| PHP | 8.5.6 / 8.5.7 / 8.5.8 / 8.5.9 — all NTS, vs17, x64 |
| MySQL | 8.4.3 |
| Apache | 2.4.66 (VS18, Win64) |
| nginx | 1.28.2 |
| Node | v24 |
| Python | 3.13 |
| PostgreSQL, Redis, Memcached, Mailpit, ngrok, cronical, git | single version each. PostgreSQL is quick-addable, so its presence says nothing about the edition |
| composer | `bin\composer\composer.bat` |
| wp-cli | `bin\wp-cli\wp.bat` (+ `wp-cli.phar`) |
| GUI clients | HeidiSQL, DBeaver, Notepad++, cmder |

**wp-cli is not part of stock Laragon.** It does not appear in `usr\packages.conf`, so
where present it was added by hand. Do not assume it exists; check `bin\wp-cli\`.

Shell gotcha: it ships as `wp.bat`. With `bin\wp-cli` on PATH, bare `wp` resolves in cmd
and PowerShell but **not** in Git Bash, which does not treat `.bat` as executable for a
bare name — use `wp.bat` there. `which wp` returning nothing in Git Bash therefore does
not mean wp-cli is missing; it is a false negative.

Under recent PHP, wp-cli's bundled `react/promise` emits a deprecation notice on every
invocation. Harmless, but it lands on stdout/stderr ahead of real output — strip it
before parsing wp-cli results.

## PHP wiring

PHP runs under Apache via **mod_fcgid**, not mod_php. `etc\apache2\mod_php.conf` is
present but disabled. The two lines that select the version live in
`etc\apache2\fcgid.conf`:

```apache
FcgidInitialEnv PATH "C:/laragon/bin/php/php-8.5.6-nts-Win32-vs17-x64;C:/Windows/system32;..."
FcgidWrapper "C:/laragon/bin/php/php-8.5.6-nts-Win32-vs17-x64/php-cgi.exe" .php
AddHandler fcgid-script .php
```

Both must point at the same version directory. `FcgidIOTimeout` is set very high
(36000s) so long-running scripts do not get cut off — do not diagnose a hang as a
fcgid timeout without checking this value.

## Apache config layout

`bin\apache\httpd-*\conf\httpd.conf` is the base config and pulls in the Laragon-managed
tree:

```apache
Listen 80
DocumentRoot "C:/laragon/www"
IncludeOptional "C:/laragon/etc/apache2/sites-enabled/*.conf"
```

Aliases in `etc\apache2\alias\` expose bundled web apps: `adminer.conf`,
`phpmyadmin.conf`, `phpmyadmin6.conf`, `redis.conf`, `memcached.conf`. These are
served off the default host, e.g. `http://localhost/adminer`.

### Generated vhost shape

```apache
<VirtualHost *:80>
    DocumentRoot "C:/laragon/www/<name>/public"
    ServerName <name>.test
    ServerAlias *.<name>.test
    <Directory "C:/laragon/www/<name>/public">
        AllowOverride All
        Require all granted
    </Directory>
</VirtualHost>
```

Note the wildcard `ServerAlias` — subdomains of a `.test` site resolve to the same
docroot without extra config, which is what makes multi-tenant local testing work.
Generated files carry only a `*:80` block; SSL is added when enabled via the GUI
(Menu > Apache > SSL), which is why 443 can be listening while an `auto.*.conf`
shows no 443 vhost.

## usr\ configuration files

| File | Purpose |
|---|---|
| `usr\laragon.ini` | preferences; `DocumentRootList` can hold **multiple** doc roots outside `www\`, so a site may not live under `C:\laragon\www` at all. Contains plaintext third-party tokens. |
| `usr\sites.conf` | Quick-app templates — `AutoCreateDatabase=true`, plus `WordPress=<tarball url>`, `Laravel=composer create-project ...`, `Symfony=...`. Add your own `Name=command %s` lines to extend the right-click "Quick app" menu. |
| `usr\Procfile` | auto-run companion processes on Laragon start: `Name: autorun <cmd> PWD=<dir> ENV=val env_file=<path>`. The place to hook a queue worker or a vite dev server into stack startup. |
| `usr\packages.conf` | catalog of quick-addable packages (PHP/Apache/nginx/MySQL/PostgreSQL/node/go/phpMyAdmin/DBeaver/VS Code/pocketbase). User-editable, so it is neither an inventory of what is installed nor a limit on what can be. |
| `usr\tpl\` | templates used when generating vhosts |

Because `DocumentRootList` may point elsewhere, never assume a project path from its
`.test` hostname — read the vhost's `DocumentRoot`.

## Auto-generation behaviour

`AutoVirtualHosts=-1` in `laragon.ini` means enabled (Delphi boolean: `-1` true, `0` false).
With it on, Laragon watches `www\` and each configured document root, writes
`auto.<host>.test.conf`, and maintains the Windows hosts file. Turning it off makes
`sites-enabled\` fully yours to manage.
