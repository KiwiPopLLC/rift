# Rift release notes

## v0.1.0-preview.1

Attach context to a typed error while preserving its original cause. This is the first coordinated Rattle libraries developer preview.
Use the same tag for sibling libraries and the [pinned compiler](https://github.com/Abreto/rattle-prebuilt/releases/tag/build-3237c1496) on x86-64 Linux with AVX2.
API and manifest changes are possible before 1.0. Test with local, disposable data.

### Verification

The default [test manifest](crates) compiled and ran. The executable uses
`--unproved`. Separate AnTT theorem and typing checks passed for the following scope.

- Checked decimal accumulation, unsigned parsing and downcasts.
- Rendering, argument formatting and chain traversal still have open obligations.

The compiler binary and the behavior of the linked executable are outside the claim.
See the [preview guide](https://github.com/KiwiPopLLC/raxum/tree/v0.1.0-preview.1/docs) for the suite matrix, reproducible install and examples.
