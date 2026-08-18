# WordPress on Laragon

Laragon is a common WordPress dev stack, but several of its conventions differ from
what WP tooling assumes. Everything below was verified against a running install.

## wp-cli is not part of Laragon

wp-cli does not appear in `usr\packages.conf`, so it is never quick-added — where it
exists someone installed it by hand, usually as `bin\wp-cli\` containing `wp-cli.phar`
and a `wp.bat` shim. Check before assuming:

```bash
ls "$LARAGON/bin/wp-cli"
```

**Shell gotcha.** It is `wp.bat`. With `bin\wp-cli` on PATH, bare `wp` resolves in cmd
and PowerShell but **not** in Git Bash, which will not run a `.bat` from a bare name.
Use `wp.bat` there. `which wp` returning nothing in Git Bash is a false negative, not
evidence that wp-cli is missing.

**Output noise.** Under recent PHP, wp-cli's bundled `react/promise` emits a
deprecation notice on every invocation, before any real output. Strip it before
parsing results, and do not report it as the cause of a failure.

## wp-cli runs a different PHP than your site

wp-cli uses whichever `php` is on PATH. Apache uses the binary named in
`etc\apache2\fcgid.conf`. These are set independently and drift apart easily — the
result is a site that loads fine in the browser while `wp` fails on a syntax error or
a missing extension, or vice versa.

Pin it explicitly when the answer matters:

```bash
"$LARAGON/bin/php/php-8.5.6-nts-Win32-vs17-x64/php.exe" \
  "$LARAGON/bin/wp-cli/wp-cli.phar" core version
```

Use the same build `FcgidWrapper` names, so wp-cli sees exactly what the site sees.

## Document root: WordPress differs from Laravel

Laragon's auto-vhost generator inspects the project folder. A project containing
`public\` (Laravel, Symfony) gets `DocumentRoot` pointed at `www\<name>\public`. A
plain WordPress checkout has no `public\`, so it is served from `www\<name>` directly.

Both shapes coexist in one `sites-enabled\`, so never infer the document root from
the hostname — read the vhost.

## Mail: wp_mail works with no plugin

`php.ini` sets:

```ini
sendmail_path="C:/laragon/bin/mailpit/<version>/mailpit.exe sendmail"
```

On Windows PHP honours `sendmail_path` when it is set and **ignores** `SMTP` and
`smtp_port`. So `mail()` — and therefore `wp_mail()` — is delivered into Mailpit with
no SMTP plugin, no configuration, and no code changes. Read the mail at
<http://localhost:8025>.

Verified: a bare `mail()` call returns true and the message appears in Mailpit's API.

**Red herring.** The same `php.ini` usually still contains `SMTP=localhost` and
`smtp_port=25` from the stock template. Nothing listens on 25. Those lines are inert
because `sendmail_path` takes precedence, but they reliably send people debugging mail
in the wrong direction. Do not "fix" them; they are not the problem.

**Rot warning.** That `sendmail_path` pins a Mailpit *version directory*. Upgrading
Mailpit breaks mail silently — `mail()` starts returning false with no other signal.
`scripts/doctor.ps1` checks this path.

## Database

MySQL is `root` with an **empty password**, so:

```bash
wp.bat config create --dbname=mysite --dbuser=root --dbpass= --dbhost=127.0.0.1
```

Prefer `127.0.0.1` over `localhost`: some clients resolve `localhost` to a named pipe
or IPv6 and fail against Laragon's MySQL.

`usr\sites.conf` sets `AutoCreateDatabase=true`, so creating a site through Laragon's
Quick-app menu creates a matching database automatically — check whether one already
exists before creating a second by hand. The same file defines the WordPress quick-app
entry (`WordPress=https://wordpress.org/latest.tar.gz`), and accepts your own
`Name=command %s` lines if you want a custom WP scaffold on the context menu.

## Subdomain multisite works out of the box

Generated vhosts include a wildcard alias:

```apache
ServerName <name>.test
ServerAlias *.<name>.test
```

So `site1.mywp.test` and `site2.mywp.test` both reach the same document root with no
extra Apache configuration. Subdomain multisite therefore needs only the WordPress
side configured. Note the hosts file still needs entries for specific subdomains
unless you have wildcard DNS for `.test`.

## siteurl, home, and imported databases

A database copied from production carries production URLs, which produces redirect
loops the moment you load the `.test` domain. Fix with wp-cli rather than by hand:

```bash
wp.bat search-replace 'https://example.com' 'http://mysite.test' --all-tables --precise --report-changed-only
```

Points that bite specifically on Laragon:

- Get the **scheme** right. If you have not enabled Apache's SSL for the site, replace
  with `http://`, not `https://` — otherwise WordPress redirects to a port nobody is
  serving. Laragon can enable SSL per-site (Menu > Apache > SSL), after which 443 is
  live and `https://` is correct.
- `--all-tables` matters because Laragon multisite installs and custom prefixes are
  common in local copies.
- Run a `--dry-run` first on any database you cannot recreate.

## Quick checklist for a broken local WP site

1. Run `scripts/doctor.ps1` — it covers ports, PHP wiring and document roots.
2. White screen → PHP fatal. Re-run the request under the same PHP `FcgidWrapper`
   names, with `display_errors=1`, to see the real error.
3. Redirect loop → `siteurl`/`home` still point at another domain or scheme.
   `wp.bat option get siteurl`.
4. Mail missing → check Mailpit is listening on 1025/8025 and that `sendmail_path`
   still points at an existing `mailpit.exe`.
5. `wp` works but the site does not (or the reverse) → the two PHP versions differ.
