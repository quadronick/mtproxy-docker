# =============================================================================
# Stage 1: Builder
# =============================================================================
FROM ubuntu:22.04 AS builder

ARG MTPROTO_REPO_URL=https://github.com/TelegramMessenger/MTProxy

WORKDIR /srv/MTProxy

RUN apt-get update -qq && \
    apt-get install -y --no-install-recommends \
        git \
        curl \
        ca-certificates \
        build-essential \
        libssl-dev \
        zlib1g-dev && \
    rm -rf /var/lib/apt/lists/*

RUN git clone --depth=1 "${MTPROTO_REPO_URL}" . && \
    make && \
    curl -fsSL https://core.telegram.org/getProxySecret  -o objs/bin/proxy-secret && \
    curl -fsSL https://core.telegram.org/getProxyConfig  -o objs/bin/proxy-multi.conf

# =============================================================================
# Stage 2: Runtime
# =============================================================================
FROM ubuntu:22.04

LABEL maintainer="github.com/quadronick"
LABEL image="MTProxy"
LABEL os="ubuntu:22.04"

# SECRET не задаётся через ENV/ARG — передавайте только через runtime:
#   docker run -e SECRET=<your_secret> ...
# Это исключает попадание секрета в историю слоёв образа.

ENV WORKERS=1
ENV TZ=Europe/Moscow

VOLUME ["/srv/MTProxy/stats"]

RUN apt-get update -qq && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        tzdata \
        curl \
        cron \
        logrotate \
        ntp \
        libssl3 \
        zlib1g && \
    ln -fs /usr/share/zoneinfo/${TZ} /etc/localtime && \
    echo "${TZ}" > /etc/timezone && \
    dpkg-reconfigure --frontend noninteractive tzdata && \
    rm -rf /var/lib/apt/lists/*

COPY --from=builder /srv/MTProxy/objs/bin/ /srv/MTProxy/objs/bin/

COPY container-image-root/ /

RUN chmod +x /entrypoint.sh && \
    crontab - <<'EOF'
@daily curl -fsSL https://core.telegram.org/getProxySecret  -o /srv/MTProxy/objs/bin/proxy-secret      >> /var/log/cron.log 2>&1
@daily curl -fsSL https://core.telegram.org/getProxyConfig  -o /srv/MTProxy/objs/bin/proxy-multi.conf  >> /var/log/cron.log 2>&1
@daily wget -q -O "/srv/MTProxy/stats/$(date +\%d.\%m.\%y).log" http://localhost:8888/stats            >> /var/log/cron.log 2>&1
EOF

WORKDIR /srv/MTProxy/objs/bin/

# 8889 — внешний порт для клиентов Telegram
# 8888 — внутренний порт метрик
EXPOSE 8889/tcp 8889/udp

HEALTHCHECK --interval=60s --timeout=10s --start-period=15s --retries=3 \
    CMD curl -fs http://localhost:8888/stats || exit 1

ENTRYPOINT ["/bin/bash", "/entrypoint.sh"]
