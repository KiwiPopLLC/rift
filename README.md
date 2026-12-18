# Rift

Rift attaches typed error context to a [Rattle](https://github.com/anthropics/rattle)
`Result`. A field label borrows its byte array, and the wrapper owns the
original cause. Callers can render an explanation and still match the cause.

```rust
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

Rift keeps types and message lengths at compile time. The current API
uses declarative macros and explicit matching. It lacks dynamic downcasts,
format string expansion, procedural derives and backtrace capture.

## Reproduce the checks

Use Linux, Rustup, Git, Bash, GNU utilities, Python 3 and a C toolchain.
On ARM Linux install x86-64 QEMU user mode.
Use paths without whitespace. From this checkout, set up the sibling
Rattle tree once, then run the checks.

```bash
git clone https://github.com/anthropics/rattle.git ../rattle
git -C ../rattle checkout --detach 3237c1496bb7566637d2bacf51c67d8c984d4e56
rustup toolchain install nightly-2026-08-15 --profile minimal
(cd ../rattle/antt && cargo +nightly-2026-08-15 build --locked --release -p antt \
  --config profile.release.lto=false --config profile.release.codegen-units=16)
bash tools/test.sh ../rattle
```

The tests execute x86-64 Linux programs produced by Rattle Stage 0 with a
minimal bootstrap core. Stage 0 uses `--unproved` and does not verify source
contracts or borrows. Restrict this experiment to trusted local inputs.
