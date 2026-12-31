import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_isolates/transfer_staging.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;

  Future<Directory> staging() async {
    final dir = Directory(p.join(temp.path, '.lanshare-incoming'));
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> pair(Directory dir, String token, {required String finalName, required List<int> bytes, int version = 1}) async {
    final part = File(p.join(dir.path, '.ls-$token.part'));
    await part.writeAsBytes(bytes, flush: true);
    await File(p.join(dir.path, '.ls-$token.meta')).writeAsString(
      jsonEncode({'version': version, 'finalName': finalName, 'createdAt': 1700000000000}),
      flush: true,
    );
    return part;
  }

  setUp(() async => temp = await Directory.systemTemp.createTemp('lanshare-staging-inspect'));
  tearDown(() async => temp.delete(recursive: true));

  test('lists only paired, valid app-owned staging data and ignores unrelated files', () async {
    final dir = await staging();
    final part = await pair(dir, 'abc-1', finalName: '报告.pdf', bytes: List.filled(37, 7));
    await File(p.join(dir.path, '.ls-abc-2.part')).writeAsBytes([1, 2, 3]);
    await pair(dir, 'abc-3', finalName: '../escape.txt', bytes: [9]);
    await pair(dir, 'abc-4', finalName: 'old.bin', bytes: [9], version: 2);
    await File(p.join(dir.path, 'user-file.txt')).writeAsString('do not touch');

    final entries = await inspectTransferStaging(roots: [temp.path, temp.path]);
    expect(entries, hasLength(1));
    expect(entries.single.finalName, '报告.pdf');
    expect(entries.single.size, 37);
    expect(entries.single.createdAt, 1700000000000);
    expect(entries.single.partPath, part.path);
    expect(await File(p.join(dir.path, 'user-file.txt')).exists(), isTrue);
    expect(await File(p.join(dir.path, '.ls-abc-2.part')).exists(), isTrue);
  });

  test('deletes only selected pairs, protecting active and unrelated files', () async {
    final dir = await staging();
    final first = await pair(dir, 'abc-1', finalName: 'one.zip', bytes: List.filled(11, 1));
    final second = await pair(dir, 'abc-2', finalName: 'two.zip', bytes: List.filled(23, 1));
    final unrelated = File(p.join(dir.path, 'keep.txt'))..writeAsStringSync('keep');
    final entries = await inspectTransferStaging(roots: [temp.path]);
    final firstEntry = entries.singleWhere((e) => e.finalName == 'one.zip');
    final secondEntry = entries.singleWhere((e) => e.finalName == 'two.zip');

    final protectedResult = await deleteTransferStagingEntries(
      roots: [temp.path],
      keys: {firstEntry.key, secondEntry.key},
      activePaths: {first.path},
    );
    expect(protectedResult.removedDataFiles, 1);
    expect(protectedResult.freedBytes, 23);
    expect(protectedResult.remainingEntries, 1);
    expect(await first.exists(), isTrue);
    expect(await File(firstEntry.markerPath).exists(), isTrue);
    expect(await second.exists(), isFalse);
    expect(await File(secondEntry.markerPath).exists(), isFalse);
    expect(await unrelated.exists(), isTrue);

    final stale = await deleteTransferStagingEntries(roots: [temp.path], keys: {});
    expect(stale.removedEntries, 0);
    expect(stale.remainingBytes, 11);
    expect(await first.exists(), isTrue);
  });
}
