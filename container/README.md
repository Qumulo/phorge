# Phorge container image

One image runs PHP-FPM, the daemons and storage upgrades. Caddy runs beside it from the official image, using `Caddyfile`. `test/compose.yaml` is a working example of the whole pod.

| Container | Command |
|---|---|
| PHP-FPM | image default |
| Daemons | `phorge-phd` |
| Storage upgrade, before the others | `bin/storage upgrade --force --no-adjust` |

Everything runs as `www-data` (UID 33) and works with a read-only root filesystem.

## Mounts

| Path | Contents |
|---|---|
| `/etc/phorge/config.json` | Phorge settings |
| `/etc/phorge/secrets/<setting>` | One secret per file, named after its setting, e.g. `mysql.pass` |
| `/run/phorge` | PHP-FPM socket, shared with Caddy |
| `/tmp` | Scratch space |
| `/var/repo`, `/var/phorge/files` | Repositories and uploaded files, if set to these paths in `config.json` |

Caddy also needs `/phorge/phorge/webroot` from this image mounted at `/srv/webroot`, and the `NET_BIND_SERVICE` capability.

## Environment

| Variable | Container | Default |
|---|---|---|
| `PHP_FPM_MAX_CHILDREN` | PHP-FPM | `20` |
| `TRUSTED_PROXIES` | Caddy | `private_ranges` |

## Build and test

```
docker build -f Containerfile -t phorge:dev .
container/test/smoke-test.sh
```

Pushes to `production` publish `ghcr.io/qumulo/phorge:<date>-<commit>`.
