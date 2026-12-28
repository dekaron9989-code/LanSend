use crate::state::AppState;

/// Copy text to the local clipboard and keep the legacy clipboard monitor quiet.
/// Network clipboard sync was removed; this is a local UI helper only.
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
