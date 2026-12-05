#!/bin/sh
# Home Assistant add-on: Corosync QNetD (quorum arbiter for Proxmox VE clusters)
set -eu

DATA_DIR="/data/qnetd"
QNETD_DIR="/etc/corosync/qnetd"

# ------------------------------------------------------------------
# Read add-on options (written by Supervisor to /data/options.json)
# ------------------------------------------------------------------
PORT="$(jq -r '.port // 5403' /data/options.json)"
DEBUG="$(jq -r '.debug // false' /data/options.json)"
VERBOSE_DEBUG="$(jq -r '.verbose_debug // false' /data/options.json)"

echo "[INFO] Corosync QNetD add-on starting"
echo "[INFO] Listening port: ${PORT}"

# ------------------------------------------------------------------
# Persistent state: qnetd keeps its NSS database and CA in
# /etc/corosync/qnetd. We symlink it to /data (persistent storage)
# so that certificates survive add-on restarts and updates.
# ------------------------------------------------------------------
mkdir -p "${DATA_DIR}" /etc/corosync /var/run/corosync-qnetd
rm -rf "${QNETD_DIR}"
ln -sfn "${DATA_DIR}" "${QNETD_DIR}"

# ------------------------------------------------------------------
# First start: initialize the NSS certificate database and generate
# the QNetd CA + server certificate (required for TLS, which PVE
# uses by default when running "pvecm qdevice setup").
# ------------------------------------------------------------------
if [ -f "${DATA_DIR}/nssdb/qnetd-cacert.crt" ]; then
    echo "[INFO] Existing QNetd CA found, skipping initialization"
else
    echo "[INFO] First start: generating QNetd CA and server certificate..."
    corosync-qnetd-certutil -i
fi

# Print the CA fingerprint so it can be verified on the PVE side
if [ -f "${DATA_DIR}/nssdb/qnetd-cacert.crt" ]; then
    echo "[INFO] QNetd CA certificate (show this fingerprint when PVE asks for confirmation):"
    openssl x509 -in "${DATA_DIR}/nssdb/qnetd-cacert.crt" -noout -fingerprint -sha256
fi

# ------------------------------------------------------------------
# Build daemon arguments.
# qnetd logs to stdout only with debug enabled:
#   -d    : debug logging (includes operational messages)
#   -d -d : debug logging bumped to info priority (more verbose)
# Without -d qnetd writes to syslog, which does not exist inside the
# add-on container, so we always keep at least one -d.
# ------------------------------------------------------------------
ARGS="-f -d"
if [ "${VERBOSE_DEBUG}" = "true" ]; then
    ARGS="-f -d -d"
fi

echo "[INFO] Starting corosync-qnetd on port ${PORT}"
exec corosync-qnetd ${ARGS} -p "${PORT}"
