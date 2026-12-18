# Rift

Rift is a planned library for defining and reporting typed errors in [Rattle](https://github.com/anthropics/rattle). It will let callers inspect a failure programmatically while giving users a clear explanation.

**Status** — Design stage. No implementation has been released.

## First milestone

Represent a configuration error that wraps an integer parsing failure. Render a message that identifies the field and preserve the underlying cause so a caller can match on it without parsing the message.
