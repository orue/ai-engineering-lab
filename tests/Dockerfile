# Test environment for tests/run.sh: the Ubuntu release the scripts target, plus
# bats. Tests run as an unprivileged user, as the scripts do on a server.
FROM ubuntu:24.04

# bats comes from its upstream release, pinned and checked against its sha256, not from apt:
# building the image then doesn't depend on Ubuntu's package archive, which was
# unreachable on 2026-12-01 and failed every CI run. 1.10.0 is the version
# Ubuntu 24.04 packages, so `./tests/run.sh --local` on a server runs the same.
# To upgrade, change both values; the checksum is the release tarball's sha256.
ARG BATS_VERSION=1.10.0
ARG BATS_SHA256=a1a9f7875aa4b6a9480ca384d5865f1ccf1b0b1faead6b47aa47d79709a5c5fd
ADD https://github.com/bats-core/bats-core/archive/refs/tags/v${BATS_VERSION}.tar.gz /tmp/bats.tar.gz
RUN echo "${BATS_SHA256}  /tmp/bats.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/bats.tar.gz -C /tmp \
    && "/tmp/bats-core-${BATS_VERSION}/install.sh" /usr/local \
    && rm -rf /tmp/bats.tar.gz "/tmp/bats-core-${BATS_VERSION}"
USER ubuntu
