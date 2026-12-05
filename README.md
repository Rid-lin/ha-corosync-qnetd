# Corosync QNetD — Home Assistant Add-on

[Corosync QDevice Net daemon (`corosync-qnetd`)](https://github.com/corosync/corosync-qdevice)
packaged as a Home Assistant add-on. Use it as an **external quorum arbiter**
for a two-node Proxmox VE cluster, so that the surviving node keeps quorum
(and keeps running VMs/containers managed by the HA manager) when the other
node fails.

![Supports amd64 architecture][amd64-shield]
![Supports aarch64 architecture][aarch64-shield]
![Supports armv7 architecture][armv7-shield]
![Supports armhf architecture][armhf-shield]
![Supports i386 architecture][i386-shield]

## Why

A two-node Proxmox VE cluster needs 2 of 2 votes. If one node goes down, the
surviving node loses quorum: corosync turns read-only and `pve-ha-manager`
freezes all HA-managed resources. The official solution for two-node clusters
is a **QDevice** — a lightweight `qnetd` daemon running on any third device
that is *independent* of both nodes. Home Assistant running on its own
hardware (Raspberry Pi, mini-PC, etc.) is a perfect host for it.

## Important requirements

- Home Assistant must run on hardware that is **not** one of the two PVE
  nodes and not a VM on them, otherwise the arbiter dies together with a node.
- Both PVE nodes must be able to reach the Home Assistant host on **TCP port
  5403**.
- The PVE cluster must already be created (`pvecm status` works).

## Documentation

Full documentation (English): [corosync-qnetd/DOCS.md](corosync-qnetd/DOCS.md)
Полная документация (русский): [corosync-qnetd/DOCS.ru.md](corosync-qnetd/DOCS.ru.md)

## Installation

1. In Home Assistant: **Settings → Add-ons → Add-on Store → ⋮ → Repositories**.
2. Add this repository URL: `https://github.com/YOUR_USERNAME/ha-corosync-qnetd`
   (replace `YOUR_USERNAME` after you push the repo, or with your actual URL).
3. Find **Corosync QNetD** in the store and click **Install**.
4. Start the add-on. On the first start it generates the QNetd CA and prints
   the CA fingerprint into the add-on log.
5. On **both** PVE nodes run:

   ```sh
   apt install corosync-qdevice
   pvecm qdevice setup <HOME_ASSISTANT_IP>
   ```

6. Verify: `pvecm status` must show `Qdevice` information.

## Options

| Option          | Default | Description                                             |
|-----------------|---------|---------------------------------------------------------|
| `port`          | `5403`  | TCP port the qnetd daemon listens on.                    |
| `verbose_debug` | `false` | More verbose logging (`-d -d`).                          |

## License

MIT — see [LICENSE](LICENSE).

[amd64-shield]: https://img.shields.io/badge/amd64-yes-green.svg
[aarch64-shield]: https://img.shields.io/badge/aarch64-yes-green.svg
[armv7-shield]: https://img.shields.io/badge/armv7-yes-green.svg
[armhf-shield]: https://img.shields.io/badge/armhf-yes-green.svg
[i386-shield]: https://img.shields.io/badge/i386-yes-green.svg
