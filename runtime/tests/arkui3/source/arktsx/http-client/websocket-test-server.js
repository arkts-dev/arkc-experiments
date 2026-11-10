#!/usr/bin/env node

// Unified WebSocket test server.
//
// Replaces the former four separate servers (websocket-server.js on 8080,
// websocket-fragmentation-server.js on 8081, websocket-handshake-race-server.js
// on 8081, websocket-creative-server.js on 8082). All behaviors are exposed as
// path-routed endpoints on a single port (default 8080):
//
//   ws://localhost:<port>/echo          echo + welcome  (ws library)
//   ws://localhost:<port>/fragmentation echo, with fragmented frames for FRAGMENT_TEST:* (ws library)
//   ws://localhost:<port>/creative      command protocol BOUNDARY_TEST/CLOSE_AFTER/... (ws library)
//   ws://localhost:<port>/race          handshake + welcome + close in ONE write (raw, hand-rolled)
//   ws://localhost:<port>/slow-close    handshake + welcome, then delayed data + close (raw)
//   ws://localhost:<port>/many-frames   handshake + 50 frames + close in one write (raw)
//
// The ArkTS client passes the full URL (including path) to curl CURLOPT_URL,
// and libcurl sends the path in the HTTP request line, so the upgrade handler
// sees req.url === "/<endpoint>" and routes accordingly.
//
// Usage: node websocket-test-server.js [port]

const http = require('http');
const crypto = require('crypto');
const WebSocket = require('ws');

process.on('uncaughtException', (err) => {
    console.error('Uncaught exception:', err);
});
process.on('unhandledRejection', (reason, promise) => {
    console.error('Unhandled rejection at:', promise, 'reason:', reason);
});

const PORT = parseInt(process.argv[2] || '8080', 10);
const HOST = '127.0.0.1';
// Cap client-requested payload sizes (BOUNDARY_TEST/LARGE_FRAGMENT_TEST) to bound
// memory use — these are test-only servers but the size comes from the client.
const MAX_PAYLOAD_BYTES = 10 * 1024 * 1024;
const WS_OPTIONS = { noServer: true, maxPayload: 100 * 1024 * 1024, perMessageDeflate: false };

// ---------------------------------------------------------------------------
// /echo  (from websocket-server.js)
// ---------------------------------------------------------------------------
const wssEcho = new WebSocket.Server(WS_OPTIONS);
wssEcho.on('connection', function connection(ws) {
    console.log('[echo] client connected');
    ws.send('Welcome to the WebSocket server!');
    ws.on('message', function message(data) {
        console.log('[echo] Received:', data.toString());
        ws.send(data.toString());
    });
    ws.on('close', () => console.log('[echo] client disconnected'));
    ws.on('error', (err) => console.error('[echo] WebSocket error:', err));
});

// ---------------------------------------------------------------------------
// /fragmentation  (from websocket-fragmentation-server.js)
// ---------------------------------------------------------------------------
const wssFrag = new WebSocket.Server(WS_OPTIONS);
wssFrag.on('connection', function connection(ws) {
    console.log('[fragmentation] client connected');
    ws.send('Welcome to the WebSocket fragmentation server!');
    ws.on('message', function message(data) {
        console.log('[fragmentation] Received:', data.toString());
        const messageStr = data.toString();

        if (messageStr.startsWith('FRAGMENT_TEST:')) {
            const testMessage = messageStr.substring('FRAGMENT_TEST:'.length);
            console.log(`[fragmentation] Sending fragmented message: "${testMessage}"`);
            ws.send(Buffer.from(testMessage.substring(0, 3)), { fin: false });
            ws.send(Buffer.from(testMessage.substring(3, 6)), { fin: false, opcode: 0x0 });
            ws.send(Buffer.from(testMessage.substring(6)), { fin: true, opcode: 0x0 });
        } else if (messageStr.startsWith('LARGE_FRAGMENT_TEST:')) {
            const size = Math.min(parseInt(messageStr.substring('LARGE_FRAGMENT_TEST:'.length)) || 0, MAX_PAYLOAD_BYTES);
            console.log(`[fragmentation] Sending large fragmented message of ${size} bytes`);
            let payload = '';
            for (let i = 0; i < size; i++) payload += 'x';
            const fragmentSize = Math.ceil(size / 10);
            for (let i = 0; i < 10; i++) {
                const start = i * fragmentSize;
                const end = Math.min(start + fragmentSize, size);
                const fragment = payload.substring(start, end);
                const fin = i === 9;
                const opcode = i === 0 ? 0x1 : 0x0;
                ws.send(Buffer.from(fragment), { fin, opcode });
            }
        } else {
            ws.send(data.toString());
        }
    });
    ws.on('close', () => console.log('[fragmentation] client disconnected'));
    ws.on('error', (err) => console.error('[fragmentation] WebSocket error:', err));
});

// ---------------------------------------------------------------------------
// /creative  (from websocket-creative-server.js)
//   Protocol commands (client sends as text messages):
//     BOUNDARY_TEST:<size>   → exactly <size> bytes of repeating ABC..XYZ pattern
//     CLOSE_AFTER:<n>        → echo <n> messages, then send close frame
//     DRIP_TEST:<msg>        → send <msg> back one byte at a time with 10ms delays
//     BIDI_TEST:<msg>        → respond with "ACK:<msg>" immediately
//     TINY_FRAME_TEST        → send 1000 single-byte frames (byte = index % 256)
//     anything else          → standard echo
// ---------------------------------------------------------------------------
const wssCreative = new WebSocket.Server(WS_OPTIONS);
wssCreative.on('connection', function connection(ws) {
    console.log('[creative] client connected');
    ws.send('Welcome to the creative WebSocket server!');

    ws.on('message', function message(data) {
        const msg = data.toString();
        console.log(`[creative] Received: ${msg.substring(0, 80)}${msg.length > 80 ? '...' : ''}`);

        if (msg.startsWith('BOUNDARY_TEST:')) {
            const size = Math.min(parseInt(msg.substring('BOUNDARY_TEST:'.length)) || 0, MAX_PAYLOAD_BYTES);
            const pattern = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
            let payload = '';
            for (let i = 0; i < size; i++) payload += pattern[i % pattern.length];
            console.log(`[creative] Sending boundary test response: ${size} bytes`);
            ws.send(payload);
            return;
        }

        if (msg.startsWith('CLOSE_AFTER:')) {
            const n = parseInt(msg.substring('CLOSE_AFTER:'.length));
            console.log(`[creative] Will close after ${n} messages`);
            ws._closeAfterCount = n;
            ws._closeCurrentCount = 0;
            ws._closeCurrentCount++;
            ws.send(msg);
            if (ws._closeCurrentCount >= ws._closeAfterCount) {
                console.log(`[creative] Closing connection after ${ws._closeCurrentCount} messages`);
                ws.close(1000, 'planned close');
            }
            return;
        }

        if (ws._closeAfterCount !== undefined) {
            ws._closeCurrentCount++;
            ws.send(msg);
            if (ws._closeCurrentCount >= ws._closeAfterCount) {
                console.log(`[creative] Closing connection after ${ws._closeCurrentCount} messages`);
                ws.close(1000, 'planned close');
            }
            return;
        }

        if (msg.startsWith('DRIP_TEST:')) {
            const payload = msg.substring('DRIP_TEST:'.length);
            console.log(`[creative] Drip-sending ${payload.length} bytes, one at a time`);
            let i = 0;
            const interval = setInterval(() => {
                if (i < payload.length) {
                    ws.send(payload[i]);
                    i++;
                } else {
                    clearInterval(interval);
                    console.log('[creative] Drip send complete');
                }
            }, 10);
            return;
        }

        if (msg.startsWith('BIDI_TEST:')) {
            const payload = msg.substring('BIDI_TEST:'.length);
            console.log(`[creative] Sending ACK for: ${payload}`);
            ws.send(`ACK:${payload}`);
            return;
        }

        if (msg === 'TINY_FRAME_TEST') {
            console.log('[creative] Sending 1000 single-byte frames');
            for (let i = 0; i < 1000; i++) {
                const buf = Buffer.alloc(1, i % 256);
                ws.send(buf);
            }
            ws.send('TINY_FRAME_DONE');
            console.log('[creative] Tiny frame send complete');
            return;
        }

        ws.send(msg);
    });

    ws.on('close', () => console.log('[creative] client disconnected'));
    ws.on('error', (err) => console.error('[creative] WebSocket error:', err));
});

// ---------------------------------------------------------------------------
// Raw (hand-rolled) race endpoints  (from websocket-handshake-race-server.js)
//   /race         handshake + welcome + close in ONE write (the race trigger)
//   /slow-close   handshake + welcome, then delayed data + close
//   /many-frames  handshake + 50 messages + close in one write
// ---------------------------------------------------------------------------
function rawRaceUpgrade(req, socket, head, mode) {
    const key = req.headers['sec-websocket-key'];
    if (!key) {
        socket.destroy();
        return;
    }

    // RFC 6455 §4.2.2 magic GUID. (The former websocket-handshake-race-server.js
    // used a malformed GUID here, so RFC-compliant clients — curl included —
    // rejected the handshake and the PrebufferRace test silently skipped.)
    const accept = crypto.createHash('sha1')
        .update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11')
        .digest('base64');

    const response = [
        'HTTP/1.1 101 Switching Protocols',
        'Upgrade: websocket',
        'Connection: Upgrade',
        `Sec-WebSocket-Accept: ${accept}`,
        '',
        ''
    ].join('\r\n');

    if (mode === 'normal') {
        const welcomeFrame = createTextFrame('Welcome');
        const closeFrame = createCloseFrame(1000, 'bye');
        socket.write(Buffer.concat([Buffer.from(response), welcomeFrame, closeFrame]));
    } else if (mode === 'slow-close') {
        const welcomeFrame = createTextFrame('Welcome');
        socket.write(Buffer.concat([Buffer.from(response), welcomeFrame]));
        setTimeout(() => {
            const dataFrame = createTextFrame('delayed message');
            const closeFrame = createCloseFrame(1000, 'bye');
            socket.write(Buffer.concat([dataFrame, closeFrame]));
        }, 100);
    } else if (mode === 'many-frames') {
        const frames = [Buffer.from(response)];
        for (let i = 0; i < 50; i++) frames.push(createTextFrame(`msg${i}`));
        frames.push(createCloseFrame(1000, 'done'));
        socket.write(Buffer.concat(frames));
    }

    socket.on('data', () => { /* consume client data; we already sent everything */ });
    socket.on('error', () => {});
}

function createTextFrame(text) {
    const payload = Buffer.from(text);
    let header;
    if (payload.length < 126) {
        header = Buffer.alloc(2);
        header[0] = 0x81; // FIN + opcode 1 (text)
        header[1] = payload.length;
    } else if (payload.length < 65536) {
        header = Buffer.alloc(4);
        header[0] = 0x81;
        header[1] = 126;
        header.writeUInt16BE(payload.length, 2);
    } else {
        header = Buffer.alloc(10);
        header[0] = 0x81;
        header[1] = 127;
        header.writeBigUInt64BE(BigInt(payload.length), 2);
    }
    return Buffer.concat([header, payload]);
}

function createCloseFrame(code, reason) {
    const reasonBuf = Buffer.from(reason);
    const payload = Buffer.alloc(2 + reasonBuf.length);
    payload.writeUInt16BE(code, 0);
    reasonBuf.copy(payload, 2);
    const header = Buffer.alloc(2);
    header[0] = 0x88; // FIN + opcode 8 (close)
    header[1] = payload.length;
    return Buffer.concat([header, payload]);
}

// ---------------------------------------------------------------------------
// HTTP server + path-routed upgrade
// ---------------------------------------------------------------------------
const server = http.createServer((req, res) => {
    res.writeHead(404);
    res.end('Not Found');
});

server.on('upgrade', (req, socket, head) => {
    const path = new URL(req.url, 'http://localhost').pathname;

    switch (path) {
        case '/':
        case '/echo':
            // ws with noServer does not auto-emit 'connection'; emit it ourselves
            // so the registered connection handlers run.
            wssEcho.handleUpgrade(req, socket, head, (ws) => wssEcho.emit('connection', ws, req));
            break;
        case '/fragmentation':
            wssFrag.handleUpgrade(req, socket, head, (ws) => wssFrag.emit('connection', ws, req));
            break;
        case '/creative':
            wssCreative.handleUpgrade(req, socket, head, (ws) => wssCreative.emit('connection', ws, req));
            break;
        case '/race':
            rawRaceUpgrade(req, socket, head, 'normal');
            break;
        case '/slow-close':
            rawRaceUpgrade(req, socket, head, 'slow-close');
            break;
        case '/many-frames':
            rawRaceUpgrade(req, socket, head, 'many-frames');
            break;
        default:
            console.log(`[server] unknown path "${path}", destroying socket`);
            socket.destroy();
    }
});

[wssEcho, wssFrag, wssCreative].forEach((wss) => {
    wss.on('error', (err) => console.error('Server error:', err));
});

server.listen(PORT, HOST, () => {
    console.log(`Unified WebSocket test server listening on ws://localhost:${PORT}`);
    console.log('Endpoints:');
    console.log('  /echo          echo + welcome');
    console.log('  /fragmentation echo with fragmented frames (FRAGMENT_TEST:*, LARGE_FRAGMENT_TEST:*)');
    console.log('  /creative      command protocol (BOUNDARY_TEST/CLOSE_AFTER/DRIP_TEST/BIDI_TEST/TINY_FRAME_TEST)');
    console.log('  /race          handshake + welcome + close in one write');
    console.log('  /slow-close    handshake + welcome, then delayed data + close');
    console.log('  /many-frames   handshake + 50 messages + close in one write');
    console.log('Server ready. Press Ctrl+C to stop.');
});
