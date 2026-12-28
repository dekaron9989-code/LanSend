import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/linsend/ls_qr_scan.dart';

void main() {
  test('parseLsScanTarget', () {
    expect(parseLsScanTarget('http://192.168.1.5:53317/?pin=123456')?.display, '192.168.1.5:53317');
    expect(parseLsScanTarget('https://192.168.1.5:53317')?.display, '192.168.1.5:53317');
    expect(parseLsScanTarget('lanshare://192.168.1.5:53317')?.display, '192.168.1.5:53317');
    expect(parseLsScanTarget('192.168.1.5:53317')?.display, '192.168.1.5:53317');
    expect(parseLsScanTarget('192.168.1.5')?.display, '192.168.1.5');
    expect(parseLsScanTarget(' 192.168.1.5：53317 ')?.display, '192.168.1.5:53317');
    expect(parseLsScanTarget('my-pc.local:53317')?.display, 'my-pc.local:53317');
    expect(parseLsScanTarget('http://192.168.1.5:53317'), isNotNull);
    expect(parseLsScanTarget('hello world'), isNull);
    expect(parseLsScanTarget(''), isNull);
    expect(parseLsScanTarget('192.168.1.5:99999'), isNull);
  });
}
