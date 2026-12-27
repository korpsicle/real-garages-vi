//! The page as a stream: the browser itself sends a JPEG each time the page has changed (the DevTools protocol's
//! screencast), so nothing is asked for on a timer and a still page sends nothing.

use serde_json::Value;
use webview2_com::Microsoft::Web::WebView2::Win32::*;
use webview2_com::{
    CallDevToolsProtocolMethodCompletedHandler, CoTaskMemPWSTR, DevToolsProtocolEventReceivedEventHandler,
};
use windows::core::PWSTR;

fn send(webview: &ICoreWebView2, method: &str, params: &str) -> windows::core::Result<()> {
    let name = method.to_string();
    let method = CoTaskMemPWSTR::from(method);
    let params = CoTaskMemPWSTR::from(params);
    let done = CallDevToolsProtocolMethodCompletedHandler::create(Box::new(move |result, _| {
        if let Err(e) = result {
            crate::log(format!("{name}: {e}"));
        }
        Ok(())
    }));
    unsafe { webview.CallDevToolsProtocolMethod(*method.as_ref().as_pcwstr(), *params.as_ref().as_pcwstr(), &done) }
}

/// Hears the stream's pictures. Once for a view, before the first `start`.
pub fn listen(webview: &ICoreWebView2, mut picture: impl FnMut(Vec<u8>) + 'static) -> windows::core::Result<()> {
    let event = CoTaskMemPWSTR::from("Page.screencastFrame");
    let wv = webview.clone();
    unsafe {
        let receiver = webview.GetDevToolsProtocolEventReceiver(*event.as_ref().as_pcwstr())?;
        let mut token = 0i64;
        receiver.add_DevToolsProtocolEventReceived(
            &DevToolsProtocolEventReceivedEventHandler::create(Box::new(move |_, args| {
                let Some(args) = args else { return Ok(()) };
                let mut json = PWSTR::null();
                args.ParameterObjectAsJson(&mut json)?;
                let json = CoTaskMemPWSTR::from(json).to_string();
                let Ok(v) = serde_json::from_str::<Value>(&json) else { return Ok(()) };
                // Answered before anything else: with two unanswered the browser drops pictures, the last one too.
                if let Some(id) = v["sessionId"].as_i64() {
                    let _ = send(&wv, "Page.screencastFrameAck", &format!("{{\"sessionId\":{id}}}"));
                }
                if let Some(bytes) = v["data"].as_str().and_then(base64) {
                    picture(bytes);
                }
                Ok(())
            })),
            &mut token,
        )?;
        std::mem::forget(receiver); // (kept as long as the host runs: with it gone nothing might be heard)
    }
    Ok(())
}

pub fn start(webview: &ICoreWebView2) -> windows::core::Result<()> {
    send(webview, "Page.enable", "{}")?;
    let params = format!(
        "{{\"format\":\"jpeg\",\"quality\":90,\"maxWidth\":{},\"maxHeight\":{},\"everyNthFrame\":1}}",
        crate::W,
        crate::H
    );
    send(webview, "Page.startScreencast", &params)
}

pub fn stop(webview: &ICoreWebView2) {
    let _ = send(webview, "Page.stopScreencast", "{}");
}

pub fn base64(s: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(s.len() / 4 * 3);
    let (mut all, mut bits) = (0u32, 0u32);
    for c in s.bytes() {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            b'=' => break,
            _ => return None,
        };
        all = all << 6 | u32::from(v);
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((all >> bits) as u8);
        }
    }
    Some(out)
}

/// Width and height of a JPEG, from its frame header.
pub fn size(d: &[u8]) -> Option<(u32, u32)> {
    let mut i = 2;
    while i + 9 < d.len() && d[i] == 0xFF {
        let two = |at: usize| u32::from(d[at]) << 8 | u32::from(d[at + 1]);
        if (0xC0..=0xC2).contains(&d[i + 1]) {
            return Some((two(i + 7), two(i + 5)));
        }
        i += 2 + two(i + 2) as usize;
    }
    None
}

#[cfg(test)]
mod tests {
    #[test]
    fn base64_as_the_browser_sends_it() {
        assert_eq!(super::base64("/9j/4A=="), Some(vec![0xFF, 0xD8, 0xFF, 0xE0]));
        assert_eq!(super::base64("SGVsbG8="), Some(b"Hello".to_vec()));
        assert_eq!(super::base64("a b"), None);
    }
    #[test]
    fn size_of_a_picture() {
        let d = [0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xC0, 0, 17, 8, 0x04, 0xB6, 0x02, 0xB2, 3, 0, 0];
        assert_eq!(super::size(&d), Some((690, 1206)));
    }
}
