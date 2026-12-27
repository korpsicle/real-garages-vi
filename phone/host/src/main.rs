//! Sunshine's phone host. From phone-kit 0.3.0 by dazacode (MIT OR Apache-2.0, third_party/phone-kit), renamed so both
//! can be installed, without its file access and money samples.
//!
//! Started by plugins/rgvi-phone.asi. Talks JSON lines: commands on stdin, messages on
//! stdout, its own log on stderr (the plugin sends that to real_garages_phone.log).
//!
//! One hidden WebView2 renders the open app at 690 x 1206 (a 345 x 603 CSS viewport at 2x).
//! While an app is open the browser sends a JPEG each time the page has changed (stream.rs); it is
//! written to `scripts/real_garages_phone/frames/` and announced with `{"t":"frame",...}`, so a
//! still page costs the game nothing. If no picture comes that way, the page is captured up to 30
//! times a second as before (capture.rs). WebView2 itself is only created when the phone comes out
//! ("warm") or the first app opens; until then the host is a few megabytes.
//!
//! `--render <app> --frames <n>` renders an app without the game (for tests) and exits.
#![windows_subsystem = "windows"]

mod apps;
mod capture;
mod stream;

use std::cell::RefCell;
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::io::{BufRead, Write};
use std::path::{Path, PathBuf};
use std::sync::mpsc;
use std::time::{Duration, Instant};

use serde_json::{json, Value};
use webview2_com::Microsoft::Web::WebView2::Win32::*;
use webview2_com::{
    AddScriptToExecuteOnDocumentCreatedCompletedHandler, CoTaskMemPWSTR, CoreWebView2EnvironmentOptions,
    CreateCoreWebView2ControllerCompletedHandler, CreateCoreWebView2EnvironmentCompletedHandler,
    NavigationStartingEventHandler, NewWindowRequestedEventHandler, WebMessageReceivedEventHandler,
};
use windows::core::{w, Interface, PWSTR};
use windows::Win32::Foundation::*;
use windows::Win32::System::Com::*;
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Threading::*;
use windows::Win32::UI::HiDpi::*;
use windows::Win32::UI::WindowsAndMessaging::*;

/// The phone screen's render target size (Palmshift and vise-trailer use the same).
pub const W: i32 = 690;
pub const H: i32 = 1206;
const ZOOM: f64 = 2.0;
const FRAME_SLOTS: u64 = 8;
const CAPTURE_EVERY: Duration = Duration::from_millis(33);
/// Pictures of the stream reach the game at most this often: each is a new texture there.
const PICTURE_EVERY: Duration = Duration::from_millis(24);
/// Without a picture for this long after an app opened, the stream is given up for the captures.
const STREAM_PATIENCE: Duration = Duration::from_millis(1500);
/// Posted when a command has come in.
const WM_COMMANDS: u32 = WM_APP + 1;
const HOST_NAME: &str = "app.rgvi-phone";

/// Prints one message line on stdout (the plugin turns it into a Luau event).
pub fn send(v: Value) {
    let mut out = std::io::stdout().lock();
    let _ = writeln!(out, "{v}");
    let _ = out.flush();
}

pub fn log(m: impl AsRef<str>) {
    let mut err = std::io::stderr().lock();
    let _ = writeln!(err, "{}", m.as_ref());
    let _ = err.flush();
}

struct Args {
    vise: PathBuf,
    pid: Option<u32>,
    render: Option<String>,
    frames: u32,
    debug: bool,
    demo: bool,
    pad: Vec<String>,
}

fn args() -> Result<Args, String> {
    let mut a = Args { vise: PathBuf::new(), pid: None, render: None, frames: 1, debug: false, demo: false, pad: Vec::new() };
    let mut it = std::env::args().skip(1);
    while let Some(k) = it.next() {
        match k.as_str() {
            "--vise" => a.vise = it.next().map(PathBuf::from).ok_or("--vise needs a folder")?,
            "--pid" => a.pid = it.next().and_then(|p| p.parse().ok()),
            "--render" => a.render = it.next(),
            "--frames" => a.frames = it.next().and_then(|n| n.parse().ok()).unwrap_or(1),
            "--debug" => a.debug = true,
            "--demo" => a.demo = true,
            "--pad" => {
                a.pad = it.next().unwrap_or_default().split(',').map(|b| b.trim().to_string()).filter(|b| !b.is_empty()).collect()
            }
            other => return Err(format!("unknown argument {other}")),
        }
    }
    if !a.vise.join("scripts").is_dir() {
        return Err(format!("{} has no scripts folder (--vise must be VISE's folder)", a.vise.display()));
    }
    Ok(a)
}

/// Everything the window's timer works on. Lives on the UI thread only.
struct Host {
    hwnd: HWND,
    root: PathBuf,   // scripts\real_garages_phone
    frames: PathBuf, // scripts\real_garages_phone\frames
    debug: bool,
    rx: mpsc::Receiver<String>,
    game: Option<HANDLE>,
    view: Option<View>,
    app: Option<String>,
    seq: u64,
    last_hash: u64,
    last_capture: Instant,
    capturing: bool,
    streaming: bool,          // pictures come by themselves (else the timer captures)
    opened: Instant,
    seen: u32,                // pictures of the stream since the app opened
    waiting: Option<Vec<u8>>, // the newest picture, not sent yet
    sent: Instant,
    pressed: Option<Instant>, // when the last button was given to the page, until a picture follows
    times: Vec<u32>,          // from a button to its picture, ms, for the log
    render: Option<(u32, u32)>, // (frames wanted, frames written) in --render mode
    pad: std::collections::VecDeque<String>, // --pad: buttons pressed one by one in --render mode
    next_pad: Instant,
    quit: bool,
}

struct View {
    controller: ICoreWebView2Controller,
    webview: ICoreWebView2,
}

thread_local! {
    static HOST: RefCell<Option<Host>> = const { RefCell::new(None) };
    /// Set while WebView2 starts: its waits pump messages, and the timer must not run then.
    static STARTING: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    /// --demo: game calls get an empty answer, for previews without the game.
    static DEMO: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

fn with_host<R>(f: impl FnOnce(&mut Host) -> R) -> Option<R> {
    HOST.with(|h| h.borrow_mut().as_mut().map(f))
}

fn main() {
    let a = match args() {
        Ok(a) => a,
        Err(e) => {
            log(format!("rgvi-phone-host: {e}"));
            std::process::exit(2);
        }
    };
    if let Err(e) = run(a) {
        log(format!("rgvi-phone-host: {e}"));
        std::process::exit(3);
    }
}

fn run(a: Args) -> Result<(), String> {
    unsafe {
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok().map_err(|e| e.to_string())?;
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    }
    let root = a.vise.join("scripts").join("real_garages_phone");
    let frames = root.join("frames");
    std::fs::create_dir_all(&frames).map_err(|e| format!("cannot create {}: {e}", frames.display()))?;
    for e in std::fs::read_dir(&frames).into_iter().flatten().flatten() {
        let _ = std::fs::remove_file(e.path());
    }

    // stdin lines go to the UI thread through a channel; a message wakes it for each, and the timer
    // takes what came while WebView2 was starting.
    let hwnd = create_window()?;
    let window = hwnd.0 as isize;
    let wake = move || unsafe {
        let _ = PostMessageW(Some(HWND(window as *mut _)), WM_COMMANDS, WPARAM(0), LPARAM(0));
    };
    let (tx, rx) = mpsc::channel::<String>();
    if a.render.is_none() {
        std::thread::spawn(move || {
            for line in std::io::stdin().lock().lines() {
                let Ok(line) = line else { break };
                if tx.send(line).is_err() {
                    break;
                }
                wake();
            }
            let _ = tx.send(r#"{"t":"quit"}"#.into());
            wake();
        });
    }

    let game = a.pid.and_then(|pid| unsafe { OpenProcess(PROCESS_SYNCHRONIZE, false, pid).ok() });
    let host = Host {
        hwnd,
        root: root.clone(),
        frames,
        debug: a.debug,
        rx,
        game,
        view: None,
        app: None,
        seq: 0,
        last_hash: 0,
        last_capture: Instant::now(),
        capturing: false,
        streaming: true,
        opened: Instant::now(),
        seen: 0,
        waiting: None,
        sent: Instant::now(),
        pressed: None,
        times: Vec::new(),
        render: a.render.as_ref().map(|_| (a.frames, 0)),
        pad: a.pad.into_iter().collect(),
        next_pad: Instant::now() + Duration::from_millis(1500),
        quit: false,
    };
    HOST.with(|h| *h.borrow_mut() = Some(host));
    if a.demo {
        DEMO.with(|d| d.set(true));
    }

    send(json!({"t": "apps", "list": apps::scan(&root)}));
    if let Some(app) = a.render {
        open(&app);
    }
    log("rgvi-phone-host ready");

    unsafe {
        SetTimer(Some(hwnd), 1, 16, None);
        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
            if with_host(|h| h.quit).unwrap_or(true) {
                break;
            }
        }
    }
    with_host(|h| {
        if let Some(v) = h.view.take() {
            unsafe {
                let _ = v.controller.Close();
            }
        }
    });
    Ok(())
}

fn create_window() -> Result<HWND, String> {
    unsafe {
        let instance = GetModuleHandleW(None).map_err(|e| e.to_string())?;
        let class = WNDCLASSW {
            lpfnWndProc: Some(window_proc),
            hInstance: instance.into(),
            lpszClassName: w!("RealGaragesPhoneHost"),
            ..Default::default()
        };
        RegisterClassW(&class);
        // A real, shown window far off screen: WebView2 keeps rendering it (a hidden one is throttled).
        let hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            w!("RealGaragesPhoneHost"),
            w!("Sunshine phone host"),
            WS_POPUP,
            -20000,
            -20000,
            W,
            H,
            None,
            None,
            Some(instance.into()),
            None,
        )
        .map_err(|e| e.to_string())?;
        let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        Ok(hwnd)
    }
}

extern "system" fn window_proc(hwnd: HWND, msg: u32, wp: WPARAM, lp: LPARAM) -> LRESULT {
    if msg == WM_TIMER {
        tick();
        return LRESULT(0);
    }
    if msg == WM_COMMANDS {
        commands();
        return LRESULT(0);
    }
    unsafe { DefWindowProcW(hwnd, msg, wp, lp) }
}

/// What came in on stdin.
fn commands() {
    if STARTING.with(|s| s.get()) {
        return;
    }
    let lines: Vec<String> = with_host(|h| h.rx.try_iter().collect()).unwrap_or_default();
    for line in lines {
        match serde_json::from_str::<Value>(&line) {
            Ok(v) => command(&v),
            Err(e) => log(format!("bad command ({e}): {line}")),
        }
    }
}

/// Every 16 ms: commands, the game's health, a picture that waits, and a capture when one is due.
fn tick() {
    if STARTING.with(|s| s.get()) {
        return;
    }
    commands();
    let game_gone = with_host(|h| {
        h.game.is_some_and(|g| unsafe { WaitForSingleObject(g, 0) } == WAIT_OBJECT_0)
    })
    .unwrap_or(false);
    if game_gone {
        log("the game is gone; quitting");
        with_host(|h| h.quit = true);
        unsafe { PostQuitMessage(0) };
        return;
    }
    let press = with_host(|h| {
        if h.view.is_none() || h.pad.is_empty() || Instant::now() < h.next_pad {
            return None;
        }
        h.next_pad = Instant::now() + Duration::from_millis(400);
        h.pad.pop_front()
    })
    .flatten();
    if let Some(b) = press {
        log(format!("pad {b}"));
        post_to_page(&json!({"t": "pad", "b": b}));
    }
    show_waiting();
    with_host(|h| {
        if h.streaming && h.app.is_some() && h.view.is_some() && h.seen == 0 && h.opened.elapsed() > STREAM_PATIENCE {
            log("no picture came by itself; capturing the page instead");
            give_up_stream(h);
        }
    });
    let due = with_host(|h| {
        !h.streaming
            && h.view.is_some() && h.app.is_some() && !h.capturing && h.last_capture.elapsed() >= CAPTURE_EVERY
    })
    .unwrap_or(false);
    if due {
        start_capture();
    }
}

fn command(v: &Value) {
    let t = v["t"].as_str().unwrap_or("");
    match t {
        "hello" | "apps" => {
            let root = with_host(|h| h.root.clone()).unwrap();
            send(json!({"t": "apps", "list": apps::scan(&root)}));
        }
        "open" => {
            if let Some(app) = v["app"].as_str() {
                open(app);
            }
        }
        // The phone is out: the browser starts now, so the app opens at once when it is chosen.
        "warm" => {
            if with_host(|h| h.view.is_none()).unwrap_or(false) {
                if let Err(e) = make_view() {
                    log(format!("WebView2 could not start yet: {e}"));
                }
            }
        }
        "close" => close(),
        "quit" => {
            close();
            with_host(|h| h.quit = true);
            unsafe { PostQuitMessage(0) };
        }
        // Everything else is for the page: buttons, replies to calls, events.
        "pad" | "reply" | "event" => {
            if t == "pad" {
                with_host(|h| h.pressed = Some(Instant::now()));
            }
            post_to_page(v)
        }
        other => log(format!("unknown command {other}")),
    }
}

fn post_to_page(v: &Value) {
    with_host(|h| {
        if let Some(view) = &h.view {
            let text = v.to_string();
            let text = CoTaskMemPWSTR::from(text.as_str());
            unsafe {
                if let Err(e) = view.webview.PostWebMessageAsJson(*text.as_ref().as_pcwstr()) {
                    log(format!("could not post to the page: {e}"));
                }
            }
        }
    });
}

fn make_view() -> Result<(), String> {
    STARTING.with(|s| s.set(true));
    let made = create_view();
    STARTING.with(|s| s.set(false));
    made.map(|view| {
        with_host(|h| h.view = Some(view));
    })
}

fn open(app: &str) {
    let Some(root) = with_host(|h| h.root.clone()) else { return };
    let Some(entry) = apps::entry(&root, app) else {
        log(format!("no app {app}"));
        send(json!({"t": "exit", "app": app, "why": "missing"}));
        return;
    };
    if with_host(|h| h.view.is_none()).unwrap_or(false) {
        if let Err(e) = make_view() {
            log(format!("WebView2 could not start: {e}"));
            send(json!({"t": "exit", "app": app, "why": "webview2"}));
            return;
        }
    }
    with_host(|h| {
        h.app = Some(app.to_string());
        h.last_hash = 0;
        h.opened = Instant::now();
        h.seen = 0;
        h.waiting = None;
        h.pressed = None;
        let view = h.view.as_ref().unwrap();
        let url = format!("https://{HOST_NAME}/apps/{app}/{entry}");
        let url = CoTaskMemPWSTR::from(url.as_str());
        unsafe {
            if let Ok(w8) = view.webview.cast::<ICoreWebView2_8>() {
                let _ = w8.SetIsMuted(false);
            }
            if let Err(e) = view.webview.Navigate(*url.as_ref().as_pcwstr()) {
                log(format!("navigate failed: {e}"));
            }
            if h.streaming {
                if let Err(e) = stream::start(&view.webview) {
                    log(format!("the page's stream did not start: {e}"));
                    h.streaming = false;
                }
            }
        }
    });
    log(format!("opened {app}"));
}

fn close() {
    with_host(|h| {
        if h.app.take().is_some() {
            h.waiting = None;
            if !h.times.is_empty() {
                h.times.sort_unstable();
                log(format!(
                    "{} buttons, from one to its picture: {} ms as a rule, {} at most ({})",
                    h.times.len(),
                    h.times[h.times.len() / 2],
                    h.times[h.times.len() - 1],
                    if h.streaming { "stream" } else { "captures" }
                ));
                h.times.clear();
            }
            if let Some(view) = &h.view {
                if h.streaming {
                    stream::stop(&view.webview);
                }
                unsafe {
                    if let Ok(w8) = view.webview.cast::<ICoreWebView2_8>() {
                        let _ = w8.SetIsMuted(true);
                    }
                    let _ = view.webview.Navigate(w!("about:blank"));
                }
            }
            log("closed");
        }
    });
}

fn create_view() -> Result<View, String> {
    let (hwnd, root, debug, render) = with_host(|h| (h.hwnd, h.root.clone(), h.debug, h.render.is_some())).unwrap();
    // --render gets its own profile, so previews never touch the storage of the apps in the game.
    let data = std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("real-garages-vi")
        .join(if render { "WebView2-render" } else { "WebView2" });
    let data_w = CoTaskMemPWSTR::from(data.to_string_lossy().as_ref());
    let options = CoreWebView2EnvironmentOptions::default();
    // Without the graphics card: the game keeps it busy, and each picture would wait there behind the game's frames. A
    // page this small is drawn by the processor in a few milliseconds.
    unsafe {
        options.set_additional_browser_arguments(
            "--disable-background-timer-throttling --disable-renderer-backgrounding \
             --disable-backgrounding-occluded-windows --disable-gpu --autoplay-policy=no-user-gesture-required"
                .to_string(),
        );
    }
    let options: ICoreWebView2EnvironmentOptions = options.into();

    let (tx, rx) = mpsc::channel();
    CreateCoreWebView2EnvironmentCompletedHandler::wait_for_async_operation(
        Box::new(move |handler| unsafe {
            CreateCoreWebView2EnvironmentWithOptions(None, *data_w.as_ref().as_pcwstr(), &options, &handler)
                .map_err(webview2_com::Error::WindowsError)
        }),
        Box::new(move |code, env| {
            code?;
            tx.send(env.ok_or_else(|| windows::core::Error::from(E_POINTER))).expect("channel");
            Ok(())
        }),
    )
    .map_err(|e| format!("{e:?}"))?;
    let env = rx.recv().map_err(|e| e.to_string())?.map_err(|e| e.to_string())?;

    let (tx, rx) = mpsc::channel();
    CreateCoreWebView2ControllerCompletedHandler::wait_for_async_operation(
        Box::new(move |handler| unsafe {
            env.CreateCoreWebView2Controller(hwnd, &handler).map_err(webview2_com::Error::WindowsError)
        }),
        Box::new(move |code, c| {
            code?;
            tx.send(c.ok_or_else(|| windows::core::Error::from(E_POINTER))).expect("channel");
            Ok(())
        }),
    )
    .map_err(|e| format!("{e:?}"))?;
    let controller = rx.recv().map_err(|e| e.to_string())?.map_err(|e| e.to_string())?;

    unsafe {
        // Exact pixels whatever the monitor's scale: 1.0 raster scale, 2x zoom.
        if let Ok(c3) = controller.cast::<ICoreWebView2Controller3>() {
            let _ = c3.SetShouldDetectMonitorScaleChanges(false);
            let _ = c3.SetRasterizationScale(1.0);
        }
        controller.SetBounds(RECT { left: 0, top: 0, right: W, bottom: H }).map_err(|e| e.to_string())?;
        controller.SetZoomFactor(ZOOM).map_err(|e| e.to_string())?;
        controller.SetIsVisible(true).map_err(|e| e.to_string())?;
        if let Ok(c2) = controller.cast::<ICoreWebView2Controller2>() {
            let _ = c2.SetDefaultBackgroundColor(COREWEBVIEW2_COLOR { A: 255, R: 0, G: 0, B: 0 });
        }
    }
    let webview = unsafe { controller.CoreWebView2() }.map_err(|e| e.to_string())?;

    unsafe {
        let settings = webview.Settings().map_err(|e| e.to_string())?;
        let _ = settings.SetAreDefaultContextMenusEnabled(false);
        let _ = settings.SetAreDevToolsEnabled(debug);
        let _ = settings.SetIsStatusBarEnabled(false);
        let _ = settings.SetIsZoomControlEnabled(false);
        let _ = settings.SetAreDefaultScriptDialogsEnabled(false);
        // Apps and the SDK are served from scripts\real_garages_phone as https://app.rgvi-phone/.
        let w3 = webview.cast::<ICoreWebView2_3>().map_err(|e| e.to_string())?;
        let folder = CoTaskMemPWSTR::from(root.to_string_lossy().as_ref());
        w3.SetVirtualHostNameToFolderMapping(
            w!("app.rgvi-phone"),
            *folder.as_ref().as_pcwstr(),
            COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW,
        )
        .map_err(|e| e.to_string())?;
    }

    // The page SDK, put into every app page before its own scripts run.
    let sdk = std::fs::read_to_string(root.join("sdk").join("phone.js"))
        .map_err(|e| format!("cannot read sdk/phone.js: {e}"))?;
    let boot = format!("if (location.host === '{HOST_NAME}') {{\n{sdk}\n}}");
    let wv = webview.clone();
    AddScriptToExecuteOnDocumentCreatedCompletedHandler::wait_for_async_operation(
        Box::new(move |handler| unsafe {
            let js = CoTaskMemPWSTR::from(boot.as_str());
            wv.AddScriptToExecuteOnDocumentCreated(*js.as_ref().as_pcwstr(), &handler)
                .map_err(webview2_com::Error::WindowsError)
        }),
        Box::new(|code, _id| code),
    )
    .map_err(|e| format!("{e:?}"))?;

    // Messages from the page: calls into the game, closing the app, logs.
    unsafe {
        let mut token = 0i64;
        webview
            .add_WebMessageReceived(
                &WebMessageReceivedEventHandler::create(Box::new(|_wv, args| {
                    let Some(args) = args else { return Ok(()) };
                    let mut source = PWSTR::null();
                    if args.Source(&mut source).is_ok() {
                        let source = CoTaskMemPWSTR::from(source).to_string();
                        if !source.starts_with(&format!("https://{HOST_NAME}/")) {
                            return Ok(());
                        }
                    }
                    let mut msg = PWSTR::null();
                    if args.WebMessageAsJson(&mut msg).is_ok() {
                        let msg = CoTaskMemPWSTR::from(msg).to_string();
                        if let Ok(v) = serde_json::from_str::<Value>(&msg) {
                            from_page(v);
                        }
                    }
                    Ok(())
                })),
                &mut token,
            )
            .map_err(|e| e.to_string())?;
        // Only our own pages: anything else is refused before it loads.
        webview
            .add_NavigationStarting(
                &NavigationStartingEventHandler::create(Box::new(|_wv, args| {
                    let Some(args) = args else { return Ok(()) };
                    let mut uri = PWSTR::null();
                    args.Uri(&mut uri)?;
                    let uri = CoTaskMemPWSTR::from(uri).to_string();
                    if !(uri.starts_with(&format!("https://{HOST_NAME}/")) || uri == "about:blank") {
                        log(format!("refused navigation to {uri}"));
                        args.SetCancel(true)?;
                    }
                    Ok(())
                })),
                &mut token,
            )
            .map_err(|e| e.to_string())?;
        webview
            .add_NewWindowRequested(
                &NewWindowRequestedEventHandler::create(Box::new(|_wv, args| {
                    if let Some(args) = args {
                        args.SetHandled(true)?;
                    }
                    Ok(())
                })),
                &mut token,
            )
            .map_err(|e| e.to_string())?;
    }
    if let Err(e) = stream::listen(&webview, picture) {
        log(format!("the page's stream cannot be heard: {e}"));
        with_host(|h| h.streaming = false);
    }
    log("WebView2 started");
    Ok(View { controller, webview })
}

fn from_page(v: Value) {
    let app = with_host(|h| h.app.clone()).flatten();
    match v["t"].as_str().unwrap_or("") {
        "call" if DEMO.with(|d| d.get()) => post_to_page(&demo_reply(&v)),
        "call" => send(json!({
            "t": "call",
            "id": v["id"],
            "app": app,
            "fn": v["fn"],
            "args": v.get("args").cloned().unwrap_or(json!([])),
        })),
        "exit" => send(json!({"t": "exit", "app": app})),
        "emit" => send(json!({"t": "emit", "app": app, "name": v["name"], "v": v["v"]})),
        "log" => log(format!("[{}] {}", app.unwrap_or_default(), v["m"].as_str().unwrap_or(""))),
        other => log(format!("unknown page message {other}")),
    }
}

/// An empty answer to every game call (--demo).
fn demo_reply(v: &Value) -> Value {
    json!({"t": "reply", "id": v["id"], "ok": true, "v": null})
}

/// Captures from here on, for as long as the host runs.
fn give_up_stream(h: &mut Host) {
    h.streaming = false;
    h.waiting = None;
    if let Some(view) = &h.view {
        stream::stop(&view.webview);
    }
}

/// A picture of the stream. One that differs from the last goes to the game, now or as soon as it may.
fn picture(bytes: Vec<u8>) {
    let good = with_host(|h| {
        if h.app.is_none() || !h.streaming {
            return false;
        }
        h.seen += 1;
        if h.seen == 1 {
            let size = stream::size(&bytes);
            log(format!("first picture after {} ms, {size:?}", h.opened.elapsed().as_millis()));
            if size.is_some_and(|(w, _)| w < W as u32) {
                log("it is too small; capturing the page instead");
                give_up_stream(h);
                return false;
            }
        }
        h.waiting = Some(bytes);
        true
    })
    .unwrap_or(false);
    if good {
        show_waiting();
    }
}

fn show_waiting() {
    let bytes = with_host(|h| {
        if h.waiting.is_none() || h.sent.elapsed() < PICTURE_EVERY {
            return None;
        }
        h.sent = Instant::now();
        h.waiting.take()
    })
    .flatten();
    if bytes.is_some() {
        done_picture(bytes);
    }
}

fn start_capture() {
    let started = with_host(|h| {
        let view = h.view.as_ref()?;
        h.capturing = true;
        h.last_capture = Instant::now();
        Some(view.webview.clone())
    })
    .flatten();
    if let Some(webview) = started {
        if let Err(e) = capture::jpeg(&webview, Box::new(done_capture)) {
            log(format!("capture failed: {e}"));
            with_host(|h| h.capturing = false);
        }
    }
}

fn done_capture(bytes: Option<Vec<u8>>) {
    with_host(|h| h.capturing = false);
    done_picture(bytes);
}

fn done_picture(bytes: Option<Vec<u8>>) {
    let next = with_host(|h| {
        let bytes = bytes?;
        h.app.as_ref()?;
        let mut hasher = DefaultHasher::new();
        bytes.hash(&mut hasher);
        let hash = hasher.finish();
        if hash == h.last_hash && h.render.is_none() {
            return None;
        }
        h.last_hash = hash;
        if let Some(at) = h.pressed.take() {
            h.times.push(at.elapsed().as_millis() as u32);
        }
        h.seq += 1;
        let name = format!("f{}.jpg", h.seq % FRAME_SLOTS);
        Some((h.frames.clone(), name, bytes, h.seq))
    })
    .flatten();
    let Some((dir, name, bytes, seq)) = next else { return };
    if let Err(e) = write_atomic(&dir, &name, &bytes) {
        log(format!("cannot write a frame: {e}"));
        return;
    }
    send(json!({"t": "frame", "path": format!("real_garages_phone/frames/{name}"), "seq": seq, "bytes": bytes.len()}));
    let finished = with_host(|h| {
        if let Some((want, got)) = &mut h.render {
            *got += 1;
            if *got >= *want {
                h.quit = true;
                return true;
            }
        }
        false
    })
    .unwrap_or(false);
    if finished {
        unsafe { PostQuitMessage(0) };
    }
}

fn write_atomic(dir: &Path, name: &str, bytes: &[u8]) -> std::io::Result<()> {
    let tmp = dir.join(format!("{name}.tmp"));
    std::fs::write(&tmp, bytes)?;
    std::fs::rename(&tmp, dir.join(name))
}
