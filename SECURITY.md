# Blast security

Blast is an unversioned development toolchain. Please include the commit ID, operating system and CPU architecture in reports. There are no supported release branches yet.

## Report a vulnerability

Use [GitHub’s private reporting form](https://github.com/blastlang/blast/security/advisories/new) when available. If you cannot access the form, open a public issue asking for a private contact channel. Keep the vulnerability details private until a maintainer replies. [GitHub explains the reporting process](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately).

Include the smallest example that reproduces the problem, what you expected and what happened. Replace credentials, personal data and private paths with harmless examples. If a credential was exposed, revoke or rotate it promptly.

## Run code safely

The compiler produces native programs. Builds, test commands and examples can execute code with your account’s permissions. Review changes to the launcher, scripts, runtime and [bootstrapper](bootstrap/native.sh) and its [compiler seed](bootstrap/seed/compiler.ll.gz) before running them. A matching digest can detect damage. Someone who can change both the seed and its digest can make them agree.

Run unfamiliar contributions in a disposable environment without access to signing keys, personal files, cloud credentials or deployment services. Start with a fresh checkout and clean build outputs. Treat logs, binaries and patches from contributors as untrusted input.

## Review contributions

Review changes to dependencies, tests, test data and release tooling independently of the code they exercise. Rebuild a changed compiler from trusted inputs. Compare behavior against known results and run the negative tests. Keep release credentials away from pull request jobs. See GitHub’s [guidance on untrusted workflows](https://docs.github.com/en/actions/reference/security/secure-use).
