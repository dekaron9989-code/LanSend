import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _logger = Logger('TransferStaging');

/// All incomplete uploads live in this one app-owned directory under their
/// destination root. This keeps cleanup away from unrelated files and, unlike
/// the system temp directory, stays on the same filesystem as the final path.
const transferStagingDirectoryName = '.lanshare-incoming';
const _stagingVersion = 1;
var _stagingSequence = 0;

class TransferStagingPaths {
  final String partPath;
  final String markerPath;

  const TransferStagingPaths({required this.partPath, required this.markerPath});
}

Future<String> _ensureStagingDirectory(String parentDirectory) async {
  final directory = p.join(parentDirectory, transferStagingDirectoryName);
  final type = await FileSystemEntity.type(directory, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    await Directory(directory).create(recursive: true);
  } else if (type != FileSystemEntityType.directory) {
    throw FileSystemException('Unsafe transfer staging path', directory);
  }
  return directory;
}

/// Claims a fresh app-owned partial file and writes its paired marker.
Future<TransferStagingPaths> createTransferStagingFile({
  required String parentDirectory,
  required String destinationPath,
}) async {
  final stagingDirectory = await _ensureStagingDirectory(parentDirectory);
  late String stagingPath;
  late String markerPath;
  do {
    final token = '.ls-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${(_stagingSequence++).toRadixString(36)}';
    stagingPath = p.join(stagingDirectory, '$token.part');
    markerPath = p.join(stagingDirectory, '$token.meta');
  } while (await FileSystemEntity.type(stagingPath, followLinks: false) != FileSystemEntityType.notFound ||
      await FileSystemEntity.type(markerPath, followLinks: false) != FileSystemEntityType.notFound);

  await File(markerPath).writeAsString(
    jsonEncode({
      'version': _stagingVersion,
      'finalName': p.basename(destinationPath),
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    }),
    flush: true,
  );
  return TransferStagingPaths(partPath: stagingPath, markerPath: markerPath);
}

/// Renames a completely written staging file and removes its marker.
Future<void> commitTransferStagingFile({
  required String stagedPath,
  required String finalPath,
  String? markerPath,
}) async {
  await File(stagedPath).rename(finalPath);
  if (markerPath == null) return;
  try {
    await File(markerPath).delete();
  } on FileSystemException catch (e) {
    // The data is already safe under its final name. An old marker is harmless
    // and is reclaimed by cleanupTransferStaging later.
    _logger.warning('Could not remove transfer staging marker', e);
  }
}

class TransferStagingReport {
  final int removedFiles;
  final int freedBytes;
  final int remainingCacheBytes;

  const TransferStagingReport({
    required this.removedFiles,
    required this.freedBytes,
    required this.remainingCacheBytes,
  });
}

final _stagingEntryPattern = RegExp(r'^\.ls-[a-z0-9]+-[a-z0-9]+\.(part|meta)$');

/// Reclaims only incomplete transfers owned by LanShare.
///
/// A partial file is removed with its paired marker after [maxAge]. A marker
/// without its partial file is removed after the same age; an unmarked file
/// is never touched. In cache roots, the oldest inactive pairs are also
/// removed until their total size is at most [maxCacheBytes]. Files in user
/// destinations are never evicted for quota, only when expired.
Future<TransferStagingReport> cleanupTransferStaging({
  required Iterable<String> cacheRoots,
  Iterable<String> destinationRoots = const [],
  Duration maxAge = const Duration(days: 7),
  int maxCacheBytes = 512 * 1024 * 1024,
  Set<String> activePaths = const {},
  DateTime? now,
}) async {
  final timestamp = now ?? DateTime.now();
  final cutoff = timestamp.subtract(maxAge);
  final seen = <String>{};
  final activeKeys = activePaths.map((path) => path.endsWith('.part') ? path.substring(0, path.length - 5) : path).toSet();
  final cacheCandidates = <({String partPath, String markerPath, String key, int size, DateTime modified})>[];
  var removed = 0;
  var freed = 0;
  var cacheRemaining = 0;

  Future<void> processRoot(String root, {required bool countsTowardsCache}) async {
    final directoryPath = p.join(root, transferStagingDirectoryName);
    if (!seen.add(p.canonicalize(directoryPath))) return;
    if (await FileSystemEntity.type(directoryPath, followLinks: false) != FileSystemEntityType.directory) return;

    final parts = <String, File>{};
    final markers = <String, File>{};
    try {
      await for (final entity in Directory(directoryPath).list(followLinks: false)) {
        if (entity is! File) continue;
        final match = _stagingEntryPattern.firstMatch(p.basename(entity.path));
        if (match == null) continue;
        final key = entity.path.substring(0, entity.path.length - 5);
        (match.group(1) == 'part' ? parts : markers)[key] = entity;
      }
    } on FileSystemException catch (e) {
      _logger.warning('Could not inspect transfer staging in $directoryPath', e);
      return;
    }

    Future<bool> removePair(String key, {required bool markerOnly}) async {
      if (activeKeys.contains(key)) return false;
      try {
        if (!markerOnly) await parts[key]!.delete();
        await markers[key]!.delete();
        return !markerOnly;
      } on FileSystemException catch (e) {
        _logger.warning('Could not remove stale transfer staging entry $key', e);
        return false;
      }
    }

    for (final key in {...parts.keys, ...markers.keys}) {
      final part = parts[key];
      final marker = markers[key];
      if (part == null) {
        // Markers are tiny app-owned JSON files. A lone one is what remains
        // if publishing renamed the data but the marker deletion was cut off.
        if (markers[key] != null && (await markers[key]!.lastModified()).isBefore(cutoff)) {
          await removePair(key, markerOnly: true);
        }
        continue;
      }
      if (marker == null) continue;
      final partModified = await part.lastModified();
      final markerModified = await marker.lastModified();
      final latest = partModified.isAfter(markerModified) ? partModified : markerModified;
      if (latest.isBefore(cutoff)) {
        final size = await part.length();
        if (await removePair(key, markerOnly: false)) {
          removed++;
          freed += size;
        }
      }
    }

    if (!countsTowardsCache) return;
    // Re-list after expiry so only entries that survived remain in the quota.
    final survivingParts = <String, File>{};
    final survivingMarkers = <String, File>{};
    await for (final entity in Directory(directoryPath).list(followLinks: false)) {
      if (entity is! File) continue;
      final match = _stagingEntryPattern.firstMatch(p.basename(entity.path));
      if (match == null) continue;
      final key = entity.path.substring(0, entity.path.length - 5);
      (match.group(1) == 'part' ? survivingParts : survivingMarkers)[key] = entity;
    }
    for (final entry in survivingParts.entries) {
      if (!survivingMarkers.containsKey(entry.key)) continue;
      final size = await entry.value.length();
      final modified = await entry.value.lastModified();
      cacheRemaining += size;
      if (activeKeys.contains(entry.key)) continue;
      cacheCandidates.add((
        partPath: entry.value.path,
        markerPath: survivingMarkers[entry.key]!.path,
        key: entry.key,
        size: size,
        modified: modified,
      ));
    }
  }

  for (final root in cacheRoots) {
    await processRoot(root, countsTowardsCache: true);
  }
  for (final root in destinationRoots) {
    await processRoot(root, countsTowardsCache: false);
  }
  if (cacheRemaining > maxCacheBytes) {
    cacheCandidates.sort((a, b) => a.modified.compareTo(b.modified));
    for (final candidate in cacheCandidates) {
      if (cacheRemaining <= maxCacheBytes) break;
      if (activeKeys.contains(candidate.key)) continue;
      try {
        await File(candidate.partPath).delete();
        await File(candidate.markerPath).delete();
        cacheRemaining -= candidate.size;
        freed += candidate.size;
        removed++;
      } on FileSystemException catch (e) {
        _logger.warning('Could not evict cached transfer staging ${candidate.partPath}', e);
      }
    }
  }
  return TransferStagingReport(removedFiles: removed, freedBytes: freed, remainingCacheBytes: cacheRemaining);
}
