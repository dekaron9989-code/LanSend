use std::sync::Arc;
use std::time::Duration;

use crate::model::*;
use crate::state::AppState;
use crate::util;

const MAX_CLIP: usize = 256 * 1024;

/// Polls the OS clipboard and pushes changes to every online peer when sync is on.
pub async fn run(state: Arc<AppState>) {
    loop {
        tokio::time::sleep(Duration::from_millis(650)).await;

        let text = tokio::task::spawn_blocking(|| {
            arboard::Clipboard::new()
                .ok()
                .and_then(|mut c| c.get_text().ok())
        })
        .await
        .ok()
        .flatten();

        let Some(text) = text else { continue };
        if text.is_empty() || text.len() > MAX_CLIP {
            continue;
        }

        let should_broadcast = {
            let mut clip = state.clip.lock().await;
            if text == clip.last {
                false
            } else if clip.mute_next {
                clip.last = text.clone();
                clip.mute_next = false;
                false
            } else {
                clip.last = text.clone();
                true
            }
        };
        if !should_broadcast {
            continue;
        }

        let settings = state.settings_snapshot().await;
        if !settings.clipboard_sync {
            continue;
        }

        state
            .add_clip(ClipItem {
                id: uuid::Uuid::new_v4().to_string(),
                text: text.clone(),
                dir: "out".into(),
                from: "本机".into(),
                ts: util::now_ms(),
            })
            .await;

        let me = state.info_snapshot().await;
        for dev in state.device_list().await.into_iter().filter(|d| d.online) {
            let text = text.clone();
            let me = me.clone();
            tokio::spawn(async move {
                let _ = crate::client::send_clipboard(&dev, &me, &text).await;
            });
        }
    }
}

pub async fn set_clipboard(state: &AppState, text: &str) {
    let owned = text.to_string();
    let _ = tokio::task::spawn_blocking(move || {
        if let Ok(mut cb) = arboard::Clipboard::new() {
            let _ = cb.set_text(owned);
        }
    })
    .await;
    let mut clip = state.clip.lock().await;
    clip.last = text.to_string();
    clip.mute_next = true;
}
