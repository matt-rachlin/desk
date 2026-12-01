//! sticky — a small piece of desktop state that the human and Claude share.
//!
//! ```text
//!                    HUMAN
//!                      |
//!             +--------v---------+
//!             |  Wayland window  |
//!             +--------+---------+
//!                      |
//!             +--------v---------+
//!             | authoritative    |
//!             | state (app.rs)   |
//!             +---+----------+---+
//!                 |          |
//!         storage.rs      server.rs (unix socket)
//!                                |
//!                       mcp/server.rs  (sticky --mcp)
//!                                |
//!                          stdio MCP -> Claude Code
//! ```

pub mod app;
pub mod attention;
pub mod config;
pub mod ipc;
pub mod mcp;
pub mod paths;
pub mod server;
pub mod state;
pub mod storage;
pub mod ui;
