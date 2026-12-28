# Verify a signature with Blast

[Blast verifier](../library/crypto.blast) · [Provider binding](../library/llvm/crypto.ll) · [Interoperability tests](../tests/check-crypto.sh)

## Verify a file

```sh
./blast crypto check --json
./blast crypto verify ml-dsa-65 trusted.der artifact.sig artifact
./blast crypto verify --json slh-dsa-sha2-128s trusted-slh.der artifact.slh.sig artifact
```

The first command creates disposable test material. The other two need your own trusted public key in DER SubjectPublicKeyInfo format, a detached signature and the exact signed bytes. Choose the expected algorithm and key from a trusted source. A public key delivered only alongside an untrusted download cannot establish who signed it. A valid signature verifies the supplied bytes. Artifact identity, version and rollback policy still need separate checks.

```blast
import { readBytes } from "std:io";
import { verifyMlDsa65 } from "std:crypto";

const publicKey = readBytes("trusted.der");
const message = readBytes("artifact");
const signature = readBytes("artifact.sig");
print(verifyMlDsa65(publicKey, message, signature));
```

`verifyMlDsa65` and `verifySlhDsaSha2_128s` take the public key, message and signature as `bytes`. They use the selected algorithm's pure, one-shot signature mode with an empty context. The binding checks key type, full input consumption, re-encoding and signature length before calling [OpenSSL EVP verification](https://docs.openssl.org/4.0/man3/EVP_DigestVerifyInit/). Only a successful verification returns `true`. The CLI exits unsuccessfully on rejection, input errors and provider failures.

A compatible installation of OpenSSL is optional. On this Mac, the driver discovers Homebrew installations. Set `BLAST_OPENSSL_PREFIX` to an absolute installation directory to select one explicitly. An invalid explicit path stops the link. Keep the matching dynamic library available at execution time. Ordinary programs on macOS use the system digest service for `sha256`. Linux also uses libcrypto for SHA-256. `cryptoVersion()` reports the linked library. Programs using the optional provider bypass the executable cache.

## Local evidence

`./blast crypto check` uses the installed OpenSSL CLI to sign a program and a binary suffix containing NUL and non-UTF-8 bytes. The compiled verifier must accept both signatures. It must reject a changed message, a changed signature, an empty signature, another key, trailing key bytes, non-key data, an empty key and the wrong algorithm for each signature. The test also disables the provider and requests a missing installation. Neither path can succeed.

`mlKem768SelfTest()` generates a fresh private key, transfers just its encoded public key to the sender and asks OpenSSL for [encapsulation](https://docs.openssl.org/4.0/man3/EVP_PKEY_encapsulate/) and decapsulation. It checks lengths and agreement inside the provider binding, clears the temporary secret buffers and releases both contexts. Applications receive only a Boolean result. The diagnostic command never prints secret values.

These checks passed on macOS arm64 with OpenSSL 4.1.1. Both sides used the same provider family. The test covers local interoperability only.
