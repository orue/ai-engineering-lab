## What and why

<!-- One logical change. What changes for someone running the lab, and why. -->

## How it was checked

- [ ] `shellcheck`, `cspell` and `./tests/run.sh` pass (see [CONTRIBUTING.md](../CONTRIBUTING.md#checks-before-you-push))
- [ ] Tried on a server, on Docker, if it touches installers, compose files or the runtime helpers
- [ ] README, docs and CHANGELOG updated if users would notice

## Safety

- [ ] No secrets, passwords, tokens, hostnames or IP addresses
- [ ] No new dependency, download or `curl | sh` (or it's explained above)
- [ ] New images are pinned to a tag, new Actions to a commit

<!-- Changes to scripts/, compose/, configs/ and .github/ get a close read: they run as root or decide what a server exposes. -->
