#!/bin/sh
# Home Assistant add-on: Corosync QNetD (quorum arbiter for Proxmox VE clusters)
set -eu

DATA_DIR="/data/qnetd"
QNETD_DIR="/etc/corosync/qnetd"

# Exchange directory: the add-on maps the Home Assistant "config" folder at /config
EXCHANGE_DIR="/config/qnetd"
REQ_DIR="${EXCHANGE_DIR}/requests"
SIGNED_DIR="${EXCHANGE_DIR}/signed"

# ------------------------------------------------------------------
# Read add-on options (written by Supervisor to /data/options.json)
# ------------------------------------------------------------------
PORT="$(jq -r '.port // 5403' /data/options.json)"
VERBOSE_DEBUG="$(jq -r '.verbose_debug // false' /data/options.json)"
CLUSTER_NAME="$(jq -r '.cluster_name // "pve"' /data/options.json)"
TLS_MODE="$(jq -r '.tls_mode // "on"' /data/options.json)"
CLIENT_CERT_REQUIRED="$(jq -r '.client_cert_required // true' /data/options.json)"
SIGN_INTERVAL="$(jq -r '.sign_interval // 10' /data/options.json)"

echo "[INFO] Corosync QNetD add-on starting"
echo "[INFO] Listening port: ${PORT}"
echo "[INFO] Cluster name: ${CLUSTER_NAME}"
echo "[INFO] TLS mode: ${TLS_MODE} (client certificate required: ${CLIENT_CERT_REQUIRED})"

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

CA_FILE="${DATA_DIR}/nssdb/qnetd-cacert.crt"

# ------------------------------------------------------------------
# Prepare the certificate exchange directory:
#   /config/qnetd/requests/*.crq    -> drop certificate requests here
#   /config/qnetd/signed/           -> signed certificates are written here
#   /config/qnetd/qnetd-cacert.crt  -> QNetd CA (also printed to the log)
# ------------------------------------------------------------------
mkdir -p "${REQ_DIR}" "${SIGNED_DIR}"

cp -f "${CA_FILE}" "${EXCHANGE_DIR}/qnetd-cacert.crt"

echo "[INFO] ============================================================"
echo "[INFO] QNetd CA certificate (PEM), save this as qnetd-cacert.crt:"
cat "${CA_FILE}"
echo "[INFO] QNetd CA SHA-256 fingerprint:"
openssl x509 -in "${CA_FILE}" -noout -fingerprint -sha256
echo "[INFO] ============================================================"

# ------------------------------------------------------------------
# Sign certificate requests dropped into the exchange directory.
# Signing is done locally inside the container, so NO SSH to qnetd
# is needed. The result is cluster-<cluster_name>.crt.
# ------------------------------------------------------------------
sign_requests() {
    for crq in "${REQ_DIR}"/*.crq; do
        [ -f "${crq}" ] || continue

        echo "[INFO] Signing certificate request: ${crq}"
        if ! corosync-qnetd-certutil -s -c "${crq}" -n "${CLUSTER_NAME}"; then
            echo "[ERROR] Failed to sign ${crq}"
            continue
        fi

        signed="${QNETD_DIR}/nssdb/cluster-${CLUSTER_NAME}.crt"
        if [ -f "${signed}" ]; then
            cp -f "${signed}" "${SIGNED_DIR}/cluster-${CLUSTER_NAME}.crt"
            echo "[INFO] ============================================================"
            echo "[INFO] Signed certificate for cluster '${CLUSTER_NAME}' (PEM):"
            cat "${signed}"
            echo "[INFO] ============================================================"
            # Do not re-sign the same request on the next poll.
            mv -f "${crq}" "${crq}.signed"
        else
            echo "[ERROR] Signed certificate ${signed} not found"
        fi
    done
}

# Sign once at startup
sign_requests

# Optionally keep watching for new requests
if [ "${SIGN_INTERVAL}" -gt 0 ] 2>/dev/null; then
    (
        while true; do
            sleep "${SIGN_INTERVAL}"
            sign_requests
        done
    ) &
fi

# ------------------------------------------------------------------
# Build daemon arguments.
# qnetd logs to stdout only with debug enabled:
#   -d    : debug logging (includes operational messages)
#   -d -d : debug logging bumped to info priority (more verbose)
# Without -d qnetd writes to syslog, which does not exist inside the
# add-on container, so we always keep at least one -d.
#   -s    : TLS mode (on/off/required)
#   -c    : require client certificate (on/off)
# ------------------------------------------------------------------
ARGS="-f -d"
if [ "${VERBOSE_DEBUG}" = "true" ]; then
    ARGS="-f -d -d"
fi

CLIENT_CERT_ARG="off"
if [ "${CLIENT_CERT_REQUIRED}" = "true" ]; then
    CLIENT_CERT_ARG="on"
fi

echo "[INFO] Starting corosync-qnetd on port ${PORT}"
exec corosync-qnetd ${ARGS} -s "${TLS_MODE}" -c "${CLIENT_CERT_ARG}" -p "${PORT}"
