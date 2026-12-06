# Changelog

## 1.1.0

- **Manual TLS setup without SSH**: add-on now supports certificate exchange via Home Assistant `/config` folder (`/config/qnetd/requests/` and `/config/qnetd/signed/`). No SSH to the container required.
- New options:
  - `cluster_name` — name of the PVE cluster (must match `pvecm status` → `Name`, default `pve`).
  - `tls_mode` — TLS mode for qnetd (`on`, `off`, `required`, default `on`).
  - `client_cert_required` — require client certificates (default `true`).
  - `sign_interval` — seconds between polling for new requests (default `10`; `0` = sign only on startup).
- Added `map: [config]` to add-on `config.yaml` for `/config` folder access.
- `run.sh` rewritten: exports CA PEM + fingerprint to the log, signs `*.crq` files from the exchange directory, outputs signed certificates to `/config/qnetd/signed/` and the log, supports `-s "$TLS_MODE"` and `-c "$CLIENT_CERT"` for `corosync-qnetd`.
- `DOCS.md` / `DOCS.ru.md` updated: new "Manual TLS setup without SSH" section with full step-by-step procedure; `pvecm qdevice setup` documented as optional after manual TLS; options table expanded.
- `README.md` updated: new "Usage — connecting the PVE cluster" section with both SSH and manual TLS procedures.
- `repository.json` URL fixed: now points to `https://github.com/Rid-lin/ha-corosync-qnetd` (root, not `tree/main/corosync-qnetd`).
- `host_network` restored to `false`; port 5403 exposed via `ports` mapping is sufficient.
- Fixed `DEBUG` variable removal (no longer read from options).

## 1.0.0

- Initial release.
- corosync-qnetd 3.0.3 from Debian bookworm.
- Persistent NSS certificate database and CA in add-on data directory.
- Options: listening port, verbose debug.
- CA SHA-256 fingerprint printed to the add-on log on every start.
