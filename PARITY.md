# Compatibility with anyhow and thiserror

[Reference source](https://github.com/dtolnay/anyhow/tree/d31ea48146d747359f550c4df79914b9c75aeefe/src) · [Upstream tests](https://github.com/dtolnay/anyhow/tree/d31ea48146d747359f550c4df79914b9c75aeefe/tests) · [Build and test](README.md#build-and-test)

## Reporting failures

Rift combines application error handling with declarative error definitions.
The second reference is [thiserror 2.0.21](https://docs.rs/thiserror/2.0.21/thiserror/).

| Workflow | Rift checks |
| --- | --- |
| Add context, inspect causes and handle failed conditions | [Context and macros](tests/chain.rt), [typed recovery](tests/recovery.rt) |
| Define wrappers and convert source errors | [Derives](tests/derive.rt), [optional sources](tests/optional.rt) |
| Format named values and preserve erased errors | [Templates](tests/template.rt), [named arguments](tests/named.rt), [boxed errors](tests/boxed.rt) |

Use a typed error while inspecting application-specific causes. The boxed
path is useful when callers need one return type for several concrete
errors. A failed downcast preserves the error. The
[boxed source tests](tests/derive.rt) cover both conversions, context and
transparent wrappers. Nested source frames support shared downcasts through
`Report::project_frame`. Mutable and owned box downcasts only reach values
stored individually.

[Diagnostic tests](tests/origin.rt) cover the disabled backtrace API,
macro call sites, optional sources, contexts, failed downcasts and boxing.
With `RUST_LIB_BACKTRACE=0`, Rust anyhow also reports a disabled backtrace
after adding context and failing a downcast. The separate origin accessor
is specific to Rift.

## Remaining differences

* Typed wrappers expose their source types. Type-erased boxes use mapped
  pages and static type identity. The port offers no Send/Sync guarantee
  or captured backtrace. Use the documented bootstrap core for downcasts.
* Error definitions use Rattle macros and explicit source declarations.
  The formatting grammar and supported field shapes are bounded. There
  is no blanket integration with Rust's standard error trait.
* Formatted macro messages hold 256 bytes. Comparison details in
  `ensure!` hold 96 bytes. Diagnostics rely on Rattle expression spelling
  and `Report` formatting. Complex expressions can omit operand values.

## Reproducing the checks

Follow the README for the manifests and any fixtures. The linked Rattle tests
exercise this port. The Rust links identify the reference behavior. The
self-hosted compiler's `--unproved` mode compiles these tests without
verifying source contracts. Run the resulting programs to check behavior.
