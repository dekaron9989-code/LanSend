import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_isolates/rust/api/server.dart';
import 'package:localsend_isolates/rust/frb_generated.dart';

const _libPath = '/home/user/Doubao/chats/38462244198853890/work/repo/android/target/x86_64-unknown-linux-gnu/release/librust_lib_localsend_app.so';

Future<void> main() async {
  setUpAll(() async {
    await RustLib.init(externalLibrary: ExternalLibrary.open(_libPath));
  });

  test('reflect upload: progress stream closes and session ends', () async {
    const port = 53991;
    final outPath = '/tmp/ls_rx_test_out.bin';
    final outFile = File(outPath);
    if (outFile.existsSync()) outFile.deleteSync();

    final size = 8 * 1024 * 1024;
    final data = List<int>.generate(size, (i) => i & 0xff);

    final srv = await startServer(
      port: port,
      alias: 'phone',
      version: '2.2',
      fingerprint: 'aa',
      verifyChecksums: false,
      web: WebParams(
        mode: const WebMode.disabled(),
        i18N: const WebI18n(
          waiting: '',
          enterPin: '',
          invalidPin: '',
          tooManyAttempts: '',
          rejected: '',
          uploadRejected: '',
          busy: '',
          files: '',
          fileName: '',
          size: '',
          dropHint: '',
        ),
        pages: const WebPages(downloadHtml: null, uploadHtml: null, error403Html: null),
      ),
    );

    final progressDone = Completer<void>();
    final sessionEnded = Completer<void>();
    var progressEvents = 0;
    double lastProgress = 0;

    srv.listen().listen((ev) {
      print('[ev] ${ev.runtimeType}');
      if (ev is RsServerEvent_PrepareUpload) {
        srv.respondPrepareUpload(acceptedFileIds: ev.files.keys.toList());
      } else if (ev is RsServerEvent_FileUpload) {
        final sw = Stopwatch()..start();
        final stream = srv.respondFileUpload(
          sessionId: ev.sessionId,
          fileId: ev.fileId,
          path: outPath,
          fileSize: BigInt.from(size),
        );
        stream.listen(
          (p) {
            progressEvents++;
            lastProgress = p;
          },
          onDone: () {
            print('[stream] done after ${sw.elapsedMilliseconds}ms, events=$progressEvents last=$lastProgress');
            if (!progressDone.isCompleted) progressDone.complete();
          },
          onError: (Object e) {
            print('[stream] error after ${sw.elapsedMilliseconds}ms: $e, events=$progressEvents last=$lastProgress');
            if (!progressDone.isCompleted) progressDone.completeError(e);
          },
        );
      } else if (ev is RsServerEvent_SessionEnd) {
        print('[ev] SessionEnd ${ev.reason}');
        if (!sessionEnded.isCompleted) sessionEnded.complete();
      }
    });

    // --- sender side ---
    final client = HttpClient();
    final prep = await client.postUrl(Uri.parse('http://127.0.0.1:$port/api/localsend/v2/prepare-upload'));
    prep.headers.contentType = ContentType.json;
    prep.write(jsonEncode({
      'info': {
        'alias': 'pc',
        'version': '2.2',
        'fingerprint': 'bb',
        'port': 53317,
        'protocol': 'http',
        'download': false,
      },
      'files': {
        'f1': {
          'id': 'f1',
          'fileName': 'test.bin',
          'size': size,
          'fileType': 'other',
        },
      },
    }));
    final prepResp = await prep.close();
    final prepBody = await utf8.decoder.bind(prepResp).join();
    print('[sender] prepare ${prepResp.statusCode} $prepBody');
    final prepJson = jsonDecode(prepBody) as Map<String, dynamic>;
    final sessionId = prepJson['sessionId'] as String;
    final token = (prepJson['files'] as Map)['f1'] as String;

    final up = await client.postUrl(Uri.parse(
      'http://127.0.0.1:$port/api/localsend/v2/upload?sessionId=$sessionId&fileId=f1&token=$token',
    ));
    up.headers.contentType = ContentType.binary;
    up.contentLength = size;
    up.add(data);
    final upResp = await up.close();
    await upResp.drain<void>();
    print('[sender] upload status=${upResp.statusCode}');

    await progressDone.future.timeout(const Duration(seconds: 20), onTimeout: () {
      print('[TEST] progress stream did NOT close in 20s; events=$progressEvents last=$lastProgress');
      throw TimeoutException('progress stream did not close');
    });
    await sessionEnded.future.timeout(const Duration(seconds: 5), onTimeout: () {
      print('[TEST] session end not seen in 5s');
      throw TimeoutException('session end not seen');
    });

    expect(outFile.existsSync(), true);
    expect(outFile.lengthSync(), size);
    expect(progressEvents, greaterThan(0));

    await srv.stop();
    client.close(force: true);
  }, timeout: const Timeout(Duration(minutes: 2)));
}