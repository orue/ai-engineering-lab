# Test environment for tests/run.sh: the Ubuntu release the scripts target, plus
# bats. Tests run as an unprivileged user, as the scripts do on a server.
FROM ubuntu:24.04
RUN apt-get update \
    && apt-get install -y --no-install-recommends bats \
    && rm -rf /var/lib/apt/lists/*
USER ubuntu
