import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_isolates/rust/frb_generated.dart';
import 'package:localsend_isolates/src/task/server/file_saver.dart';
import 'package:localsend_isolates/src/task/server/transfer_staging.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUpAll(() {
    RustLib.initMock(api: _MockRustLibApi());
  });

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('file_saver_test');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<String> digest(String parentDirectory, String fileName) async {
    final (path, _, _) = await digestFilePathAndPrepareDirectory(
      parentDirectory: parentDirectory,
      fileName: fileName,
      createdDirectories: {},
    );
    return path;
  }

  test('creates the destination directory when it does not exist', () async {
    final destination = p.join(tempDir.path, 'gone');
    final path = await digest(destination, 'file.txt');

    expect(Directory(destination).existsSync(), isTrue);
    expect(path, p.join(destination, 'file.txt'));
  });

  test('creates the sub-directories of a folder transfer', () async {
    final path = await digest(tempDir.path, p.join('outer', 'inner', 'file.txt'));

    expect(Directory(p.join(tempDir.path, 'outer', 'inner')).existsSync(), isTrue);
    expect(path, p.join(tempDir.path, 'outer', 'inner', 'file.txt'));
  });

  test('keeps an existing directory and its content', () async {
    File(p.join(tempDir.path, 'file.txt')).writeAsStringSync('hello');

    final path = await digest(tempDir.path, 'file.txt');

    expect(path, p.join(tempDir.path, 'file (2).txt'));
    expect(File(p.join(tempDir.path, 'file.txt')).readAsStringSync(), 'hello');
  });

  test('still rejects path traversal', () async {
    await expectLater(
      digest(tempDir.path, p.join('..', 'escaped', 'file.txt')),
      throwsA('Path traversal detected'),
    );
  });

  test('saves under an alternative name when a directory occupies the incoming name', () async {
    final existingDirectory = Directory(p.join(tempDir.path, 'file.txt'))..createSync();
    final existingContent = File(p.join(existingDirectory.path, 'keep.txt'))..writeAsStringSync('keep');
    final existingFile = File(p.join(tempDir.path, 'file (2).txt'))..writeAsStringSync('existing');

    final path = await digest(tempDir.path, 'file.txt');
    await File(path).writeAsString('received');

    expect(path, p.join(tempDir.path, 'file (3).txt'));
    expect(File(path).readAsStringSync(), 'received');
    expect(existingContent.readAsStringSync(), 'keep');
    expect(existingFile.readAsStringSync(), 'existing');
  });

  test('Android upload stays private in staging until published', () async {
    final target = await prepareFileSaveTarget(
      destinationDirectory: tempDir.path,
      cacheDirectory: tempDir.path,
      fileName: 'photo.jpg',
      saveToGallery: false,
      createdDirectories: {},
      reservedPaths: {},
      androidSdkInt: 31,
    );

    expect(p.basename(target.path!), endsWith('.part'));
    expect(p.dirname(target.path!), p.join(tempDir.path, transferStagingDirectoryName));
    expect(File(p.join(tempDir.path, 'photo.jpg')).existsSync(), isFalse);
    expect(File(target.stagingMarkerPath!).existsSync(), isTrue);

    await File(target.path!).writeAsString('complete bytes');
    final published = await publishFileSaveTarget(target);

    expect(published.path, p.join(tempDir.path, 'photo.jpg'));
    expect(published.displayPath, published.path);
    expect(File(published.path!).readAsStringSync(), 'complete bytes');
    expect(File(target.path!).existsSync(), isFalse);
    expect(File(target.stagingMarkerPath!).existsSync(), isFalse);
  });

  test('publishing never overwrites a file created at the destination meanwhile', () async {
    final target = await prepareFileSaveTarget(
      destinationDirectory: tempDir.path,
      cacheDirectory: tempDir.path,
      fileName: 'report.txt',
      saveToGallery: false,
      createdDirectories: {},
      reservedPaths: {},
      androidSdkInt: 31,
    );
    await File(target.path!).writeAsString('received');
    final external = File(p.join(tempDir.path, 'report.txt'))..writeAsStringSync('do not replace');

    final published = await publishFileSaveTarget(target);

    expect(published.path, p.join(tempDir.path, 'report (2).txt'));
    expect(published.displayPath, published.path);
    expect(external.readAsStringSync(), 'do not replace');
    expect(File(published.path!).readAsStringSync(), 'received');
  });

  test('cleanup removes only expired app-owned pairs and respects active paths', () async {
    final expired = await prepareFileSaveTarget(
      destinationDirectory: tempDir.path,
      cacheDirectory: tempDir.path,
      fileName: 'old.bin',
      saveToGallery: true,
      createdDirectories: {},
      androidSdkInt: 31,
    );
    final active = await prepareFileSaveTarget(
      destinationDirectory: tempDir.path,
      cacheDirectory: tempDir.path,
      fileName: 'still-receiving.bin',
      saveToGallery: true,
      createdDirectories: {},
      androidSdkInt: 31,
    );
    await File(expired.path!).writeAsBytes(List.filled(37, 1));
    await File(active.path!).writeAsBytes(List.filled(11, 2));
    final staging = Directory(p.dirname(expired.path!));
    final unrelated = File(p.join(staging.path, 'not-ours.part'))..writeAsStringSync('keep');
    final unmarked = File(p.join(staging.path, '.ls-abcd-1.part'))..writeAsStringSync('keep too');
    final now = DateTime.now().add(const Duration(days: 8));

    final report = await cleanupTransferStaging(
      cacheRoots: [tempDir.path],
      activePaths: {active.path!},
      now: now,
    );

    expect(report.removedFiles, 1);
    expect(report.freedBytes, 37);
    expect(report.remainingCacheBytes, 11);
    expect(File(expired.path!).existsSync(), isFalse);
    expect(File(expired.stagingMarkerPath!).existsSync(), isFalse);
    expect(File(active.path!).existsSync(), isTrue);
    expect(File(active.stagingMarkerPath!).existsSync(), isTrue);
    expect(unrelated.existsSync(), isTrue);
    expect(unmarked.existsSync(), isTrue);
  });

  test('cache quota evicts the oldest inactive pairs first', () async {
    final targets = <FileSaveTarget>[];
    for (var i = 0; i < 3; i++) {
      final target = await prepareFileSaveTarget(
        destinationDirectory: tempDir.path,
        cacheDirectory: tempDir.path,
        fileName: 'cache-$i.bin',
        saveToGallery: true,
        createdDirectories: {},
        androidSdkInt: 31,
      );
      await File(target.path!).writeAsBytes(List.filled(60, i));
      targets.add(target);
    }
    final base = DateTime.now().subtract(const Duration(hours: 1));
    for (var i = 0; i < targets.length; i++) {
      final stamp = base.add(Duration(minutes: i));
      await File(targets[i].path!).setLastModified(stamp);
      await File(targets[i].stagingMarkerPath!).setLastModified(stamp);
    }

    final report = await cleanupTransferStaging(
      cacheRoots: [tempDir.path],
      maxCacheBytes: 130,
    );

    expect(report.removedFiles, 1);
    expect(report.freedBytes, 60);
    expect(report.remainingCacheBytes, 120);
    expect(File(targets[0].path!).existsSync(), isFalse);
    expect(File(targets[1].path!).existsSync(), isTrue);
    expect(File(targets[2].path!).existsSync(), isTrue);
  });

  test('cleanup ignores destination files outside its staging directory', () async {
    final userFile = File(p.join(tempDir.path, 'holiday-photo.jpg'))..writeAsStringSync('user data');
    final target = await prepareFileSaveTarget(
      destinationDirectory: tempDir.path,
      cacheDirectory: p.join(tempDir.path, 'cache'),
      fileName: 'holiday-photo.jpg',
      saveToGallery: false,
      createdDirectories: {},
      androidSdkInt: 31,
    );
    await File(target.path!).writeAsString('partial');

    final report = await cleanupTransferStaging(
      cacheRoots: [p.join(tempDir.path, 'cache')],
      destinationRoots: [tempDir.path],
      now: DateTime.now().add(const Duration(days: 8)),
    );

    expect(report.removedFiles, 1);
    expect(userFile.readAsStringSync(), 'user data');
  });
}

/// The sanitizer lives in the Rust library, which is not loaded in unit tests.
class _MockRustLibApi implements RustLibApi {
  @override
  String crateApiFilenameSanitizeFileName({required String name}) => name;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('Not mocked: ${invocation.memberName}');
}
