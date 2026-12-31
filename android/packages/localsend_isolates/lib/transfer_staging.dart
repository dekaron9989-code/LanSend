/// Maintenance entry point for app-owned incomplete transfer files.
///
/// Kept separate from the isolate API so the UI isolate can reclaim stale
/// files at startup without starting a server or loading Rust.
library;

export 'src/task/server/transfer_staging.dart'
    show
        TransferStagingEntry,
        TransferStagingPurgeResult,
        TransferStagingReport,
        cleanupTransferStaging,
        deleteTransferStagingEntries,
        inspectTransferStaging;
