//! The graphical instance's local IPC server.
//!
//! Accepting connections and reading their bytes happens on background
//! threads; every request is then handed to the GTK main context, which owns
//! the authoritative state. Nothing outside the main thread ever touches the
//! note.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::sync::mpsc;
use std::thread;
use std::time::Duration;

use crate::ipc::{self, Request, Response};

/// A request plus the channel its reply must go back on.
pub type Job = (Request, mpsc::Sender<Response>);

#[derive(Debug)]
pub enum BindError {
    /// Another graphical instance already owns the socket.
    AlreadyRunning,
    Io(String),
}

impl std::fmt::Display for BindError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::AlreadyRunning => write!(f, "a sticky window is already running"),
            Self::Io(m) => write!(f, "{m}"),
        }
    }
}

/// Claim the socket, taking over a stale one left by a crashed instance.
///
/// The connect probe is what distinguishes "already running" from "the last
/// process died without unlinking its socket".
pub fn bind(socket: &Path) -> Result<UnixListener, BindError> {
    if let Some(parent) = socket.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|e| BindError::Io(format!("cannot create {}: {e}", parent.display())))?;
    }

    if socket.exists() {
        if UnixStream::connect(socket).is_ok() {
            return Err(BindError::AlreadyRunning);
        }
        log::warn!("removing stale socket {}", socket.display());
        std::fs::remove_file(socket)
            .map_err(|e| BindError::Io(format!("cannot remove {}: {e}", socket.display())))?;
    }

    UnixListener::bind(socket)
        .map_err(|e| BindError::Io(format!("cannot bind {}: {e}", socket.display())))
}

/// A bound socket that unlinks itself on drop.
pub struct Server {
    path: PathBuf,
}

impl Server {
    /// Start accepting connections. Requests arrive on the returned channel;
    /// the receiver must be drained on the GTK main context.
    pub fn start(listener: UnixListener, path: PathBuf) -> (Self, async_channel::Receiver<Job>) {
        // Bounded so a runaway client cannot grow the queue without limit;
        // senders block, which is the correct backpressure for a request/reply
        // protocol.
        let (tx, rx) = async_channel::bounded::<Job>(64);

        thread::Builder::new()
            .name("sticky-ipc".into())
            .spawn(move || {
                for stream in listener.incoming() {
                    match stream {
                        Ok(stream) => {
                            let tx = tx.clone();
                            // One thread per connection: each blocks only on
                            // its own reply.
                            if let Err(e) = thread::Builder::new()
                                .name("sticky-ipc-conn".into())
                                .spawn(move || serve_connection(stream, tx))
                            {
                                log::error!("cannot spawn connection thread: {e}");
                            }
                        }
                        Err(e) => {
                            log::error!("ipc accept failed: {e}");
                            break;
                        }
                    }
                }
                log::info!("ipc listener stopped");
            })
            .expect("spawn ipc listener thread");

        (Self { path }, rx)
    }

    pub fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for Server {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

fn serve_connection(stream: UnixStream, tx: async_channel::Sender<Job>) {
    let timeout = Some(Duration::from_secs(30));
    let _ = stream.set_read_timeout(timeout);
    let _ = stream.set_write_timeout(timeout);

    let mut writer = match stream.try_clone() {
        Ok(w) => w,
        Err(e) => {
            log::error!("ipc connection setup failed: {e}");
            return;
        }
    };
    let mut reader = BufReader::new(stream);

    let mut line = String::new();
    match reader.read_line(&mut line) {
        Ok(0) => return, // client hung up
        Ok(_) => {}
        Err(e) => {
            log::error!("ipc read failed: {e}");
            return;
        }
    }

    let response = match serde_json::from_str::<Request>(line.trim_end()) {
        Ok(req) => {
            log::info!("ipc request {}", describe(&req));
            dispatch(req, &tx)
        }
        Err(e) => Response::error("bad_request", format!("cannot parse request: {e}")),
    };

    let mut encoded = match serde_json::to_string(&response) {
        Ok(s) => s,
        Err(e) => {
            log::error!("cannot encode response: {e}");
            return;
        }
    };
    encoded.push('\n');
    if let Err(e) = writer
        .write_all(encoded.as_bytes())
        .and_then(|()| writer.flush())
    {
        log::error!("ipc write failed: {e}");
    }
}

/// Hand the request to the main thread and wait for its reply.
fn dispatch(req: Request, tx: &async_channel::Sender<Job>) -> Response {
    let (reply_tx, reply_rx) = mpsc::channel();
    if tx.send_blocking((req, reply_tx)).is_err() {
        return Response::error("shutting_down", "the sticky window is shutting down");
    }
    match reply_rx.recv_timeout(Duration::from_secs(20)) {
        Ok(r) => r,
        Err(e) => {
            log::error!("no reply from the ui thread: {e}");
            Response::error("timeout", "the sticky window did not respond")
        }
    }
}

/// Log the request shape and payload size — never the note's contents.
fn describe(req: &Request) -> String {
    match req {
        Request::Get => "get".into(),
        Request::Status => "status".into(),
        Request::Append { text, alert } => {
            format!("append bytes={} alert={alert}", text.len())
        }
        Request::Set { text } => format!("set bytes={}", text.len()),
        Request::Clear => "clear".into(),
        Request::Alert => "alert".into(),
        Request::StopAlert => "stop_alert".into(),
    }
}

/// Whether an instance is already listening (used by the single-instance check).
pub fn already_running(socket: &Path) -> bool {
    ipc::is_running(socket)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_socket(tag: &str) -> PathBuf {
        let mut p = std::env::temp_dir();
        p.push(format!("sticky-sock-{}-{tag}", std::process::id()));
        let _ = std::fs::remove_file(&p);
        p
    }

    #[test]
    fn describe_never_includes_note_contents() {
        let req = Request::Append {
            text: "confidential text".into(),
            alert: true,
        };
        let line = describe(&req);
        assert!(!line.contains("confidential"), "{line}");
        assert!(line.contains("bytes=17"), "{line}");
    }

    #[test]
    fn binding_twice_reports_already_running() {
        let path = temp_socket("dup");
        let first = bind(&path).expect("first bind succeeds");
        let (_server, _rx) = Server::start(first, path.clone());

        match bind(&path) {
            Err(BindError::AlreadyRunning) => {}
            other => panic!("expected AlreadyRunning, got {other:?}"),
        }
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_stale_socket_file_is_reclaimed() {
        let path = temp_socket("stale");
        // A socket file with nothing listening — what a crash leaves behind.
        drop(UnixListener::bind(&path).unwrap());
        assert!(path.exists());
        assert!(bind(&path).is_ok(), "stale socket should be reclaimed");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_request_reaches_the_main_thread_and_its_reply_reaches_the_client() {
        let path = temp_socket("roundtrip");
        let listener = bind(&path).unwrap();
        let (_server, rx) = Server::start(listener, path.clone());

        // Stand in for the GTK main context.
        let worker = thread::spawn(move || {
            let (req, reply) = rx.recv_blocking().expect("a job arrives");
            assert_eq!(req, Request::Status);
            let mut r = Response::default();
            r.ok = true;
            r.attention = Some("idle".into());
            reply.send(r).unwrap();
        });

        let resp = ipc::request(&path, &Request::Status).expect("client call succeeds");
        assert!(resp.ok);
        assert_eq!(resp.attention.as_deref(), Some("idle"));
        worker.join().unwrap();
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn a_malformed_line_gets_a_structured_error() {
        let path = temp_socket("malformed");
        let listener = bind(&path).unwrap();
        let (_server, _rx) = Server::start(listener, path.clone());

        let mut stream = UnixStream::connect(&path).unwrap();
        stream.write_all(b"{not json}\n").unwrap();
        let mut line = String::new();
        BufReader::new(stream).read_line(&mut line).unwrap();

        let resp: Response = serde_json::from_str(line.trim_end()).unwrap();
        assert!(!resp.ok);
        assert_eq!(resp.error.as_deref(), Some("bad_request"));
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn the_client_reports_not_running_when_nothing_listens() {
        let path = temp_socket("absent");
        assert!(!already_running(&path));
        assert_eq!(
            ipc::request(&path, &Request::Status).unwrap_err(),
            ipc::ClientError::NotRunning
        );
    }
}
