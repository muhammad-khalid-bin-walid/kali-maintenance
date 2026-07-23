# Kali Maintenance — Build & Test Environment
# docker build -t kali-maintenance:test .
# docker run --rm -it --privileged kali-maintenance:test

FROM kalilinux/kali-rolling:latest

LABEL maintainer="Muhammad Khalid Bin Walid"
LABEL description="Kali Linux Maintenance Pipeline — build and test environment"

# Prevent interactive prompts
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=UTC

# Install build and test dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    coreutils \
    apt \
    systemd \
    systemd-sysv \
    curl \
    ca-certificates \
    apt-clone \
    procps \
    grep \
    gawk \
    util-linux \
    bc \
    python3-pip \
    golang-go \
    rustup \
    shellcheck \
    bats \
    bats-assert \
    bats-file \
    logrotate \
    && rm -rf /var/lib/apt/lists/*

# Copy project files
COPY . /opt/kali-maintenance/
WORKDIR /opt/kali-maintenance

# Install
RUN make install

# Health check
HEALTHCHECK --interval=60s --timeout=10s --retries=3 \
    CMD /opt/kali-maintenance/src/kali-maintenance.sh --check || exit 1

CMD ["/bin/bash"]
