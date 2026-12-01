//! The MCP endpoint.
//!
//! Runs as a separate short-lived process (`sticky --mcp`) that bridges an MCP
//! client's stdio to the graphical instance over a Unix socket. Keeping the
//! bridge stateless is what allows many concurrent MCP invocations against one
//! authoritative note.

pub mod protocol;
pub mod server;
pub mod tools;
