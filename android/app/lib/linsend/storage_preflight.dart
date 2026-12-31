/// Free-space preflight for incoming transfers.
///
/// This is intentionally a pure calculation so edge cases can be tested without
/// physical disks. It is an admission check, not a reservation: another process
/// may still consume space while bytes are arriving, so write failures remain
/// handled by the normal receive result flow.
class StorageShortfall {
  final int requiredBytes;
  final int availableBytes;

  const StorageShortfall({required this.requiredBytes, required this.availableBytes});

  int get missingBytes => requiredBytes - availableBytes;
}

/// Sums only the selected files. Messages, skipped files and unselected ids do
/// not consume transfer storage.
int selectedTransferBytes(Iterable<({String id, int size})> files, Set<String> selectedIds) {
  return files.where((entry) => selectedIds.contains(entry.id) && entry.size > 0).fold<int>(0, (sum, entry) => sum + entry.size);
}

/// Unknown capacity (null) or zero-byte selections are not rejected.
StorageShortfall? storageShortfall({required int requiredBytes, required int? availableBytes}) {
  if (requiredBytes <= 0 || availableBytes == null) return null;
  if (availableBytes >= requiredBytes) return null;
  return StorageShortfall(requiredBytes: requiredBytes, availableBytes: availableBytes < 0 ? 0 : availableBytes);
}
