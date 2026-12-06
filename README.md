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
- A working two-node PVE cluster (`pvecm status` works).

## Installation

1. In Home Assistant: **Settings → Add-ons → Add-on Store → ⋮ → Repositories**.
2. Add this repository URL: `https://github.com/Rid-lin/ha-corosync-qnetd`
3. Find **Corosync QNetD** in the store and click **Install**.
4. Start the add-on. On the first start it generates the QNetd CA and prints
   the CA fingerprint into the add-on log.
5. **Configure QDevice** — see the section **Usage — connecting the PVE cluster**.

Full documentation (English): [corosync-qnetd/DOCS.md](corosync-qnetd/DOCS.md)
Полная документация (русский): [corosync-qnetd/DOCS.ru.md](corosync-qnetd/DOCS.ru.md)

## Options

| Option          | Default | Description                                             |
|-----------------|---------|---------------------------------------------------------|
| `port`          | `5403`  | TCP port the qnetd daemon listens on.                    |
| `verbose_debug` | `false` | More verbose logging (`-d -d`).                          |
| `cluster_name`  | `pve`   | Name of the PVE cluster; must match `pvecm status` → `Name`. |
| `tls_mode`      | `on`    | TLS mode for qnetd (`on`, `off`, `required`).           |
| `client_cert_required` | `true` | Whether qnetd requires client certificates. |
| `sign_interval` | `10`    | Seconds between polling for new certificate requests (0 = sign only on startup). |

## Usage — connecting the PVE cluster

Two ways to connect QDevice: the **quick way with SSH** and the **manual TLS way** (recommended if SSH to the add-on container is unavailable).

### 1. Quick way (with SSH)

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

### 2. Manual TLS setup without SSH

Use this method if you cannot SSH into the Home Assistant container, or if
you prefer to manage certificates manually.

Prerequisites: the add-on is running and you can access the Home Assistant
`/config` folder (e.g. via Samba, SSH add-on, or File Editor). You should have
already obtained the CA certificate from the add-on log (or via `/config/qnetd/qnetd-cacert.crt`).

**0. OPTIONAL: Oclean остатки неудачной настройки** (уже висит `Qdevice (votes 0)`):
```sh
pvecm qdevice remove
```
На обоих узлах PVE:
```sh
apt install corosync-qdevice
```

**1. Забрать CA с add-on.**
Из лога add-on (раздел QNetd CA certificate) или из файла
`/config/qnetd/qnetd-cacert.crt` сохранить CA в `/root/qnetd-cacert.crt`.

**2. На узле 1 создать запрос.**
Убедитесь, что имя кластера совпадает с `pvecm status` → `Name`
(по умолчанию `pve`):

```sh
corosync-qdevice-net-certutil -i -c /root/qnetd-cacert.crt
corosync-qdevice-net-certutil -r -n pve   # имя должно совпадать с cluster_name в add-on
```

Получится `/etc/corosync/qdevice/net/qdevice-net-node.crq`.

**3. Подписать запрос без SSH.**
Поместите запрос в папку, видимую add-on:

```sh
cp /etc/corosync/qdevice/net/qdevice-net-node.crq /config/qnetd/requests/pve-cluster.crq
```

Добейте add-on (рестарт не обязателен, но полезно, если `sign_interval` > 0):
```sh
ha restart corosync-qnetd
```

или ждите до истечения `sign_interval` (по умолчанию 10 секунд).

Подписанный сертификат появится в логе add-on (раздел `Signed certificate for cluster 'pve'`) и в
`/config/qnetd/signed/cluster-pve.crt`.

**4. Узел 1 — импортировать.**
```sh
corosync-qdevice-net-certutil -M -c /root/cluster-pve.crt
```
Команда создаст `/etc/corosync/qdevice/net/nssdb/qdevice-net-node.p12` — это
общий cluster-сертификат с ключом.

**5. Узел 2 — импортировать CA и ключ.**
```sh
corosync-qdevice-net-certutil -i -c /root/qnetd-cacert.crt
corosync-qdevice-net-certutil -m -c /root/qdevice-net-node.p12
```

**6. Прописать qdevice в `/etc/pve/corosync.conf`** (файл общий для кластера).
В секцию `quorum { ... }` добавить:

```
quorum {
  provider: corosync_votequorum
  device {
    votes: 1
    model: net
    net {
      tls: required
      host: 192.168.33.7
      port: 5403
      algorithm: ffsplit
    }
  }
}
```
*Важно: `tls: required` соответствует опции `tls_mode: required` в add-on. Если оставили `tls_mode: on`, поставьте `tls: on` (или оставьте `required`, если хотите строгую проверку).*

**7. Применить и запустить на обоих узлах:**
```sh
corosync-cfgtool -R
systemctl enable --now corosync-qdevice
```

**8. Проверить:**
```sh
pvecm status
```
Ожидаем `Expected votes: 3`, `Total votes: 3`, `Qdevice (votes 1)`.

### 3. Quick way after manual TLS

After completing steps 1–8 above, the SSH method also works:

```sh
pvecm qdevice setup <HOME_ASSISTANT_IP>
```

---

## Persistent data

The NSS certificate database and the generated CA are stored in the add-on
data directory (`/data/qnetd` inside the container) and survive restarts and
updates of the add-on. Do **not** wipe the add-on data if you already ran
the manual TLS setup above — the cluster certificates reference the CA that
was generated there. If you do wipe it, re-run the manual TLS setup above
(on the PVE nodes: `pvecm qdevice remove` then steps 1–8).

The exchanged certificates are stored in the Home Assistant `config` folder
(`/config/qnetd/`). Back up this folder if you reinstall Home Assistant.

## Security notes

- qnetd speaks TLS (NSS-based) and requires client certificates by default —
  exactly what `pvecm qdevice setup` (with SSH) or the manual procedure above
  sets up automatically.
- The QDevice vote does **not** carry real cluster data; it only answers
  vote requests from corosync-qdevice. Exposing port 5403 outside your LAN
  is not needed and not recommended.
- If you changed `tls_mode: required`, qnetd **requires** a valid client
  certificate. Without it, connections are rejected.

## Troubleshooting

**`pvecm qdevice setup` hangs or times out**
Check that port 5403 is reachable from the PVE node:
`nc -zv <HA_IP> 5403`. Check the add-on log — with default settings it shows
every connection attempt.

**TLS connection fails / certificate errors**
- The cluster certificates are bound to the CA stored in the add-on data (or
  `/config/qnetd/` if you used manual TLS). If you wiped the add-on data or
  reinstalled the add-on from scratch, delete the QDevice config on the nodes
  (`pvecm qdevice remove`) and re-run the manual TLS setup above.
- If `tls_mode: required` is set on the add-on, verify that the PVE nodes
  have a valid client certificate imported (`corosync-qdevice-net-certutil -M`).
- Fingerprint mismatch: compare the fingerprint printed by the add-on log
  (CA) with what `pvecm qdevice setup` / manual setup expects. If it differs,
  you are probably connecting to something else on that IP/port.

**QDevice not visible in `pvecm status`**
- Ensure `tls: required` / `tls: on` matches the add-on `tls_mode` setting.
- Verify `corosync-qdevice` is active: `systemctl status corosync-qdevice`.
- Ensure the `quorum.device.net` section in `/etc/pve/corosync.conf` has
  matching `host`, `port`, and `algorithm`.

**Sign interval not working**
- `sign_interval: 0` means signing happens only on add-on startup.
- Set `sign_interval` > 0 to poll `/config/qnetd/requests/` periodically.
- After signing, the `.crq` file is renamed to `.crq.signed` — remove this
  suffix or delete the file to resubmit.

**FAQ: Why no SSH?**
- `pvecm qdevice setup` tries to SSH into the add-on container to copy
  certificates. This add-on uses Home Assistant's `config` folder (`/config`)
  for file exchange instead, so SSH is not required. Certificates are dropped
  into `/config/qnetd/requests/` and signed replies appear in
  `/config/qnetd/signed/` and the add-on log.

[amd64-shield]: https://img.shields.io/badge/amd64-yes-green.svg
[aarch64-shield]: https://img.shields.io/badge/aarch64-yes-green.svg
[armv7-shield]: https://img.shields.io/badge/armv7-yes-green.svg
[armhf-shield]: https://img.shields.io/badge/armhf-yes-green.svg
[i386-shield]: https://img.shields.io/badge/i386-yes-green.svg
