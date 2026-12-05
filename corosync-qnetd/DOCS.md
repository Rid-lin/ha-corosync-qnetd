# Corosync QNetD

![Supports amd64 architecture][amd64-shield]
![Supports aarch64 architecture][aarch64-shield]
![Supports armv7 architecture][armv7-shield]
![Supports armhf architecture][armhf-shield]
![Supports i386 architecture][i386-shield]

Runs the [Corosync QDevice Net daemon (`corosync-qnetd`)](https://github.com/corosync/corosync-qdevice)
inside Home Assistant so it can act as an **external quorum arbiter (QDevice)**
for a two-node **Proxmox VE** cluster.

## Problem it solves

In a two-node PVE cluster both nodes hold one vote each, so losing one node
means the survivor loses quorum: corosync goes read-only and `pve-ha-manager`
stops touching HA-managed VMs and containers. Adding a QDevice gives the
cluster a third, tie-breaking vote hosted outside both nodes.

## Requirements

- Home Assistant running on hardware **independent** of the two PVE nodes
  (not a VM or container on them). Otherwise the arbiter dies together with
  the node it lives on.
- Both PVE nodes must reach the Home Assistant host on TCP **5403**
  (default, configurable).
- A working two-node PVE cluster (`pvecm status`).

## Installation

1. **Settings → Add-ons → Add-on Store → ⋮ → Repositories**, add this
   repository URL and close the dialog.
2. Install the **Corosync QNetD** add-on.
3. Start it. The first start generates the QNetd CA and prints its
   SHA-256 fingerprint into the add-on log:

   ```
   [INFO] QNetd CA certificate (show this fingerprint when PVE asks for confirmation):
   SHA256 Fingerprint=AA:BB:...
   ```

4. Note the IP address of the Home Assistant host.

## Usage — connecting the PVE cluster

Run on **each** of the two PVE nodes:

```sh
apt install corosync-qdevice
pvecm qdevice setup <HOME_ASSISTANT_IP>
```

`pvecm` will:

- install and configure `corosync-qdevice`,
- connect to qnetd on port 5403,
- show the qnetd CA fingerprint — confirm it matches the one printed in the
  add-on log,
- register the QDevice in the cluster.

Then verify:

```sh
pvecm status
```

You should see a `Qdevice` section and the votes now include the quorum
device. From now on, if one of the two nodes dies, the surviving node keeps
quorum and HA-managed resources keep running.

To undo:

```sh
pvecm qdevice remove
```

## Options

| Option          | Default | Description                                                                 |
|-----------------|---------|-----------------------------------------------------------------------------|
| `port`          | `5403`  | TCP port the qnetd daemon listens on. Change it together with the port mapping on the **Network** tab of the add-on. |
| `verbose_debug` | `false` | Very verbose logging (`-d -d`); useful while debugging TLS connections.     |

## Persistent data

The NSS certificate database and the generated CA are stored in the add-on
data directory (`/data/qnetd` inside the container) and survive restarts and
updates of the add-on. Do **not** wipe the add-on data if you already ran
`pvecm qdevice setup` on your nodes — the cluster certificates reference the
CA that was generated there. If you do wipe it, re-run
`pvecm qdevice setup` on both nodes afterwards.

## Security notes

- qnetd speaks TLS (NSS-based) and requires client certificates by default —
  exactly what `pvecm qdevice setup` sets up automatically.
- The QDevice vote does **not** carry real cluster data; it only answers
  vote requests from corosync-qdevice. Exposing port 5403 outside your LAN
  is not needed and not recommended.

## Troubleshooting

**`pvecm qdevice setup` hangs or times out**
Check that port 5403 is reachable from the PVE node:
`nc -zv <HA_IP> 5403`. Check the add-on log — with default settings it shows
every connection attempt.

**TLS connection fails / certificate errors**
The cluster certificates are bound to the CA stored in the add-on data. If
you wiped the add-on data or reinstalled the add-on from scratch, delete the
QDevice config on the nodes (`pvecm qdevice remove`) and run
`pvecm qdevice setup` again.

**Cluster still loses quorum after node failure**
Confirm on the surviving node: `pvecm status` must show the QDevice section
*and* `corosync-qdevice` must be active (`systemctl status corosync-qdevice`
on the PVE node).

**Fingerprint mismatch prompt**
`pvecm qdevice setup` asks you to confirm the qnetd CA fingerprint. Compare
it with the fingerprint printed by the add-on log. If it differs, you are
probably connecting to something else on that IP/port.

[amd64-shield]: https://img.shields.io/badge/amd64-yes-green.svg
[aarch64-shield]: https://img.shields.io/badge/aarch64-yes-green.svg
[armv7-shield]: https://img.shields.io/badge/armv7-yes-green.svg
[armhf-shield]: https://img.shields.io/badge/armhf-yes-green.svg
[i386-shield]: https://img.shields.io/badge/i386-yes-green.svg
