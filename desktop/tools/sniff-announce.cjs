// 抓本机（或局域网内其他设备）发到 224.0.0.167:53317 的组播广播，验证广播真的发出去了。
const dgram = require('dgram');
const s = dgram.createSocket({ type: 'udp4', reuseAddr: true });
let n = 0;
s.on('error', (e) => { console.log('SOCKET ERROR', e.message); process.exit(1); });
s.on('message', (m, r) => {
  let alias = '?';
  try { alias = JSON.parse(m.toString()).alias; } catch {}
  n++;
  console.log(`#${n} from ${r.address}:${r.port} alias=${alias} bytes=${m.length}`);
});
s.bind({ port: 53317, exclusive: false }, () => {
  try {
    s.addMembership('224.0.0.167', '192.168.4.52');
    s.addMembership('224.0.0.167');
    console.log('listening on udp 53317, joined 224.0.0.167');
  } catch (e) { console.log('JOIN ERROR', e.message); }
});
setTimeout(() => { console.log(`total=${n}`); process.exit(0); }, 9000);
