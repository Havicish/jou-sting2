const dgram = require('dgram');
const net = require('net');

const TURN_PORT = Number(process.env.TURN_PORT || 3478);
const TURN_TLS_PORT = Number(process.env.TURN_TLS_PORT || 5349);
const TURN_REALM = process.env.TURN_REALM || 'example.com';
const TURN_USERNAME = process.env.TURN_USERNAME || 'demo';
const TURN_PASSWORD = process.env.TURN_PASSWORD || 'demo';

const udp = dgram.createSocket('udp4');
const tcp = net.createServer();

const clients = new Map();
let nextNonce = 1;

function logEvent(event, details = {}) {
  const ts = new Date().toISOString();
  console.log(`[${ts}] [${event}]`, details);
}

function base64(value) {
  return Buffer.from(value).toString('base64');
}

function makeNonce() {
  return 'nonce-' + (nextNonce++) + '-' + Date.now();
}

function parseAuthHeader(packet) {
  const text = packet.toString('utf8');
  const lines = text.split(/\r?\n/);
  const data = {};
  for (const line of lines) {
    const idx = line.indexOf(':');
    if (idx === -1) continue;
    const key = line.slice(0, idx).trim().toLowerCase();
    const value = line.slice(idx + 1).trim();
    data[key] = value;
  }
  return data;
}

function isAuthorized(username, password) {
  return username === TURN_USERNAME && password === TURN_PASSWORD;
}

function buildTurnResponse(packet) {
  const username = TURN_USERNAME;
  const password = TURN_PASSWORD;
  const nonce = makeNonce();
  const realm = TURN_REALM;

  const response = Buffer.from([
    'HTTP/1.1 200 OK\r\n',
    'Content-Type: application/json\r\n',
    'Connection: close\r\n',
    '\r\n',
    JSON.stringify({
      username,
      password,
      realm,
      nonce,
      ttl: 86400
    })
  ].join(''));

  return response;
}

udp.on('error', (err) => {
  logEvent('udp_error', { error: err.message });
  udp.close();
});

udp.on('message', (msg, rinfo) => {
  const text = msg.toString('utf8');
  logEvent('udp_packet', {
    from: `${rinfo.address}:${rinfo.port}`,
    length: msg.length,
    preview: text.slice(0, 200)
  });

  const auth = parseAuthHeader(msg);
  if (!auth['username'] || !auth['password']) {
    const reply = Buffer.from('TURN auth required');
    udp.send(reply, rinfo.port, rinfo.address);
    return;
  }

  if (!isAuthorized(auth.username, auth.password)) {
    const reply = Buffer.from('TURN auth rejected');
    udp.send(reply, rinfo.port, rinfo.address);
    return;
  }

  const key = `${rinfo.address}:${rinfo.port}`;
  clients.set(key, {
    ip: rinfo.address,
    port: rinfo.port,
    username: auth.username,
    lastSeen: Date.now()
  });

  const reply = Buffer.from('TURN ok');
  udp.send(reply, rinfo.port, rinfo.address);
});

tcp.on('connection', (socket) => {
  logEvent('tcp_connection', {
    remote: `${socket.remoteAddress}:${socket.remotePort}`
  });

  socket.on('data', (data) => {
    const text = data.toString('utf8');
    logEvent('tcp_data', { preview: text.slice(0, 200) });

    const auth = parseAuthHeader(data);
    if (!auth['username'] || !auth['password']) {
      socket.write('TURN auth required\n');
      return;
    }

    if (!isAuthorized(auth.username, auth.password)) {
      socket.write('TURN auth rejected\n');
      return;
    }

    socket.write('TURN ok\n');
  });

  socket.on('error', (err) => {
    logEvent('tcp_error', { error: err.message });
  });
});

udp.bind(TURN_PORT, '0.0.0.0', () => {
  logEvent('turn_udp_server_started', { port: TURN_PORT });
});

tcp.listen(TURN_TLS_PORT, '0.0.0.0', () => {
  logEvent('turn_tcp_server_started', { port: TURN_TLS_PORT });
});

logEvent('turn_server_ready', {
  udpPort: TURN_PORT,
  tcpPort: TURN_TLS_PORT,
  realm: TURN_REALM,
  username: TURN_USERNAME,
  password: TURN_PASSWORD
});
