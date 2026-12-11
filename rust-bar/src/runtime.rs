//! The bar's runtime helpers on App: child processes (collected or
//! detached), timers, and fd/socket sources for the event loop.

use std::io::{Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::os::unix::process::CommandExt;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use smithay_client_toolkit::reexports::calloop::{
    generic::Generic,
    timer::{TimeoutAction, Timer},
    Interest, Mode, PostAction, RegistrationToken,
};

use crate::app::{App, ProcDone};

/// A child's pipe for the event loop: the reader and its fd.
struct Stream(Box<dyn Read>, std::os::fd::RawFd);

impl AsRawFd for Stream {
    fn as_raw_fd(&self) -> std::os::fd::RawFd {
        self.1
    }
}

impl std::os::fd::AsFd for Stream {
    fn as_fd(&self) -> std::os::fd::BorrowedFd<'_> {
        unsafe { std::os::fd::BorrowedFd::borrow_raw(self.1) }
    }
}

impl App {
    /// Runs `argv` with its stdout collected; `done` gets it when the process ends.
    /// Children die with the bar (PR_SET_PDEATHSIG).
    pub fn spawn(&mut self, tag: &str, argv: &[&str], done: fn(&mut App, ProcDone)) {
        if self.running.contains_key(tag) {
            return;
        }
        let mut cmd = Command::new(argv[0]);
        cmd.args(&argv[1..]).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null());
        unsafe {
            cmd.pre_exec(|| {
                // Its own process group, for kill().
                libc::setpgid(0, 0);
                libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
                Ok(())
            });
        }
        let Ok(mut child) = cmd.spawn() else {
            done(self, ProcDone { stdout: String::new(), ok: false });
            return;
        };
        let stdout = child.stdout.take().unwrap();
        let fd = stdout.as_raw_fd();
        unsafe {
            let fl = libc::fcntl(fd, libc::F_GETFL);
            libc::fcntl(fd, libc::F_SETFL, fl | libc::O_NONBLOCK);
        }
        self.running.insert(tag.into(), (Instant::now(), child.id()));
        let tag = tag.to_string();
        let mut buf = Vec::new();
        let mut child: Option<Child> = Some(child);
        let _ = self.handle.insert_source(Generic::new(stdout, Interest::READ, Mode::Level), move |_, out, app: &mut App| {
            let mut chunk = [0u8; 4096];
            loop {
                match unsafe { out.get_mut() }.read(&mut chunk) {
                    Ok(0) => {
                        let ok = child.take().and_then(|mut c| c.wait().ok()).map_or(false, |s| s.success());
                        app.running.remove(&tag);
                        let stdout = String::from_utf8_lossy(&buf).into_owned();
                        done(app, ProcDone { stdout, ok });
                        return Ok(PostAction::Remove);
                    }
                    Ok(n) => buf.extend_from_slice(&chunk[..n]),
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return Ok(PostAction::Continue),
                    Err(_) => return Ok(PostAction::Remove),
                }
            }
        });
    }

    /// Stops a helper: SIGTERM to a helper started under `tag`, and
    /// to the children it left in its process group. A helper counts as
    /// running until its stdout closes, and a grandchild holding that pipe
    /// (the keep-awake inhibitor's `sleep 5`) kept the tag for seconds after
    /// the helper died, so starting it again in that time did nothing;
    /// QProcess reports the exit as soon as its child is gone.
    pub fn kill(&mut self, tag: &str) {
        if let Some((_, pid)) = self.running.get(tag) {
            let pid = *pid as i32;
            unsafe {
                if libc::kill(-pid, libc::SIGTERM) != 0 {
                    libc::kill(pid, libc::SIGTERM);
                }
            }
        }
    }

    /// A long-running helper (nmcli monitor, dbus-monitor, systemd-inhibit):
    /// `on_line` for each line; kill(tag) stops it.
    pub fn spawn_lines(&mut self, argv: &[&str], on_line: fn(&mut App, &str)) {
        let tag = format!("lines:{}", argv.join(" "));
        self.spawn_lines_tagged(&tag, argv, on_line);
    }

    pub fn spawn_lines_tagged(&mut self, tag: &str, argv: &[&str], on_line: fn(&mut App, &str)) {
        self.spawn_stream(tag, argv, on_line, None, None);
    }

    /// A helper whose stdout (and stderr, if `on_err`) is handed over line by
    /// line, and an exit callback (`on_exit`, once both streams are closed
    /// and it is reaped).
    pub fn spawn_stream(&mut self, tag: &str, argv: &[&str], on_out: fn(&mut App, &str), on_err: Option<fn(&mut App, &str)>, on_exit: Option<fn(&mut App)>) {
        self.stream_child(tag, argv, None, on_out, on_err, move |app, _| {
            if let Some(f) = on_exit {
                f(app);
            }
        });
    }

    /// spawn_stream with `input` written to the helper's stdin, which is then
    /// closed - the way to hand it a secret: a command line is readable by
    /// every process (/proc/PID/cmdline) - and `on_exit` told whether it
    /// exited with status 0.
    pub fn spawn_stream_input(&mut self, tag: &str, argv: &[&str], input: &[u8], on_out: fn(&mut App, &str), on_err: Option<fn(&mut App, &str)>, on_exit: fn(&mut App, bool)) {
        self.stream_child(tag, argv, Some(input), on_out, on_err, on_exit);
    }

    /// Both of the above: `input`, if any, goes to its stdin.
    fn stream_child(&mut self, tag: &str, argv: &[&str], input: Option<&[u8]>, on_out: fn(&mut App, &str), on_err: Option<fn(&mut App, &str)>, on_exit: impl Fn(&mut App, bool) + Clone + 'static) {
        if self.running.contains_key(tag) {
            return;
        }
        let mut cmd = Command::new(argv[0]);
        let stderr = if on_err.is_some() { Stdio::piped() } else { Stdio::null() };
        let stdin = if input.is_some() { Stdio::piped() } else { Stdio::null() };
        cmd.args(&argv[1..]).stdin(stdin).stdout(Stdio::piped()).stderr(stderr);
        unsafe {
            cmd.pre_exec(|| {
                // Its own process group, for kill().
                libc::setpgid(0, 0);
                libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
                Ok(())
            });
        }
        let Ok(mut child) = cmd.spawn() else {
            on_exit(self, false);
            return;
        };
        // Written at once and never waited on: what does not fit in the pipe
        // (64 KiB) is dropped - a helper that reads less than all of it
        // (nmcli reads a line) must not hang the bar.
        if let (Some(input), Some(mut stdin)) = (input, child.stdin.take()) {
            unsafe {
                let fl = libc::fcntl(stdin.as_raw_fd(), libc::F_GETFL);
                libc::fcntl(stdin.as_raw_fd(), libc::F_SETFL, fl | libc::O_NONBLOCK);
            }
            let mut rest = input;
            while let Ok(n @ 1..) = stdin.write(rest) {
                rest = rest.get(n..).unwrap_or_default();
            }
        }
        self.running.insert(tag.into(), (Instant::now(), child.id()));
        let stdout = child.stdout.take().unwrap();
        let stderr = child.stderr.take();
        // The child is reaped when the last open stream closes.
        let state = std::rc::Rc::new(std::cell::RefCell::new((Some(child), 1 + stderr.is_some() as u8)));
        let mut streams: Vec<(Box<dyn Read>, std::os::fd::RawFd, fn(&mut App, &str))> = Vec::new();
        let fd = stdout.as_raw_fd();
        streams.push((Box::new(stdout), fd, on_out));
        if let (Some(e), Some(f)) = (stderr, on_err) {
            let fd = e.as_raw_fd();
            streams.push((Box::new(e), fd, f));
        }
        for (reader, fd, on_line) in streams {
            unsafe {
                let fl = libc::fcntl(fd, libc::F_GETFL);
                libc::fcntl(fd, libc::F_SETFL, fl | libc::O_NONBLOCK);
            }
            let tag = tag.to_string();
            let state = state.clone();
            let on_exit = on_exit.clone();
            let mut buf = Vec::new();
            let src = Generic::new(Stream(reader, fd), Interest::READ, Mode::Level);
            let _ = self.handle.insert_source(src, move |_, out, app: &mut App| {
                let mut chunk = [0u8; 4096];
                loop {
                    let r = unsafe { out.get_mut() }.0.read(&mut chunk);
                    if matches!(&r, Err(e) if e.kind() == std::io::ErrorKind::WouldBlock) {
                        return Ok(PostAction::Continue);
                    }
                    match r {
                        Ok(0) | Err(_) => {
                            // The last stream: reaped, and whether it exited with 0.
                            let last = {
                                let mut st = state.borrow_mut();
                                st.1 -= 1;
                                if st.1 == 0 {
                                    Some(st.0.take().and_then(|mut c| c.wait().ok()).is_some_and(|s| s.success()))
                                } else {
                                    None
                                }
                            };
                            if !buf.is_empty() {
                                let line = String::from_utf8_lossy(&buf).into_owned();
                                buf.clear();
                                on_line(app, &line);
                            }
                            if let Some(ok) = last {
                                app.running.remove(&tag);
                                on_exit(app, ok);
                            }
                            return Ok(PostAction::Remove);
                        }
                        Ok(n) => {
                            buf.extend_from_slice(&chunk[..n]);
                            while let Some(p) = buf.iter().position(|&b| b == b'\n') {
                                let line: Vec<u8> = buf.drain(..=p).collect();
                                on_line(app, String::from_utf8_lossy(&line[..line.len() - 1]).as_ref());
                            }
                        }
                    }
                }
            });
        }
    }

    /// Watches a directory (inotify): `changed(app, name)` for each file in
    /// it that is written, created, moved in or removed. Moved away or
    /// deleted (copy.sh moves the old one aside as its backup), it is
    /// watched again once its path is back - its parent is watched for that
    /// meanwhile - and each file in it counts as changed then: any may have,
    /// unseen.
    pub fn watch_dir(&mut self, dir: &str, changed: fn(&mut App, &str)) {
        let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
        if fd < 0 {
            return;
        }
        // Owns the fd from here: it closes on every way out.
        let file = unsafe { <std::fs::File as std::os::fd::FromRawFd>::from_raw_fd(fd) };
        let dir = dir.to_string();
        let base = std::path::Path::new(&dir).file_name().map(|b| b.to_string_lossy().into_owned()).unwrap_or_default();
        let Some(mut watch) = watch_path(fd, &dir) else { return };
        let _ = self.handle.insert_source(Generic::new(file, Interest::READ, Mode::Level), move |_, f, app: &mut App| {
            let mut buf = [0u8; 4096];
            loop {
                match unsafe { f.get_mut() }.read(&mut buf) {
                    Ok(n) if n > 0 => {
                        let mut off = 0;
                        while off + 16 <= n {
                            let field = |at: usize| buf.get(off + at..off + at + 4).and_then(|b| <[u8; 4]>::try_from(b).ok()).map_or(0, u32::from_ne_bytes);
                            let (wd, mask, len) = (field(0) as i32, field(4), field(12) as usize);
                            let name = buf.get(off + 16..(off + 16 + len).min(n)).unwrap_or_default();
                            let name = String::from_utf8_lossy(name.split(|b| *b == 0).next().unwrap_or_default()).into_owned();
                            off += 16 + len;
                            let lost = match watch {
                                Watch::Dir(w) if w == wd => {
                                    let gone = mask & (libc::IN_MOVE_SELF | libc::IN_DELETE_SELF | libc::IN_IGNORED) != 0;
                                    if !gone {
                                        changed(app, &name);
                                    }
                                    gone
                                }
                                // The name is back, or the parent went too.
                                Watch::Parent(p) if p == wd => name == base || mask & libc::IN_IGNORED != 0,
                                // A watch removed below, or the queue overflowed.
                                _ => false,
                            };
                            if lost {
                                // The old watch goes: a moved directory's would follow it.
                                let (Watch::Dir(old) | Watch::Parent(old)) = watch;
                                unsafe { libc::inotify_rm_watch(fd, old) };
                                let Some(w) = watch_path(fd, &dir) else { return Ok(PostAction::Remove) };
                                watch = w;
                                if let Watch::Dir(_) = w {
                                    each_file(app, &dir, changed);
                                }
                            }
                        }
                    }
                    _ => return Ok(PostAction::Continue),
                }
            }
        });
    }

    /// Calls `ready` whenever `fd` (owned elsewhere) is readable.
    pub fn watch_fd(&self, fd: std::os::fd::RawFd, ready: fn(&mut App)) -> Option<RegistrationToken> {
        let src = Generic::new(unsafe { smithay_client_toolkit::reexports::calloop::generic::FdWrapper::new(fd) }, Interest::READ, Mode::Level);
        self.handle
            .insert_source(src, move |_, _, app: &mut App| {
                ready(app);
                Ok(PostAction::Continue)
            })
            .ok()
    }

    /// Stops watching an fd (before it is closed).
    pub fn unwatch(&self, token: RegistrationToken) {
        self.handle.remove(token);
    }

    /// Restarts a one-shot timer by name: a debounce (Timer.restart()).
    pub fn debounce(&mut self, name: &'static str, delay: Duration, f: fn(&mut App)) {
        if let Some(t) = self.timers.remove(name) {
            self.handle.remove(t);
        }
        let tok = self.handle.insert_source(Timer::from_duration(delay), move |_, _, app: &mut App| {
            app.timers.remove(name);
            f(app);
            TimeoutAction::Drop
        });
        if let Ok(t) = tok {
            self.timers.insert(name, t);
        }
    }

    /// Image { asynchronous: true }: `work` runs on the decode thread and
    /// `done` gets its result back on the event loop.
    pub fn background<T: Send + 'static>(&self, work: impl FnOnce() -> T + Send + 'static, done: fn(&mut App, T)) {
        let tx = self.bg_tx.clone();
        let _ = self.bg_jobs.send(Box::new(move || {
            let v = work();
            let _ = tx.send(Box::new(move |app: &mut App| done(app, v)));
        }));
    }

    /// Timer.stop() for a debounce started under `name`.
    pub fn cancel_timer(&mut self, name: &str) {
        if let Some(t) = self.timers.remove(name) {
            self.handle.remove(t);
        }
    }

    pub fn is_running(&self, tag: &str) -> bool {
        self.running.contains_key(tag)
    }

    /// Fire and forget, in a session of its own.
    pub fn exec_detached(&self, argv: &[&str]) {
        let mut cmd = Command::new(argv[0]);
        cmd.args(&argv[1..]).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
        unsafe {
            cmd.pre_exec(|| {
                libc::setsid();
                Ok(())
            });
        }
        if let Ok(mut c) = cmd.spawn() {
            // Builder, not thread::spawn: that one panics - an abort here - when
            // the system cannot start a thread; then the child stays a zombie
            // until the bar exits instead.
            let _ = std::thread::Builder::new().spawn(move || {
                let _ = c.wait();
            });
        }
    }

    /// A repeating timer; `tick` returns false to stop it.
    pub fn every(&self, period: Duration, tick: fn(&mut App) -> bool) {
        let _ = self.handle.insert_source(Timer::from_duration(period), move |_, _, app| {
            if tick(app) {
                TimeoutAction::ToDuration(period)
            } else {
                TimeoutAction::Drop
            }
        });
    }

    /// `tick` at the start of every minute of the wall clock (a minute starts
    /// at the same instant in every zone), and at once when the wall clock is
    /// set or the machine resumes: an absolute CLOCK_REALTIME timerfd, which
    /// the kernel cancels then (ECANCELED) and which is armed again. False
    /// when there is no timerfd.
    pub fn every_minute(&self, tick: fn(&mut App)) -> bool {
        let fd = unsafe { libc::timerfd_create(libc::CLOCK_REALTIME, libc::TFD_NONBLOCK | libc::TFD_CLOEXEC) };
        if fd < 0 {
            return false;
        }
        let file = unsafe { <std::fs::File as std::os::fd::FromRawFd>::from_raw_fd(fd) };
        if !arm_minute(fd) {
            return false;
        }
        self.handle
            .insert_source(Generic::new(file, Interest::READ, Mode::Level), move |_, _, app: &mut App| {
                let mut n = [0u8; 8];
                if unsafe { libc::read(fd, n.as_mut_ptr().cast(), n.len()) } < 0 {
                    if std::io::Error::last_os_error().raw_os_error() != Some(libc::ECANCELED) {
                        return Ok(PostAction::Continue);
                    }
                    arm_minute(fd);
                }
                tick(app);
                Ok(PostAction::Continue)
            })
            .is_ok()
    }

    pub fn after(&self, delay: Duration, f: fn(&mut App)) {
        let _ = self.handle.insert_source(Timer::from_duration(delay), move |_, _, app| {
            f(app);
            TimeoutAction::Drop
        });
    }

    /// Reads lines from a connected stream socket for as long as it is open.
    pub fn watch_lines(&self, stream: UnixStream, on_line: fn(&mut App, &str)) {
        let _ = stream.set_nonblocking(true);
        let mut buf = Vec::new();
        let _ = self.handle.insert_source(Generic::new(stream, Interest::READ, Mode::Level), move |_, s, app: &mut App| {
            let mut chunk = [0u8; 16384];
            loop {
                match unsafe { s.get_mut() }.read(&mut chunk) {
                    Ok(0) => return Ok(PostAction::Remove),
                    Ok(n) => {
                        buf.extend_from_slice(&chunk[..n]);
                        while let Some(p) = buf.iter().position(|&b| b == b'\n') {
                            let line: Vec<u8> = buf.drain(..=p).collect();
                            on_line(app, String::from_utf8_lossy(&line[..line.len() - 1]).as_ref());
                        }
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return Ok(PostAction::Continue),
                    Err(_) => return Ok(PostAction::Remove),
                }
            }
        });
    }

    pub fn listen_unix(&self, listener: UnixListener, on_conn: fn(&mut App, UnixStream)) {
        let _ = listener.set_nonblocking(true);
        let _ = self.handle.insert_source(Generic::new(listener, Interest::READ, Mode::Level), move |_, l, app: &mut App| {
            while let Ok((c, _)) = l.accept() {
                on_conn(app, c);
            }
            Ok(PostAction::Continue)
        });
    }
}

/// What a watch_dir watch is on: the directory, or its parent while the
/// directory is gone.
#[derive(Clone, Copy)]
enum Watch {
    Dir(i32),
    Parent(i32),
}

/// A watch on `dir`; with no such directory, one on its parent for the
/// name to come back. None when neither can be watched.
fn watch_path(fd: std::os::fd::RawFd, dir: &str) -> Option<Watch> {
    use std::os::unix::ffi::OsStrExt;
    let c = std::ffi::CString::new(dir).ok()?;
    let mask = libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO | libc::IN_CREATE | libc::IN_DELETE | libc::IN_MOVE_SELF | libc::IN_DELETE_SELF | libc::IN_ONLYDIR;
    let add = || unsafe { libc::inotify_add_watch(fd, c.as_ptr(), mask) };
    let wd = add();
    if wd >= 0 {
        return Some(Watch::Dir(wd));
    }
    let parent = std::ffi::CString::new(std::path::Path::new(dir).parent()?.as_os_str().as_bytes()).ok()?;
    let pw = unsafe { libc::inotify_add_watch(fd, parent.as_ptr(), libc::IN_CREATE | libc::IN_MOVED_TO | libc::IN_ONLYDIR) };
    // It may have come back before the parent was watched.
    let wd = add();
    if wd >= 0 {
        if pw >= 0 {
            unsafe { libc::inotify_rm_watch(fd, pw) };
        }
        return Some(Watch::Dir(wd));
    }
    (pw >= 0).then_some(Watch::Parent(pw))
}

/// `changed` for each file in `dir`.
fn each_file(app: &mut App, dir: &str, changed: fn(&mut App, &str)) {
    let Ok(entries) = std::fs::read_dir(dir) else { return };
    for e in entries.flatten() {
        changed(app, &e.file_name().to_string_lossy());
    }
}

/// The next whole minute of CLOCK_REALTIME, then every 60 s, cancelled when
/// the clock is set.
fn arm_minute(fd: std::os::fd::RawFd) -> bool {
    let mut now = libc::timespec { tv_sec: 0, tv_nsec: 0 };
    unsafe { libc::clock_gettime(libc::CLOCK_REALTIME, &mut now) };
    let at = libc::itimerspec { it_interval: libc::timespec { tv_sec: 60, tv_nsec: 0 }, it_value: libc::timespec { tv_sec: (now.tv_sec / 60 + 1) * 60, tv_nsec: 0 } };
    unsafe { libc::timerfd_settime(fd, libc::TFD_TIMER_ABSTIME | libc::TFD_TIMER_CANCEL_ON_SET, &at, std::ptr::null_mut()) == 0 }
}

/// The thread every background() job runs on, in order - one, as Qt's
/// QQuickPixmapReader is one. A thread per image made glibc open an arena per
/// thread, and the decode buffers they had held stayed with the process: the
/// carousel, clipboard and overview opened three times each took the bar from
/// 54 to 165 MiB. Once the queue is empty the freed memory goes back.
pub fn decode_thread() -> std::sync::mpsc::Sender<Box<dyn FnOnce() + Send>> {
    let (tx, rx) = std::sync::mpsc::channel::<Box<dyn FnOnce() + Send>>();
    let _ = std::thread::Builder::new().name("decode".into()).spawn(move || loop {
        let job = match rx.try_recv() {
            Ok(job) => job,
            Err(std::sync::mpsc::TryRecvError::Disconnected) => break,
            Err(std::sync::mpsc::TryRecvError::Empty) => {
                unsafe { libc::malloc_trim(0) };
                match rx.recv() {
                    Ok(job) => job,
                    Err(_) => break,
                }
            }
        };
        job();
    });
    tx
}
