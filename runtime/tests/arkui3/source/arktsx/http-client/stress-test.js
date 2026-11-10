#!/usr/bin/env node

const fs = require('fs');
const crypto = require('crypto');
const http = require('http');
const path = require('path');
const { spawn, execSync } = require('child_process');
const { promisify } = require('util');

// Promisify fs functions
const fsWrite = promisify(fs.write);
const fsOpen = promisify(fs.open);
const fsClose = promisify(fs.close);
const fsUnlink = promisify(fs.unlink);
const fsStat = promisify(fs.stat);

// Global cleanup tracking
const tempFiles = [];

function registerTempFile(filename) {
    tempFiles.push(filename);
}

function cleanupTempFiles() {
    for (const file of tempFiles) {
        try {
            fs.unlinkSync(file);
        } catch (err) {
            // ignore errors
        }
    }
}

// Register cleanup handlers
process.on('exit', cleanupTempFiles);
process.on('SIGINT', () => {
    cleanupTempFiles();
    process.exit(1);
});
process.on('SIGTERM', () => {
    cleanupTempFiles();
    process.exit(1);
});

// Default values
const DEFAULT_SIZE_MB = 10;
const DEFAULT_PORT = 8080;

// Parse command line arguments
function parseArgs() {
    const args = process.argv.slice(2);
    let sizeMB = DEFAULT_SIZE_MB;
    let port = DEFAULT_PORT;
    let checksum = true;
    let sparse = false;
    let verbose = false;
    let help = false;

    const positional = [];

    for (let i = 0; i < args.length; i++) {
        const arg = args[i];
        if (arg === '--no-checksum') {
            checksum = false;
        } else if (arg === '--sparse') {
            sparse = true;
        } else if (arg === '--verbose') {
            verbose = true;
        } else if (arg === '--help') {
            help = true;
        } else if (arg.startsWith('--')) {
            console.error(`Error: Unknown option ${arg}`);
            showHelp();
            process.exit(1);
        } else {
            positional.push(arg);
        }
    }

    if (help) {
        showHelp();
        process.exit(0);
    }

    if (positional.length >= 1) {
        sizeMB = parseInt(positional[0], 10);
        if (isNaN(sizeMB) || sizeMB <= 0) {
            console.error('Error: SIZE_MB must be a positive integer');
            process.exit(1);
        }
    }

    if (positional.length >= 2) {
        port = parseInt(positional[1], 10);
        if (isNaN(port) || port < 1 || port > 65535) {
            console.error('Error: PORT must be a valid port number (1-65535)');
            process.exit(1);
        }
    }

    return { sizeMB, port, checksum, sparse, verbose };
}

function showHelp() {
    console.log(`
Usage: ${path.basename(process.argv[1])} [OPTIONS] [SIZE_MB] [PORT]

Stress test for HTTP client downloads.

Arguments:
  SIZE_MB              Size in megabytes (default: ${DEFAULT_SIZE_MB})
  PORT                 Port for HTTP server (default: ${DEFAULT_PORT})

Options:
  --no-checksum        Skip SHA256 validation
  --sparse             Create sparse file (fast, all zeros)
  --verbose            Show more details
  --help               Show this help message

Examples:
  ${path.basename(process.argv[1])}                     # 10MB with SHA256 validation on port ${DEFAULT_PORT}
  ${path.basename(process.argv[1])} 100 8080            # 100MB with SHA256 validation on port 8080
  ${path.basename(process.argv[1])} 50 --no-checksum    # 50MB without SHA256 validation
  ${path.basename(process.argv[1])} 200 --sparse        # 200MB sparse file (fast creation)

The test:
  1. Creates test file (random or sparse)
  2. Starts HTTP server
  3. Downloads file via http-client demo
  4. Validates SHA256 checksum (if enabled)
  5. Cleans up temporary files
`);
}

// Simple pseudorandom number generator (LCG)
class SimplePRNG {
    constructor(seed = 12345) {
        this.seed = seed % 2147483647;
        if (this.seed <= 0) this.seed += 2147483646;
    }

    next() {
        this.seed = (this.seed * 48271) % 2147483647;
        return this.seed;
    }

    nextByte() {
        return this.next() % 256;
    }

    fillBuffer(buffer, offset, length) {
        for (let i = 0; i < length; i++) {
            buffer[offset + i] = this.nextByte();
        }
    }
}

// Create pseudorandom test file using simple PRNG
async function createRandomFile(filename, sizeBytes) {
    const chunkSize = 65536;
    const fd = await fsOpen(filename, 'w');
    const buffer = Buffer.alloc(chunkSize);
    const prng = new SimplePRNG(42); // Fixed seed for reproducibility

    try {
        let remaining = sizeBytes;
        while (remaining > 0) {
            const cur = Math.min(chunkSize, remaining);
            prng.fillBuffer(buffer, 0, cur);
            await fsWrite(fd, buffer, 0, cur, null);
            remaining -= cur;
        }
    } finally {
        await fsClose(fd);
    }
}

// Create sparse file using truncate
async function createSparseFile(filename, sizeBytes) {
    const fd = await fsOpen(filename, 'w');
    await fsClose(fd);
    // Use fs.truncate to create sparse file
    await promisify(fs.truncate)(filename, sizeBytes);
}

// Compute SHA256 of a file
async function computeSHA256(filename) {
    return new Promise((resolve, reject) => {
        const hash = crypto.createHash('sha256');
        const stream = fs.createReadStream(filename);

        stream.on('data', (data) => hash.update(data));
        stream.on('end', () => resolve(hash.digest('hex')));
        stream.on('error', reject);
    });
}

// Start HTTP server
function startHTTPServer(port, filePath, verbose) {
    return new Promise((resolve) => {
        const server = http.createServer((req, res) => {
            if (verbose) {
                console.log(`HTTP request: ${req.method} ${req.url}`);
            }

            if (req.url === '/' || req.url === `/${path.basename(filePath)}`) {
                const stats = fs.statSync(filePath);
                res.writeHead(200, {
                    'Content-Type': 'application/octet-stream',
                    'Content-Length': stats.size
                });

                const stream = fs.createReadStream(filePath);
                stream.pipe(res);
            } else {
                res.writeHead(404);
                res.end('Not found');
            }
        });

        server.listen(port, () => {
            if (verbose) {
                console.log(`HTTP server listening on port ${port}`);
            }
            resolve(server);
        });

        server.on('error', (err) => {
            console.error(`HTTP server error: ${err.message}`);
            process.exit(1);
        });
    });
}

// Run npm run:demo command
async function runDemo(port, testFile, outputFile, timeoutSeconds, verbose) {
    return new Promise((resolve, reject) => {
        const url = `http://localhost:${port}/${testFile}`;
        const env = {
            ...process.env,
            LD_LIBRARY_PATH: path.join(__dirname, '../.packages'),
            ARKTSX_ARGUMENTS: `${url} ${outputFile}`
        };

        if (verbose) {
            console.log(`Running demo with URL: ${url}`);
            console.log(`Output file: ${outputFile}`);
            console.log(`Environment: LD_LIBRARY_PATH=${env.LD_LIBRARY_PATH}`);
        }

        const npmProcess = spawn('npm', ['run', 'run:demo'], {
            cwd: __dirname,
            env,
            stdio: verbose ? 'inherit' : 'pipe'
        });

        let timeoutId;
        if (timeoutSeconds > 0) {
            timeoutId = setTimeout(() => {
                npmProcess.kill('SIGTERM');
                reject(new Error(`Download timed out after ${timeoutSeconds} seconds`));
            }, timeoutSeconds * 1000);
        }

        npmProcess.on('close', (code) => {
            if (timeoutId) clearTimeout(timeoutId);
            if (code === 0) {
                resolve();
            } else {
                reject(new Error(`npm run:demo exited with code ${code}`));
            }
        });

        npmProcess.on('error', (err) => {
            if (timeoutId) clearTimeout(timeoutId);
            reject(err);
        });
    });
}

// Main function
async function main() {
    const { sizeMB, port, checksum, sparse, verbose } = parseArgs();

    console.log('=== HTTP Stress Test ===');
    console.log(`Size: ${sizeMB}MB`);
    console.log(`Port: ${port}`);
    console.log(`Mode: ${sparse ? 'sparse' : 'random'}`);
    console.log(`Checksum: ${checksum ? 'enabled' : 'disabled'}`);
    console.log('');

    const testFile = 'testfile.bin';
    const downloadedFile = 'downloaded.bin';
    const sizeBytes = sizeMB * 1024 * 1024;

    // Create test file
    if (sparse) {
        console.log(`Creating ${sizeMB}MB sparse test file...`);
        await createSparseFile(testFile, sizeBytes);
        registerTempFile(testFile);
    } else {
        console.log(`Creating ${sizeMB}MB pseudorandom test file...`);
        await createRandomFile(testFile, sizeBytes);
        registerTempFile(testFile);
    }

    // Compute checksum if enabled
    let testFileSHA256;
    if (checksum) {
        console.log('Computing SHA256 of test file...');
        testFileSHA256 = await computeSHA256(testFile);
        console.log(`Test file SHA256: ${testFileSHA256}`);
    }

    // Start HTTP server
    console.log(`Starting HTTP server on port ${port}...`);
    const server = await startHTTPServer(port, testFile, verbose);

    // Give server time to start
    await new Promise(resolve => setTimeout(resolve, 2000));

    // Run the http-client demo
    console.log('Starting http-client download...');

    // Calculate timeout: 60 seconds per 100MB, minimum 30 seconds
    let timeoutSeconds = Math.floor(sizeMB * 60 / 100 + 30);
    if (timeoutSeconds < 30) {
        timeoutSeconds = 30;
    }
    console.log(`Using timeout: ${timeoutSeconds} seconds`);

    try {
        await runDemo(port, testFile, downloadedFile, timeoutSeconds, verbose);
    } catch (err) {
        console.error(`Download failed: ${err.message}`);
        server.close();
        await fsUnlink(testFile).catch(() => {});
        await fsUnlink(downloadedFile).catch(() => {});
        process.exit(1);
    }

    // Stop server
    server.close();

    // Verify downloaded file exists
    try {
        await fsStat(downloadedFile);
        registerTempFile(downloadedFile);
    } catch (err) {
        console.error(`ERROR: Downloaded file not found (expected ${downloadedFile})`);
        await fsUnlink(testFile).catch(() => {});
        process.exit(1);
    }

    // Validate checksum if enabled
    if (checksum) {
        console.log('Computing SHA256 of downloaded file...');
        const downloadedSHA256 = await computeSHA256(downloadedFile);
        console.log(`Downloaded file SHA256: ${downloadedSHA256}`);

        if (testFileSHA256 === downloadedSHA256) {
            console.log('✅ SHA256 checksums match! Data integrity verified.');
        } else {
            console.log('❌ ERROR: SHA256 checksums mismatch!');
            console.log(`Expected: ${testFileSHA256}`);
            console.log(`Got:      ${downloadedSHA256}`);
            await fsUnlink(testFile).catch(() => {});
            await fsUnlink(downloadedFile).catch(() => {});
            process.exit(1);
        }
    } else {
        console.log('✅ Download completed successfully (checksum validation skipped).');
    }

    // Clean up
    await fsUnlink(testFile).catch(() => {});
    await fsUnlink(downloadedFile).catch(() => {});

    console.log('✅ Stress test completed successfully.');
}

// Run main with error handling
main().catch((err) => {
    console.error('Fatal error:', err);
    process.exit(1);
});