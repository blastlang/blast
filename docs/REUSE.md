# Building on existing software

Blast’s original code and documentation use the [MIT License](../LICENSE). Third-party material keeps its own license.

## A review that scales

1. Prefer an upstream dependency with a stable interface. If a port is warranted, record the upstream URL, exact revision, individual files, authors, license text, local changes, affected artifacts and upgrade owner.
2. Read the actual license at the selected revision. Check exceptions, generated files, embedded code, fonts, test fixtures and transitive dependencies. Public availability alone does not grant broad reuse rights. [GitHub's licensing guidance](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository)
3. For substantial [MIT](https://opensource.org/license/mit) copies, preserve the original copyright and permission notice. For [Apache 2.0](https://www.apache.org/licenses/LICENSE-2.0) redistribution, include the license, mark modified files and retain the applicable notices and attributions. A translation into Blast still needs a provenance review.
4. Review copyleft, mixed licensing, unclear provenance and platform distribution terms before bundling. Seek permission or implement independently when needed. The [US Copyright Office](https://www.copyright.gov/help/faq/faq-protect.html) distinguishes an idea from its particular expression. Exact obligations depend on the code, use and jurisdiction.

Keep an interoperability test for each reused library. Updating an external implementation should leave the behavior of Blast code predictable.

## Unicode data

Blast maintainers generate the [case mapping tables](../library/unicode/data.blast) from the [Unicode 18.0.0 Character Database](https://www.unicode.org/Public/18.0.0/ucd/) by Unicode, Inc. Keep the [Unicode License v3 notice](../library/unicode/LICENSE.txt) with the data or its associated documentation, including when shipping a program containing these tables.

The [generator](../tools/unicode.blast) reads `UnicodeData.txt`, `SpecialCasing.txt`, `CaseFolding.txt` and `DerivedCoreProperties.txt`. It verifies the input digests, combines related mappings into ranges and keeps multi-scalar replacements separately. The source distribution includes the generator, tables and notice. Building a program needs no download.

To reproduce the tables, point the generator to the directory containing those four files.

```sh
./blast tools/unicode.blast /path/to/ucd | cmp - library/unicode/data.blast
```

The [normalization generator](../tools/unicode-forms.blast) also reads `DerivedNormalizationProps.txt`. It packs decomposition and composition mappings and combines adjacent combining classes into ranges. The [checker](../tools/check-unicode.blast) reads `NormalizationTest.txt` separately. It compares all five inputs in each row against the four expected forms and checks the remaining individual scalars.

```sh
./blast tools/unicode-forms.blast /path/to/ucd | cmp - library/unicode/forms.blast
./blast tools/check-unicode.blast /path/to/ucd
```

The [grapheme generator](../tools/unicode-graphemes.blast) combines `auxiliary/GraphemeBreakProperty.txt`, `DerivedCoreProperties.txt` and `emoji/emoji-data.txt` into [ranges](../library/unicode/boundaries.blast). Keep the original subdirectories. The checker reads `auxiliary/GraphemeBreakTest.txt` to verify each boundary and count.

```sh
./blast tools/unicode-graphemes.blast /path/to/ucd | cmp - library/unicode/boundaries.blast
```

When updating the Unicode version, review the license and context rules, update the digests and rerun the [Unicode tests](../tests/compiler/unicode.blast).

## Reproducible random streams

The [Blast implementation](../library/random.blast) follows [xoshiro256++ 1.0](https://prng.di.unimi.it/xoshiro256plusplus.c) by David Blackman and Sebastiano Vigna and [SplitMix64](https://prng.di.unimi.it/splitmix.c) by Sebastiano Vigna. The authors dedicated both reference programs to the public domain and granted permission to use, modify and distribute them for any purpose. Each Blast value stores its own state. The range, sampling and shuffle methods use Blast's checked types and explicit word operations.

| Reference | SHA-256 of the inspected source |
|---|---|
| xoshiro256++ 1.0 | `c60fa97279fea9da87b0ffa047eccb6f85d66102ce559aaed8bb5a7217809919` |
| SplitMix64 | `920282fcf60da413d5d823b4049b4962db16816de59d5cc63507d816f2938742` |

When updating the generator, Blast maintainers should check the [reference words and jumps](../tests/compiler/random.blast) and [stock simulation](../examples/restock.blast). A change in the sequence affects reproducibility.

## Commercial releases

You can sell software built with Blast and keep your application source private. The MIT License imposes no royalty or on-screen credit requirement. Include Blast’s copyright and permission notices when distributing copies or substantial portions of Blast.

The [native driver](../bootstrap/driver.sh) combines application code with runtime code for hosted builds. A practical way to preserve the notices is to ship the [LICENSE](../LICENSE) file with the executable, for example in a third-party notices directory. The same terms apply to the compiler and runtime. Check any additional libraries separately.

Keep the review focused on three questions:

1. What is used by the build tools alone? A compiler's license and the terms on what it emits can differ. For a concrete example, see the output rule in [GPLv3 section 2](https://opensource.org/license/gpl-3.0).
2. What goes to a customer? Check emitted template bodies, native libraries, runtime helpers, WASM, client bundles, dynamically loaded components, fonts, assets and installers. Keep notices alongside the artifact. Audit exports from every foreign package system.
3. What runs on hosted infrastructure? Review network-use clauses where applicable, including [AGPLv3 section 13](https://opensource.org/license/agpl-3.0) for modified covered programs. Keep deployment permissions distinct from redistribution.

## Inspect a build

On macOS, run `otool -L` on the executable to inspect its dynamic dependencies. The table records local observations for [the native toolchain](NATIVE.md).

| Artifact | Inputs reviewed | Finding |
|---|---|---|
| Native compiler and runtime | [Compiler](../compiler) and [library](../library) sources, the bootstrap seed and the host C toolchain | The inspected Mac Hello World binary depends on libSystem. The [document reader](../examples/read.blast) uses Blast’s [DEFLATE decoder](../library/formats/inflate.blast). The optional verifier links libcrypto. Review each target and distribution independently. |
| Test environment | Blast, POSIX shell, a C toolchain and host utilities | The standard tests run offline. Check separately installed providers independently. |

These findings describe this build only. A list of dynamic libraries alone cannot detect copied source or every static dependency. Each release still needs a review of the files and dependencies it ships.
