use flutter_rust_bridge::frb;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

pub struct RsCancellationToken {
    pub(crate) inner: tokio_util::sync::CancellationToken,
    pub(crate) paused: Arc<AtomicBool>,
}

#[frb(sync)]
    pub fn create_cancellation_token() -> RsCancellationToken {
        RsCancellationToken {
            inner: tokio_util::sync::CancellationToken::new(),
            paused: Arc::new(AtomicBool::new(false)),
        }
}

impl RsCancellationToken {
    #[frb(sync)]
    pub fn cancel(&self) {
        self.inner.cancel();
    }

    /// Pauses between upload body chunks without aborting the HTTP request.
    #[frb(sync)]
    pub fn pause(&self) {
        if !self.inner.is_cancelled() {
            self.paused.store(true, Ordering::Release);
        }
    }

    #[frb(sync)]
    pub fn resume(&self) {
        self.paused.store(false, Ordering::Release);
    }

    #[frb(sync)]
    pub fn is_paused(&self) -> bool {
        self.paused.load(Ordering::Acquire)
    }
}
