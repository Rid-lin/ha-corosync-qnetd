ARG BUILD_FROM=debian:bookworm-slim
FROM $BUILD_FROM

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        corosync-qnetd \
        libnss3-tools \
        jq \
        openssl \
    && rm -rf /var/lib/apt/lists/*

COPY run.sh /run.sh
RUN chmod a+x /run.sh

CMD ["/run.sh"]
