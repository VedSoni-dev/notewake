//! Development on a Mac only. NOTEWAKE_SCRIPT=steps.txt drives the real window and has it draw itself to PNG files:
//! "js CODE" runs code in the page, "wait MS" waits, "shot FILE" saves a picture, "log CODE" prints a value, "dark"/"light" set the look, "quit" ends.
use objc2_app_kit::{NSBitmapImageFileType, NSBitmapImageRep, NSImage};
use objc2_foundation::{NSDictionary, NSError};
use std::sync::mpsc;
use std::time::Duration;
use tauri::{AppHandle, Manager};

pub fn start(app: AppHandle) {
    let Some(path) = std::env::var_os("NOTEWAKE_SCRIPT") else { return };
    std::thread::spawn(move || {
        let text = std::fs::read_to_string(path).unwrap_or_default();
        std::thread::sleep(Duration::from_millis(1500));
        for l in text.lines() {
            let (what, rest) = l.split_once(' ').unwrap_or((l, ""));
            let Some(w) = app.get_webview_window("main") else { return };
            match what {
                "js" => { let _ = w.eval(rest); }
                "log" => { let (tx, rx) = mpsc::channel(); let _ = w.eval_with_callback(rest, move |v| { let _ = tx.send(v); }); println!("{rest} => {}", rx.recv_timeout(Duration::from_secs(5)).unwrap_or("no answer".into())); }
                "wait" => std::thread::sleep(Duration::from_millis(rest.parse().unwrap_or(500))),
                "dark" => { let _ = w.set_theme(Some(tauri::Theme::Dark)); }
                "light" => { let _ = w.set_theme(Some(tauri::Theme::Light)); }
                "size" => if let Some((a, b)) = rest.split_once('x') { let _ = w.set_size(tauri::LogicalSize::new(a.parse().unwrap_or(1240.0), b.parse().unwrap_or(780.0))); },
                "quit" => app.exit(0),
                "shot" => {
                    let (tx, rx) = mpsc::channel(); let file = rest.to_string();
                    let _ = w.with_webview(move |v| unsafe {
                        let view: &objc2_web_kit::WKWebView = &*v.inner().cast();
                        let done = block2::RcBlock::new(move |image: *mut NSImage, _e: *mut NSError| {
                            let ok = image.as_ref().and_then(|i| i.TIFFRepresentation()).and_then(|t| NSBitmapImageRep::imageRepWithData(&t))
                                .and_then(|r| r.representationUsingType_properties(NSBitmapImageFileType::PNG, &NSDictionary::new())).is_some_and(|p| std::fs::write(&file, p.to_vec()).is_ok());
                            let _ = tx.send(ok);
                        });
                        view.takeSnapshotWithConfiguration_completionHandler(None, &done);
                    });
                    println!("shot {rest}: {}", rx.recv_timeout(Duration::from_secs(10)).unwrap_or(false));
                }
                _ => {}
            }
        }
    });
}
