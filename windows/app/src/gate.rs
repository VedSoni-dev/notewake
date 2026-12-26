//! Sign in with publik, drawn in Notewake's own window. The sign-in page itself is a child window that keeps nothing.
use crate::publik::{GateUi, Screen};
use crate::App;
use serde_json::json;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::time::Duration;
use tauri::webview::{NewWindowResponse, PageLoadEvent};
use tauri::{AppHandle, Emitter, Manager, Url, WebviewUrl, WebviewWindowBuilder, WindowEvent};

pub struct Gate { pub app: AppHandle, /// Shown above the screen, for a 402.
    pub message: Option<String> }

impl GateUi for Gate {
    fn show(&mut self, s: &Screen, done: Arc<AtomicBool>) -> Option<&'static str> {
        let state = self.app.state::<App>();
        let (tx, rx) = mpsc::channel::<String>();
        *state.press.lock().unwrap() = Some(tx);
        let screen = json!({ "id": s.id, "title": s.title, "body": s.body, "note": s.note, "message": self.message, "buttons": s.buttons.iter().map(|b| json!({ "action": b.0, "label": b.1 })).collect::<Vec<_>>() });
        *state.gate.lock().unwrap() = Some(screen.clone());
        let _ = self.app.emit("gate", screen);
        let action = loop {
            if done.load(Ordering::SeqCst) { break None; }
            match rx.recv_timeout(Duration::from_millis(200)) {
                Ok(a) => if let Some(b) = s.buttons.iter().find(|b| b.0 == a) { break Some(b.0); },
                Err(mpsc::RecvTimeoutError::Timeout) => {}
                Err(_) => break None,
            }
        };
        let waiting = json!({ "id": "waiting" });
        *state.gate.lock().unwrap() = Some(waiting.clone()); let _ = self.app.emit("gate", waiting);
        action
    }
    fn open_url(&mut self, _url: &str) {} // the gate calls sign_in instead
    fn sign_in(&mut self) -> Option<Box<dyn FnOnce(&str) -> &'static str + '_>> { let app = self.app.clone(); Some(Box::new(move |u: &str| sign_in_window(&app, u))) }
}

/// Blocks until it ends: "done" once /embed/done has loaded, "closed" when the person closes the window. Never on the main thread.
fn sign_in_window(app: &AppHandle, embed_url: &str) -> &'static str {
    if let Some(old) = app.get_webview_window("publik-sign-in") { let _ = old.destroy(); }
    let (Some(main), Ok(url)) = (app.get_webview_window("main"), embed_url.parse::<Url>()) else { return "closed" };
    let (tx, rx) = mpsc::channel(); let done = tx.clone();
    let window = WebviewWindowBuilder::new(app, "publik-sign-in", WebviewUrl::External(url)).title("Sign in with publik").inner_size(480.0, 720.0)
        .incognito(true).on_new_window(|_, _| NewWindowResponse::Deny)
        .on_navigation(|url| matches!(url.scheme(), "https" | "http" | "about" | "blob" | "data"))
        .on_page_load(move |window, page| if matches!(page.event(), PageLoadEvent::Finished) && page.url().path().starts_with("/embed/done") {
            let _ = done.send("done"); let _ = window.close(); // after the done page loaded, so its server work is over
        })
        .parent(&main).and_then(|b| b.build());
    let Ok(window) = window else { return "closed" };
    window.on_window_event(move |e| if let WindowEvent::Destroyed = e { let _ = tx.send("closed"); });
    rx.recv().unwrap_or("closed")
}
