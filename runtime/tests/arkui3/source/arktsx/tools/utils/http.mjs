import https from "https"
import http from "http"
import fs from "fs"
import path from "path";
import os from "os"
import { Message } from "./log/message.mjs";
import { Progress } from "./ui/progress.mjs";
import { noop, sleep } from "./system.mjs";
import { Archive } from "./filesystem/archive.mjs";
import chalk from "chalk"

export class Http {

    // Method GET
    static httpGet(url, headers) {
        const protocol = url.startsWith('https') ? https : http
    
        const options = {
            method: 'GET',
            headers: headers ?? {},
            timeout: 5000,
        };
    
        return new Promise((resolve, reject) => {  
            const request = protocol.request(url, options, (response) => {
        
                let responseData = '';
            
                response.on('data', (chunk) => {
                    responseData += chunk;
                });
            
                response.on('end', () => {
                    const { statusCode } = response
                    const isSuccess = statusCode >= 200 && statusCode <= 299
                    if (isSuccess) {
                        resolve(responseData)
                    }
                    else {
                        reject(new Error(`Request failed. status: ${statusCode}, body: ${responseData}`))
                    }
                });
        
            });
              
            request.on('error', (error) => {
                reject(new Error(`Error: ${error.message}`))
            });
        
            request.end();
        })
    }

    // Method HEAD — resolves with the status code and transfers no body, so it
    // is the cheap authoritative "is this asset there" check. Nexus answers 200
    // for a present asset and 404 for an absent one, straight from the blob
    // store, with none of the search index's eventual-consistency lag.
    static httpHead(url, headers) {
        const protocol = url.startsWith('https') ? https : http

        const options = {
            method: 'HEAD',
            headers: headers ?? {},
            timeout: 30000,
        }

        return new Promise((resolve, reject) => {
            const request = protocol.request(url, options, (response) => {
                response.resume()
                resolve(response.statusCode)
            })

            request.on('error', (error) => {
                reject(new Error(`Error: ${error.message}`))
            })

            request.end()
        })
    }

    // Method DELETE — resolves with the status code. Nexus answers a successful
    // asset delete with an empty 204, so the body is not the signal here; the
    // code is (204 deleted, 404 nothing at that id, 403 no delete permission).
    static httpDelete(url, headers) {
        const protocol = url.startsWith('https') ? https : http

        const options = {
            method: 'DELETE',
            headers: headers ?? {},
            timeout: 30000,
        }

        return new Promise((resolve, reject) => {
            const request = protocol.request(url, options, (response) => {
                response.resume() // consume response body so keep-alive socket is released
                const { statusCode } = response
                resolve(statusCode)
            })

            request.on('error', (error) => {
                reject(new Error(`Error: ${error.message}`))
            })

            request.end()
        })
    }

    // Method POST
    static httpPost(url, data, headers) {
        const protocol = url.startsWith('https') ? https : http

        const postData = JSON.stringify(data)
    
        const options = {
            method: 'POST',
            headers: headers ?? {
                'Content-Type': 'application/json',
                'Content-Length': Buffer.byteLength(postData)
            },
            timeout: 5000
        };
    
        return new Promise((resolve, reject) => {
            const request = protocol.request(url, options, (response) => {
        
                let responseData = '';
            
                response.on('data', (chunk) => {
                    responseData += chunk;
                });
            
                response.on('end', () => {
                    const { statusCode } = response
                    const isSuccess = statusCode >= 200 && statusCode <= 299
                    if (isSuccess) {
                        resolve(responseData)
                    }
                    else {
                        reject(new Error(`Request failed. status: ${statusCode}, body: ${responseData}`))
                    }
                });
        
            });
              
            request.on('error', (error) => {
                reject(new Error(`Error: ${error.message}`))
            });
        
            request.write(postData);
            request.end();
        })
    }

    static upload(url, filePath, headers) {
        const protocol = url.startsWith("https://") ? https : http

        const progress = new Progress({
            message: "Uploading",
            barWidth: 50,
        })

        const totalSize = fs.statSync(filePath).size

        const options = {
            method: "PUT",
            headers: {
                "Content-Length": totalSize,
                ...headers,
            },
        }

        return new Promise((resolve, reject) => {
            const onError = (msg, stream) => {
                stream?.destroy()
                progress.onFinished(() => Message.error("File was not uploaded"))
                reject(new Error(msg))
            }

            progress.onProgress(0, 0)

            const request = protocol.request(url, options, (response) => {
                const { statusCode } = response
                const isSuccess = statusCode >= 200 && statusCode <= 299

                response.resume() // consume response body so keep-alive socket is released
                if (isSuccess) {
                    progress.onProgress(100, 100)
                    progress.onFinished(() => Message.success("File was uploaded successfully"))
                    resolve()
                }
                else {
                    onError(`Failed to put '${url}' (${statusCode})`, response)
                }
            })

            request.on("error", (error) => onError(`Error: ${error.message}`))

            let uploadedSize = 0
            request.on("data", (chunk) => {
                uploadedSize += chunk.length
                progress.onProgress(uploadedSize, totalSize)
            })

            const file = fs.createReadStream(filePath)
            file.pipe(request)
        })
    }

    static async uploadFile(httpUrl, sourceFile, headers = null) {
        Message.info(`Uploading ${chalk.yellowBright(httpUrl)} <- ${chalk.yellowBright(sourceFile)}`)
        if (!fs.existsSync(sourceFile)) {
            throw new Error(`Error: file "${sourceFile}" does not exist`)
        }
        await this.upload(httpUrl, sourceFile, headers)
    }

    static download(url, filePath, headers) {
        const protocol = url.startsWith("https://") ? https : http

        const progress = new Progress({
            message: "Downloading",
            barWidth: 50,
        })

        const downloadPath = filePath + ".download"
        const resumeOffset = fs.existsSync(downloadPath) ? fs.statSync(downloadPath).size : 0

        const reqHeaders = { ...headers ?? {} }
        if (resumeOffset > 0) {
            reqHeaders["Range"] = `bytes=${resumeOffset}-`
            Message.info(`Resuming download from ${resumeOffset} bytes (${chalk.yellowBright(downloadPath)})`)
        }

        const options = {
            method: "GET",
            headers: reqHeaders,
        }

        return new Promise((resolve, reject) => {
            const onError = (msg, stream) => {
                stream?.destroy()
                progress.onFinished(() => Message.error("File was not downloaded"))
                try {
                    fs.unlinkSync(downloadPath)
                }
                catch (error) {
                    noop(error)
                }
                reject(new Error(msg))
            }

            let downloadedSize = resumeOffset

            const request = protocol.request(url, options, (response) => {
                const { statusCode } = response
                const isSuccess = statusCode >= 200 && statusCode <= 299

                if (!isSuccess) {
                    onError(`Failed to get '${url}' (${statusCode})`, response)
                    return
                }

                if (statusCode === 206) {
                    const totalSize = resumeOffset + parseInt(response.headers["content-length"], 10)
                    response.on("data", (chunk) => {
                        downloadedSize += chunk.length
                        progress.onProgress(downloadedSize, totalSize)
                    })

                    const file = fs.createWriteStream(downloadPath, { flags: "a" })
                    file.on("finish", () => {
                        file.close()
                        fs.renameSync(downloadPath, filePath)
                        progress.onProgress(100, 100)
                        progress.onFinished(() => Message.success("Downloaded successfully"))
                        resolve()
                    })
                    file.on("error", (err) => onError(`Error: failed to write file ${filePath}: ${err}`, response))
                    response.pipe(file)
                } else {
                    // 200 — server doesn't support ranges, start fresh
                    if (resumeOffset > 0) {
                        fs.unlinkSync(downloadPath)
                        downloadedSize = 0
                    }

                    const totalSize = parseInt(response.headers["content-length"], 10)
                    response.on("data", (chunk) => {
                        downloadedSize += chunk.length
                        progress.onProgress(downloadedSize, totalSize)
                    })

                    const file = fs.createWriteStream(downloadPath)
                    file.on("finish", () => {
                        file.close()
                        fs.renameSync(downloadPath, filePath)
                        progress.onProgress(100, 100)
                        progress.onFinished(() => Message.success("Downloaded successfully"))
                        resolve()
                    })
                    file.on("error", (err) => onError(`Error: failed to write file ${filePath}: ${err}`, response))
                    response.pipe(file)
                }
            })

            request.on("error", (error) => onError(`Error: ${error.message}`))

            request.end()
        })
    }

    static async downloadFile(httpUrl, outDir, fileName = null, headers = null) {
        // Improve: Check if already downloaded
        Message.info(`Downloading ${chalk.yellowBright(httpUrl)} -> ${chalk.yellowBright(outDir)}...`)
    
        fs.mkdirSync(outDir, {overwrite: true, recursive: true})
        await this.download(httpUrl, `${outDir}/${fileName}`, headers)
    }

    static async downloadArchive(httpUrl, outDir, stripPrefix = null, headers = null, copy = false) {

        // Improve: Check if already downloaded

        const url = new URL(httpUrl)
        let fileName = path.basename(url.pathname)
        fileName = fileName.replaceAll(":", "_") // Improve: validate the file name is correct
        fs.mkdirSync(outDir, {overwrite: true, recursive: true})

        const archive = new Archive(fileName)

        if (process.env.HTTP_CACHE_DIR) {
            const cachedFilePath = path.join(process.env.HTTP_CACHE_DIR, fileName)
            const cachedDir = path.join(process.env.HTTP_CACHE_DIR, "unzip", archive.basename())
            const lockFile = cachedFilePath + ".lock"
    
            while(true) {
                if (fs.existsSync(cachedDir) && !fs.existsSync(lockFile)) {
                    if (copy) { // Make a copy
                        console.log(chalk.green(`Make copy to ${outDir} from ${cachedDir}`))
                        fs.cpSync(cachedDir, outDir, {recursive: true})
                    } else { // Make symlinks
                        fs.readdirSync(cachedDir).forEach(file => {
                            const src = path.join(cachedDir, file)
                            const dest = path.join(outDir, file)
                            console.log(chalk.green(`Make symlink to ${src} from ${dest}`))
                            try {
                                fs.symlinkSync(src, dest)
                            } catch (err) {
                                console.log(err)
                            }
                        })
                    }
                    break
                } else {
                    try {
                        fs.mkdirSync(lockFile)
    
                        Message.info(`Downloading ${chalk.yellowBright(httpUrl)} to ${chalk.yellowBright(cachedFilePath)}...`)

                        await this.download(httpUrl, cachedFilePath, headers).catch(err => {
                            Message.error("Download error: " + err + ", remove cachedFile:" + cachedFilePath)
                            fs.rmdirSync(lockFile)
                            fs.unlinkSync(cachedFilePath)
                            process.exit(1)
                        })
    
                        archive.setPath(cachedFilePath)

                        Message.info(`Unzipping ${chalk.yellowBright(cachedFilePath)} to ${chalk.yellowBright(cachedDir)}`)
                        await archive.extract(cachedDir, stripPrefix).then(() => {
                            console.log("Remove lock file: " + lockFile)
                            fs.rmdirSync(lockFile)
                        })
    
                    } catch (err) {
                        if (err.code === "EEXIST") {
                            let counter = 0
                            while (fs.existsSync(lockFile)) {
                                await sleep(1000)
                                if (++counter % 5 === 0) {
                                    console.log("Waiting for " + lockFile + " to be deleted: " + counter + " secs.")
                                }
                            }
                            console.log(lockFile + " deleted in " + counter + " secs.")
                        } else {
                            throw err
                        }
                    }
                }
            }
        } else {
            /* download in tmp */
            const tmp = (!process.env.ARKUI3_DOWNLOAD_TMP) ?
                path.resolve(path.join(os.tmpdir(), fileName)) :
                path.resolve(path.join(process.env.ARKUI3_DOWNLOAD_TMP, fileName))

            if (fs.existsSync(tmp)) {
                Message.info(`Found ${chalk.yellowBright(tmp)}`)
            } else {
                Message.info(`Downloading ${chalk.yellowBright(httpUrl)} to ${chalk.yellowBright(tmp)}...`)
                await this.download(httpUrl, tmp, headers)
            }

            archive.setPath(tmp)

            await archive.extract(outDir, stripPrefix).catch(async () => {
                Message.error(`Failed to extract ${archive.getPath()}`)
                Message.info(`Downloading ${chalk.yellowBright(httpUrl)} from scratch...`)
                // update the cached archive
                await this.download(httpUrl, tmp, headers)
                // and make another attempt
                await archive.extract(outDir, stripPrefix).catch(() => {
                    Message.error(`Failed to extract ${archive.getPath()}`)
                    process.exit(1)
                })
            })
        }

        Message.success('Extracted successfully')
    }
}
