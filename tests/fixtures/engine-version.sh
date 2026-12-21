#!/usr/bin/env bash
# Sourced by the `docker` stubs: engine_version_answer "$@" answers
# `docker version ...` (the arguments after "version") the way a real engine does.
#
# STUB_PODMAN=1             the server is Podman: its components are named
#                           "Podman Engine"
# STUB_PODMAN=with-engine   Podman, and the CLI adds a component named just
#                           "Engine" as well
# STUB_VERSION_FAILS=1      exit 1 (no answer)
# STUB_VERSION_EMPTY=1      exit 0 with nothing printed
#
# Real Docker's component list is Engine, containerd, runc, docker-init.
engine_version_answer() {
    local kind=docker
    case "${STUB_PODMAN:-}" in
        "") ;;
        with-engine) kind=podman-engine ;;
        *) kind=podman ;;
    esac
    [ -z "${STUB_VERSION_FAILS:-}" ] || kind=fails
    [ -z "${STUB_VERSION_EMPTY:-}" ] || kind=empty
    case "$kind" in
        fails) echo "error during connect" >&2; return 1 ;;
        empty) return 0 ;;
    esac
    local platform="Docker Engine - Community"
    case "$kind" in podman*) platform="Podman Engine" ;; esac
    case "$*" in
        *Components*)
            case "$kind" in
                docker) printf '%s\n' Engine containerd runc docker-init ;;
                podman) printf '%s\n' "Podman Engine" ;;
                podman-engine) printf '%s\n' "Podman Engine" Engine ;;
            esac ;;
        *Platform*) echo "$platform" ;;
        *)
            printf '%s\n' "Client:" " Version: 29.1.2" "" "Server: $platform"
            case "$kind" in
                docker) printf '%s\n' " Engine:" "  Version: 29.1.2" " containerd:" "  Version: 1.7.27" \
                    " runc:" "  Version: 1.2.5" " docker-init:" "  Version: 0.19.0" ;;
                podman) printf '%s\n' " Podman Engine:" "  Version: 5.0.3" ;;
                podman-engine) printf '%s\n' " Podman Engine:" "  Version: 5.0.3" " Engine:" "  Version: 5.0.3" ;;
            esac ;;
    esac
}
