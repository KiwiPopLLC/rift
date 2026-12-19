# Rift

Rift attaches typed error context to a [Rattle](https://github.com/anthropics/rattle)
`Result`. A field label borrows its byte array, and the wrapper owns the
original cause. Callers can render an explanation and still match the cause.

[anyhow and thiserror compatibility and remaining differences](PARITY.md)

```rattle
use rift::{field, parse_u32, render, ParseIntError};

fn main() -> u8 {
    let error = match field(b"port", parse_u32(b"80x0")) {
        Err(e) => e,
        Ok(_) => return 1,
    };
    let mut output = [0u8; 64];
    if let Err(_) = render(&error, &mut output) { return 2; }
    match error.cause {
        ParseIntError::InvalidDigit { offset: 2, byte: b'x' } => 0,
        _ => 3,
    }
}
```

The rendered message is `port: expected a decimal digit at byte 2`.
`parse_u32` accepts one or more ASCII decimal digits, including leading
zeroes. An empty input, invalid digit and first overflowing digit have
distinct variants. Byte offsets start at zero.

Use `field(name, result)` with any cause type. Successful values pass
through unchanged. Nested fields preserve each context layer. Implement
`Report::describe` to render custom causes with `Message::text` and
`Message::decimal`. Labels and text are copied verbatim. Supply UTF-8 bytes
for human-readable output.

`render` uses an inline scratch buffer the size of its destination. It
returns the number of bytes written without a trailing NUL. If the message
does not fit, it returns `TooSmall` and leaves the destination unchanged.

The [compiled tests](tests/main.rt) check nested context, the exact message,
matching after rendering, insufficient capacity and the limits of `u32`.

## Typed errors and context

Import `rift::Context` to call `parse_u32(b"x").context(b"port")`. A failed
result contains an `Error<Field<...>>`. Attach another label directly to the
error with `error.context(b"server")`. For labels that cost work, use
`rift::with_context!(result, make_label())`. The expression runs only on
failure and its borrowed bytes must outlive the error.

- `Error::new(cause)` preserves the concrete source. `as_ref()` borrows
  it and `into_inner()` returns ownership. A field exposes `source()` and
  `into_source()`. Implement `RootCause` to expose a typed `root_cause()`
  through every wrapper.
- Render the full error or just `error.display()` for the outer frame.
  `error.chain()` borrows a double-ended sequence of frames. Both
  `next()` and `next_back()` return `Err(End {})` at exhaustion. Custom
  multi-frame reports override `depth` and `describe_at` together.
- `Error::msg(b"offline")` and `rift::anyhow!(b"offline")` create a
  borrowed message error. In a function returning
  `Result<T, Error<Text<'static, 4>>>`, `rift::ensure!(port > 0, b"zero")`
  and `rift::bail!(b"high")` return early with four-byte labels.

Declare a leaf with `rift::error!(Missing, b"setting absent");`, then
wrap it with `rift::error!(Configuration, Missing, b"configuration");`.
`Configuration::from(Missing {})` provides a typed source and a context
frame. `rift::error!(transparent Application, Configuration);` forwards
the report without adding a frame. See the [executable examples](tests/chain.rt).

## Application errors

`#[derive(Drop, rift::Error)]` makes a transparent single-field tuple
struct or an enum of one-field tuple variants report its inner error.
For example, `struct BadNumber(ParseIntError);` gains `source()`,
`into_source()` and a `FromError<ParseIntError>` implementation. Import
`rift::ResultExt` to convert a result with `.convert::<BadNumber>()`.

Use `error_enum!` for custom labels and payloads. Its declarative syntax
accepts the helper attributes inside the macro body.

```rattle
use rift::{ParseIntError, ResultExt};

rift::error_enum! {
    enum Failure {
        #[error(b"absent")]
        Missing,
        #[error(b"HTTP ", code, b" retry=", retry)]
        Status { code: u32, retry: bool },
        #[error(b"port")]
        Port(#[from] ParseIntError),
        #[error(transparent)]
        Other(#[source] ParseIntError),
    }
}

fn main() -> u8 {
    match rift::parse_u32(b"x").convert::<Failure>() {
        Err(Failure::Port(ParseIntError::InvalidDigit { offset: 0, .. })) => 0,
        _ => 1,
    }
}
```

A `#[from]` payload creates a conversion. Use it once per source type.
A `#[source]` payload retains the cause without a conversion. A transparent
variant forwards the entire report. Match the enum to inspect each source.
Heterogeneous enums do not automatically implement a common `RootCause`.

## Formatting

`rift::format!(32; b"worker ", id)` builds a `Result<Owned<32>, TooSmall>`.
Pass the finished value to `Error::new` or `error.context_owned(label)`.
The latter preserves the typed label and cause in `ContextError`, with
`into_parts()` to recover both. Message parts may be byte arrays, booleans,
unsigned integers, `isize` values or custom reports. The formatter appends
parts in order. For manual formatting, `Message::new()` supports `unsigned`,
`signed`, `hex`, `boolean`, `text` and `finish()`.

`render_pretty` prints the outer frame and a numbered line per cause.
Like `render`, it writes nothing on overflow. The [compiled cases](tests/derive.rt)
exercise both forms of declaration, source matching, dynamic context,
signed and unsigned limits and partial-buffer protection.

### Positional messages

Use `rift::format!(64, b"port {} is outside {}..{}", port, 1u32, 65535u32)`
to render sequential placeholders into an owned message. Double a brace to
escape it. This comma form returns `Result<Owned<64>, FormatError>`. Its
error records the byte offset of an invalid placeholder, an unmatched
closing brace, an argument count mismatch or a capacity failure. The
semicolon form still concatenates literal parts without interpreting braces.

```rattle
use rift::{Error, Formatted};

fn check(port: u32) -> Result<u32, Error<Formatted>> {
    rift::ensure!(port > 0, b"invalid port {}", port);
    if port > 65535 { rift::bail!(b"port {} exceeds {}", port, 65535u32); }
    Ok(port)
}
```

The multi-argument forms of `anyhow!`, `ensure!` and `bail!` own up to
256 rendered bytes in `Error<Formatted>`. If formatting fails, inspect
`Formatted::Invalid` for the cause. No partial message is returned.
`rift::with_context!(result, b"line {}", index)` only evaluates its
format arguments on failure and preserves the original typed cause.
The [template tests](tests/template.rt) cover these cases.

### Named and indexed messages

```rattle
rift::error_enum! {
    enum RequestError {
        #[error(b"HTTP {code}, retry={retry}")]
        Status { code: u32, retry: bool },
    }
}

fn main() -> u8 {
    let msg = rift::format!(32, b"{file} at {line}", line = 8u32, file = b"config");
    match msg { Ok(_) => 0, Err(_) => 1 }
}
```

Use named arguments or a list of positional expressions. The same
syntax works in `anyhow!`, `bail!`, `ensure!` and `with_context!`.
Each expression is evaluated once even when a placeholder repeats.
Indices start at zero. In `b"{1} {} {0}"`, the anonymous placeholder
selects the first argument. Explicit indices leave that cursor unchanged.
Names are case-sensitive ASCII identifiers. Unknown names report
`MissingArgument` at the opening brace. Each explicit argument must be used.

For struct-like variants in `error_enum!`, a single byte-string label
can refer to the fields by name. Omit fields that should stay out of the
message. Invalid placeholders render their formatting diagnostic, and
insufficient capacity still leaves the caller's destination unchanged.
The incremental `Template::argument` interface accepts only sequential
placeholders. See the [named field tests](tests/named.rt).

Integer arguments support decimal width, binary, octal and hex (both
cases), alternate prefixes and zero padding. For example, `{code:#06x}`
renders 42 as `0x002a`. Negative non-decimal values retain their original
bit width. A width beyond the remaining buffer reports capacity at the
opening brace. Display placeholders accept left, right and center alignment
with a single UTF-8 scalar as fill. Width counts Unicode scalar values for UTF-8 text, while
the output buffer counts bytes. For example, `{:*^8}` renders -42 as
`**-42***`. Numeric `+` and zero padding keep the sign before the radix
prefix, so `{:+#08x}` renders 42 as `+0x0002a`. Dynamic width and precision
accept `usize` arguments such as `{value:width$.precision$}` or `{0:1$}`.
In `{:.*}` the precision consumes the next implicit argument before the
value. Missing counts and invalid types report errors at the opening brace.
Integer debug formats accept signs, alignment, zero padding, and lower
or uppercase hex such as `{:#06x?}` for `0x002a`. Boolean debug output
supports precision and alignment. Error reports keep their multiline
layout even if a width is supplied. Noninteger radix display formats
are unsupported.

Literal display precision such as `{:.2}` keeps at most two Unicode scalar
values in UTF-8 text or a boolean spelling. Truncation happens before
alignment and capacity checks. For example, `{:*^5.2}` formats `abc` as
`*ab**`. Integers ignore precision. A custom `Report` can override
`describe_precision` to honor it. The default preserves its ordinary
display. Backtrace capture remains open.

In a single-source variant, `#[error(b"port {0}")]` interpolates the
source's first display frame. The chain still includes that source, so
rendering the entire chain can show the cause twice, as with Rust
thiserror and anyhow. See [source cases](tests/derive.rt).

## Recovering a typed source

```rattle
use rift::{Error, ParseIntError, FromError};

rift::error_enum! {
    enum Config {
        #[error(b"port")]
        Port(#[from] ParseIntError),
        #[error(b"no configuration")]
        Absent,
    }
}

fn main() -> u8 {
    let error = Error::new(Config::from(ParseIntError::Empty)).context(b"start");
    if !error.is::<ParseIntError>() { return 1; }
    match error.downcast::<ParseIntError>() {
        Ok(ParseIntError::Empty) => 0, _ => 2,
    }
}
```

Use `downcast_ref::<T>()` or `downcast_mut::<T>()` to borrow the source.
Both return `Err(Mismatch {})` for a different variant. An owned
`downcast::<T>()` returns the source on success and the whole original
error on failure. Byte-array labels and nested `Error` wrappers forward
these operations. Typed context checks the label first. Successful
extraction drops the other parts of the error.

For a bare cause the compiler checks the possible targets through `Downcast<T>`.
`error_enum!` registers each `#[from]` variant. A single-source tuple
wrapper from `error!` or `#[derive(rift::Error)]` exposes its immediate
source. For a custom leaf use `rift::downcast!(MyError);`. For a
single-field variant use `rift::downcast!(App::Config, Config);`.
Register at most one variant per target type. Extract nested application
wrappers one at a time. A bare cause requires a registered target.

The [recovery tests](tests/recovery.rt) check mutation, mismatches,
typed conversion and preservation of the rendered context on failure.

Import `Context` for `result.with_context(make)` and `OptionContext` for
`option.context(label)` or `option.with_context(make)`. A zero-argument
function supplies the lazy label only on failure. The result form preserves
the typed cause. The missing-option form stores the label as the error.

## Build and test

Use the [self-hosted Rattle compiler at 3237c1496](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle#building-from-source)
on x86-64 Linux. Put its `rattle/build` directory on `PATH` and run these
commands in Bash from the repository root.

```bash
manifest=crates
mapfile -t inputs < <(sed 's/ /=/; s/ /,/g' "$manifest")
rattle build --unproved --crate-name app --output ./test-app \
    --library-crates core,os "${inputs[@]}" && ./test-app
```

A successful test exits with zero. This build skips proofs. Use trusted
local fixtures only.

Integer reports cover signed and unsigned 128-bit values. A 40-byte buffer fits the smallest signed value including its minus sign.

Cloning `Chain` copies the current traversal position without copying the errors. `nth` and `nth_back` consume skipped frames and the returned frame. An out-of-range index exhausts that iterator.

`rev()` reverses the remaining traversal, and `size_hint()` returns
`(len, Some(len))`. `Chain::default()` is empty. Use `Error::source()`
for the first cause after the outer display frame. Continue with
`Frame::source()` until it returns `core::Option::None`. A frame borrows
the error independently of the iterator that produced it.

`frame.is::<T>()` and `frame.downcast_ref::<T>()` inspect only the error
at that depth. For example, a transparent wrapper occupies its wrapped
error's position, and the next frame is the wrapped error's source.
A failed lookup returns `Mismatch`. For typed context labels and mutable
or consuming access, use the whole error's downcast methods instead.

Generated errors and built-in numeric causes support frame lookup. A
custom static leaf can include `rift::leaf_frame!();` inside its `Report`
implementation. A custom wrapper can implement `Report::project_frame`
to return `Projection::new(self)` at index zero and delegate later indices
to its source. This supports typed and boxed chains. Implementing only
`Report::frame_ref` supports typed chains. Reports without either hook, borrowed text
and label frames still render and participate in traversal, but return
`Mismatch` on frame lookup. See [the source tests](tests/derive.rt) for
the same transparent and named wrapper cases as Rust's thiserror.


`render_debug` matches Anyhow's cause indentation, including continuation lines and unnumbered single causes. It omits backtraces. `render_pretty` retains its original numbered layout.

Message-free `ensure!(condition)` returns `Error<Condition>` with the
condition text. Comparisons such as `ensure!(reply.code() == 200)` and
`ensure!(a + b * 2 <= limit)` evaluate each operand once, in order. The
diagnostic includes both values if the detail fits 96 bytes. This requires
a shared operand type implementing `Report`. The macro scans top-level
tokens and leaves parenthesized groups intact. Logical operators, control
flow, explicit generic calls and top-level `|` fall back to expression-only
diagnostics. Logical conditions preserve short-circuit evaluation.
Rift uses its bootstrap compiler’s expression spelling and `Report`
rendering, which can differ from Rust’s `stringify!` and `Debug`.

### Passing a typed cause to a macro

`rift::format_err!` is an alias for `rift::anyhow!`. It supports the same
typed causes, single messages and 256-byte formatted messages.

Single-expression `anyhow!` and `bail!` accept borrowed byte messages,
owned messages, existing Rift errors, and causes declared with Rift's
error macros. Passing an existing error preserves its context chain.
For a custom cause implementing `Report`, use
`rift::impl_into_error!(MyCause)` or implement `IntoError` directly.
The resulting `Error<E>` retains its concrete cause type. Downcasts
remain restricted to declared source paths.

A field named `source` supplies the cause by default. An explicit
`#[source]` takes precedence in either declaration order. For example,
`Request { id: u32, source: ParseIntError }` adds the parse error to
the chain even when the label only mentions the ID. Including
`{source}` in the template renders the first source frame in that
label. A sole field marked `#[from]` generates a conversion and also
acts as the source. See [nested named sources](tests/derive.rt).

### Formatting a report in a template

For an error with context, `{}` now displays the outermost frame.
Use `{:#}` to include the chain, which was the previous default for
templates. Direct `render` still writes the full report. `{:?}` uses
the multiline cause layout of `render_debug`. `{:#?}` writes nested
context and source blocks with quoted display text, matching anyhow
for string messages. Typed leaves use their display text by default
because Rattle has no general Rust Debug implementation. Override
`Report::describe_debug` to customize that representation.
See [format examples](tests/named.rt).

### Named error structs and conversions

```rust
rift::error_struct! {
    #[error(b"request {id}")]
    pub struct Request { pub id: u32, source: ParseIntError }
}

rift::error_enum! {
    enum App {
        #[error(b"network: {cause}")]
        Network { #[from] cause: Request },
        #[error(b"missing")]
        Missing,
    }
}
```

The struct macro accepts named fields with the same source selection and
formatting rules as an enum variant. A single named `#[from]` field
generates FromError, supports ResultExt::convert and registers a typed
downcast. Additional fields on such a conversion are rejected. Use
`#[source]` instead when the caller must supply other fields.
For optional causes, use `Option<E>`. A missing cause leaves just the
outer label. A conversion into a sole `#[from] Option<E>` field wraps
the supplied `E` in `Some`. A failed owned downcast preserves the
original error, including an empty field.

A single-field `#[error(transparent)]` wrapper forwards the inner frames
without adding a label or requiring a source annotation. An enum-wide
`#[error(b"failure {0}_{1}")]` supplies a default message for variants
that omit their own attribute. Individual variants can override it
with a message or `#[error(transparent)]`.
See [optional causes and wrappers](tests/optional.rt).
[The conversion tests](tests/derive.rt) check nested rendering, mutable
access and recovery of the original error on a failed downcast.

### Positional error fields

`error_enum!` accepts ordinary tuple variants with one to eight fields.
For example, `#[error(b"unexpected {0:#x}")] Code(u32)` formats a code
in hexadecimal. Numbered placeholders can reorder fields and use the
same format options as `rift::format!`. Plain tuple fields do not add
causes. Mark one field in any position with `#[source]` to combine a
cause with other data. A conversion with `#[from]` requires a single
field.

`error_struct!` supports unit and tuple errors as well as named fields.
Use `#[error(b"missing")] struct Missing;` for a unit error or
`#[error(b"range {0}..{1}")] struct Bounds(u32, u32);` for up to eight
positional fields. A single tuple field marked `#[source]` contributes
a cause. Marking it `#[from]` also implements conversion and downcasting.
See [typed struct examples](tests/derive.rt).

`Error::msg` uses `IntoError` and retains the concrete message type.
Integer and boolean values support typed recovery through context,
including mutation via `downcast_mut`. Borrowed text is stored in
`Text` and can be recovered as `&[u8; M]` with its original length.
An owned formatted message can be recovered as `Owned<N>` with its
original capacity. Downcasts still require a registered target type.

Native `&str` now works in `Error::msg`, single-expression `anyhow!` and
`bail!`, and as a formatting argument. Format patterns remain byte arrays.
Display precision counts Unicode scalars. Debug strings escape ASCII
controls, quotes and backslashes. Unicode printability tables are omitted.

`Error::context` and `Result::context` use `ContextLabel` to accept
`&str` and `Owned<N>` while keeping the existing `Field` return type
for byte labels. Code that specified the byte length via turbofish
should let the label type be inferred. Read a wrapper's label via
`as_ref().context`. The outermost matching typed label shadows an
inner label or cause of the same type during a downcast.

### Typed context labels

`Error::context` and `Result::context` also accept integer and boolean
values and concrete types registered by `impl_into_error!`, including
`error_struct!` and `error_enum!` types. Registration requires `Drop`
and supplies the `ContextLabel` implementation. For a standalone label
implementing `Report` and `Drop`, use `rift::context_label!(Worker);`
once. Omit that registration if the type already implements the trait.

Use `is`, `downcast_ref`, `downcast_mut` and `downcast` to search typed
labels from the outside in, then the cause and its registered projections.
A missing target returns a mismatch or the unchanged owned error.
Use `error.into_inner().into_parts()` to retain both label and cause.

```rattle
fn main() -> u8 {
    let mut error = rift::Error::msg(17u64).context(42u32);
    match error.downcast_mut::<u32>() {
        Ok(label) => *label = 43, Err(_) => return 1,
    }
    if *error.root_cause() != 17 { return 2; }
    match error.downcast::<u32>() { Ok(43) => 0, _ => 3 }
}
```

The [recovery tests](tests/recovery.rt) cover mutation, repeated types,
nested errors, lazy labels, same-size distinct types and drop order
against [anyhow](https://github.com/dtolnay/anyhow/blob/master/tests/test_downcast.rs).
Rift also exposes immediate `#[from]` sources inside generated wrappers.
Manually adding a variant projection with `downcast!(Enum::Variant, Ty)`
only adds it to the bare cause's lookup table.

Typed lookup through `ContextError` needs static labels and targets
supported by the compiler's type identity mechanism. Use Rift's
[bootstrap core](bootstrap/core/any.rt) with the supplied manifest.
It compares compiler witness tables before retyping a borrow or moving
a value. The standalone helpers are specific to this bootstrap core.
The self-hosted `--unproved` build does not verify their unsafe operations.

Built-in scalar causes, static strings, static byte messages, owned
messages and generated errors supply `downcast::ContextSource`. For a
custom static leaf, `rift::downcast!(MyError)` registers both lookups.
If you implement `Downcast` by hand, use `rift::context_sources!(MyError,
MySource)` once to list the supported immediate sources. The error itself
is included automatically. Byte-array context uses `Field` and remains
transparent to lookup. For a non-static typed label or borrowed message,
use the concrete wrapper's fields or `into_parts()` instead of dynamic
lookup. Rendering and direct access still work with borrowed data.

## Finding where an error began

Call `error.origin()` on a reportable `Error` or a `BoxError` to borrow
the first known `Location`. The `anyhow!`, `format_err!`, `ensure!`,
`bail!` and `with_context!` macros record their outer call site. Use
`Error::new(cause).with_origin(rift::location!())` to opt in at a
constructor. A plain constructor has no call site of its own.

A location displays as `file:line:column`. Its accessors expose the
compiler's file and module paths and one-based line and column. Context,
generated source wrappers, failed downcasts and both box conversions
preserve the original site. Custom wrappers can forward `Report::origin`.
Only format the location explicitly if build paths are safe to disclose.

Both error types expose `backtrace()`. As in Rattle's standard library,
`Backtrace::capture()` reports `BacktraceStatus::Disabled` regardless of
the environment. Forced capture reports `Unsupported`. There are no
stack frames. Error display and debug output stay unchanged.

## Returning unrelated errors

Use `BoxError` when a single return type must cover several unrelated
owned reports. The ordinary `Error<E>` path still needs no heap storage.

```rattle
fn failure(network: bool) -> Result<rift::BoxError, isize> {
    if network { rift::BoxError::new(-111isize) }
    else { rift::BoxError::new(rift::ParseIntError::Empty) }
}
```

`BoxError::new` and its consuming `context` require static reports with
`Drop`. Each call maps a page-rounded block on Linux and consumes its
inputs even on failure (-12 for allocation failure, -75 for unsupported
size or alignment). Destruction walks the list iteratively. Recovery
searches from the outermost label inward using compiler type identity.
A failed owned downcast returns the original box. A successful one
releases the rest of the chain. Use `Error::from_boxed` to wrap the box
with the typed API.

As in [anyhow's boxed conversions](https://docs.rs/anyhow/latest/anyhow/struct.Error.html),
`into_boxed_dyn_error` hides the concrete error from downcasts while
`reallocate_into_boxed_dyn_error_without_backtrace` keeps it accessible.
Both allocate here. Rift has no backtrace capture or Send/Sync guarantee.
For both conversions, use `source()`, `root_cause()` or `chain()` and
`Frame::downcast_ref` to borrow typed causes inside a preassembled report.
Transparent wrappers forward the wrapped error's sources. The box's own
downcasts still target explicitly boxed values and labels. Attach labels
after boxing for mutable or owned recovery.
`root_cause()` returns a frame or `End` for an empty custom report.
Each boxed value has 4096 bytes of rendering scratch space, in addition
to the caller's output bound. Overflow leaves the destination unchanged.
