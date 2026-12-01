use std::process::ExitCode;

use sticky::config::Config;
use sticky::server::{self, BindError};
use sticky::storage::Storage;
use sticky::{app, mcp, paths};

const USAGE: &str = "\
sticky — a sticky note shared between you and Claude

Usage:
  sticky            Show the note (starts it, or focuses the running one)
  sticky --mcp      Run the MCP endpoint for the running note, over stdio
  sticky --version  Print the version
  sticky --help     Print this message

Configuration: $XDG_CONFIG_HOME/sticky/config.toml
State:         $XDG_STATE_HOME/sticky/
";

fn main() -> ExitCode {
    // Logs go to stderr, so they never corrupt the stdio JSON-RPC channel.
    env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("sticky=info"))
        .format_timestamp_secs()
        .init();

    let args: Vec<String> = std::env::args().skip(1).collect();
    match args
        .iter()
        .map(String::as_str)
        .collect::<Vec<_>>()
        .as_slice()
    {
        [] => run_gui(),
        ["--mcp"] => run_mcp(),
        ["--help" | "-h"] => {
            print!("{USAGE}");
            ExitCode::SUCCESS
        }
        ["--version" | "-V"] => {
            println!("sticky {}", env!("CARGO_PKG_VERSION"));
            ExitCode::SUCCESS
        }
        other => {
            eprintln!("sticky: unrecognised arguments: {}\n", other.join(" "));
            eprint!("{USAGE}");
            ExitCode::from(2)
        }
    }
}

fn run_gui() -> ExitCode {
    let config = match Config::load_default() {
        Ok(c) => c,
        Err(e) => {
            eprintln!("sticky: {e}");
            return ExitCode::from(2);
        }
    };

    let socket = match paths::socket_path() {
        Ok(p) => p,
        Err(e) => {
            eprintln!("sticky: {e}");
            return ExitCode::from(2);
        }
    };

    // Claiming the socket is the single-instance check: exactly one note per
    // user, so two windows can never diverge over one state file.
    let listener = match server::bind(&socket) {
        Ok(l) => l,
        Err(BindError::AlreadyRunning) => {
            println!("sticky is already running.");
            return ExitCode::SUCCESS;
        }
        Err(e) => {
            eprintln!("sticky: {e}");
            return ExitCode::from(1);
        }
    };

    let storage = match Storage::default_location() {
        Ok(s) => s,
        Err(e) => {
            eprintln!("sticky: {e}");
            return ExitCode::from(2);
        }
    };

    // Dropping this at the end of main unlinks the socket.
    let (_server, jobs) = server::Server::start(listener, socket);
    log::info!("sticky {} starting", env!("CARGO_PKG_VERSION"));

    match app::run(config, storage, jobs) {
        0 => ExitCode::SUCCESS,
        code => ExitCode::from(code.clamp(0, 255) as u8),
    }
}

fn run_mcp() -> ExitCode {
    let config = match Config::load_default() {
        Ok(c) => c,
        Err(e) => {
            eprintln!("sticky: {e}");
            return ExitCode::from(2);
        }
    };
    if !config.mcp.enabled {
        eprintln!("sticky: MCP is disabled in configuration (mcp.enabled = false)");
        return ExitCode::from(2);
    }

    let socket = match paths::socket_path() {
        Ok(p) => p,
        Err(e) => {
            eprintln!("sticky: {e}");
            return ExitCode::from(2);
        }
    };

    match mcp::server::run(socket, config.mcp.auto_start_gui) {
        0 => ExitCode::SUCCESS,
        code => ExitCode::from(code.clamp(0, 255) as u8),
    }
}
