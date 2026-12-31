import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/linsend/ls_qr_scan.dart';
import 'package:zxing2/qrcode.dart';

void main() {
  test('从 Y 平面里解出二维码里的地址', () {
    const payload = 'http://192.168.4.8:53317';
    final qr = Encoder.encode(payload, ErrorCorrectionLevel.m);
    final matrix = qr.matrix!;
    const quiet = 4;
    const scale = 6;
    final side = (matrix.width + quiet * 2) * scale;
    final grey = Uint8List(side * side)..fillRange(0, side * side, 255);
    for (var my = 0; my < matrix.height; my++) {
      for (var mx = 0; mx < matrix.width; mx++) {
        if (matrix.get(mx, my) == 1) {
          for (var py = 0; py < scale; py++) {
            final rowBase = ((my + quiet) * scale + py) * side + (mx + quiet) * scale;
            grey.fillRange(rowBase, rowBase + scale, 0);
          }
        }
      }
    }

    // 1) 原始尺寸
    expect(decodeQrFromYPlane(grey, side, side, side), payload);

    // 2) 带行尾 padding（相机行宽常大于宽）
    final padded = Uint8List(side * (side + 64));
    for (var y = 0; y < side; y++) {
      padded.setRange(y * (side + 64), y * (side + 64) + side, grey, y * side);
    }
    expect(decodeQrFromYPlane(padded, side, side, side + 64), payload);

    // 3) 贴到 640×360 的“相机帧”里（模拟真实下行分辨率的抽行抽列）
    final frameW = 640, frameH = 360;
    final frame = Uint8List(frameW * frameH)..fillRange(0, frameW * frameH, 255);
    final offX = (frameW - side) ~/ 2;
    final offY = (frameH - side) ~/ 2;
    for (var y = 0; y < side; y++) {
      frame.setRange((y + offY) * frameW + offX, (y + offY) * frameW + offX + side, grey, y * side);
    }
    expect(decodeQrFromYPlane(frame, frameW, frameH, frameW), payload);

    // 4) 反色二维码（白码黑底）也要能解
    final inverted = Uint8List(side * side);
    for (var i = 0; i < grey.length; i++) {
      inverted[i] = 255 - grey[i];
    }
    expect(decodeQrFromYPlane(inverted, side, side, side), payload);
  });

  test('解析连接地址：兼容多种写法', () {
    expect(parseLsScanTarget('http://192.168.4.8:53317')!.display, '192.168.4.8:53317');
    expect(parseLsScanTarget('http://192.168.4.8:53317/?pin=123456')!.display, '192.168.4.8:53317');
    expect(parseLsScanTarget('lansend://192.168.4.8:53317')!.port, 53317);
    expect(parseLsScanTarget(' 192.168.4.8 : 53317 ')!.display, '192.168.4.8:53317');
    expect(parseLsScanTarget('192.168.4.8'), isNotNull);
    expect(parseLsScanTarget('随便一段文字'), isNull);
    expect(parseLsScanTarget('http://192.168.4.8:99999'), isNull);
  });

  test('本机二维码与电脑端 linsend://connect 格式互通', () {
    final payload = buildLsOwnQrPayload('192.168.4.87', 53317);
    expect(payload, 'linsend://connect?ip=192.168.4.87&port=53317');
    final parsed = parseLsScanTarget(payload);
    expect(parsed?.host, '192.168.4.87');
    expect(parsed?.port, 53317);
    // 电脑端另带指纹和别名时，仍只取连接地址与端口。
    expect(parseLsScanTarget('linsend://connect?ip=192.168.4.87&port=53318&fp=abc&alias=PC')?.display, '192.168.4.87:53318');
    expect(parseLsScanTarget('linsend://connect?ip=192.168.4.87')?.port, isNull);
    expect(parseLsScanTarget('linsend://connect?ip=192.168.4.87&port=abc'), isNull);
    expect(parseLsScanTarget('linsend://connect?ip=192.168.4.87&port=70000'), isNull);
    expect(parseLsScanTarget('linsend://connect?port=53317'), isNull);
    expect(parseLsScanTarget('linsend://connect?ip=not-a-host&port=53317'), isNull);
  });
}
