const http = require('http');
const path = require('path');
const { readFile } = require('fs/promises');

const PORT = 18080;

const BIN_PAYLOAD = Buffer.from([0x01, 0x02, 0x03, 0x04]);
const PNG_PATH = path.join(__dirname, 'resources', '1x1.png');

let pngPayloadPromise;
function getPngPayload() {
    if (!pngPayloadPromise) {
        pngPayloadPromise = readFile(PNG_PATH);
    }
    return pngPayloadPromise;
}

const server = http.createServer(async (req, res) => {
    const start = Date.now();
    const requestPath = req.url ?? '/';
    const method = req.method ?? 'GET';
    console.log(`[server] ${method} ${requestPath}`);

    if (req.url === '/test.bin') {
        const statusCode = 200;
        res.statusCode = statusCode;
        res.end(BIN_PAYLOAD);
        console.log(`[server] ${method} ${requestPath} -> ${statusCode} (${BIN_PAYLOAD.length} bytes, ${Date.now() - start} ms)`);
    } else if (req.url === '/redirect301/test.bin') {
        const statusCode = 301;
        res.statusCode = statusCode;
        res.setHeader('Location', '/test.bin');
        res.end();
        console.log(`[server] ${method} ${requestPath} -> ${statusCode} (Location: /test.bin, ${Date.now() - start} ms)`);
    } else if (req.url === '/test.png') {
        try {
            const pngPayload = await getPngPayload();
            const statusCode = 200;
            res.statusCode = statusCode;
            res.end(pngPayload);
            console.log(`[server] ${method} ${requestPath} -> ${statusCode} (${pngPayload.length} bytes, ${Date.now() - start} ms)`);
        } catch (error) {
            const statusCode = 500;
            res.statusCode = statusCode;
            res.end('Failed to load PNG');
            console.error(`[server] ${method} ${requestPath} -> ${statusCode} (${Date.now() - start} ms): ${error instanceof Error ? error.message : String(error)}`);
        }
    } else {
        const statusCode = 404;
        res.statusCode = statusCode;
        res.end('Not found');
        console.log(`[server] ${method} ${requestPath} -> ${statusCode} (9 bytes, ${Date.now() - start} ms)`);
    }
});

server.on('error', (error) => {
    console.error(`[server] error: ${error instanceof Error ? error.message : String(error)}`);
});

server.listen(PORT, () => {
    console.log(`Test server running at http://localhost:${PORT}/`);
});
