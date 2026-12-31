import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/linsend/storage_preflight.dart';

void main() {
  test('sums only selected positive file sizes', () {
    final files = [(id: 'a', size: 400), (id: 'b', size: 600), (id: 'c', size: 900), (id: 'empty', size: 0), (id: 'bad', size: -3)];
    expect(selectedTransferBytes(files, {'a', 'b', 'empty', 'bad'}), 1000);
    expect(selectedTransferBytes(files, {}), 0);
  });

  test('reports exact shortfall only when capacity is known and insufficient', () {
    final shortfall = storageShortfall(requiredBytes: 1000, availableBytes: 650);
    expect(shortfall, isNotNull);
    expect(shortfall!.missingBytes, 350);
    expect(storageShortfall(requiredBytes: 1000, availableBytes: 1000), isNull);
    expect(storageShortfall(requiredBytes: 1000, availableBytes: 1200), isNull);
    expect(storageShortfall(requiredBytes: 1000, availableBytes: null), isNull);
    expect(storageShortfall(requiredBytes: 0, availableBytes: 0), isNull);
    expect(storageShortfall(requiredBytes: 1, availableBytes: 0)!.missingBytes, 1);
    expect(storageShortfall(requiredBytes: 1, availableBytes: -1)!.availableBytes, 0);
  });
}
