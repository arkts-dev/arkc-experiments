/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "libc-interop.h"
#include <cstdint>
#include <csignal>
#ifndef KOALA_WINDOWS
#include <execinfo.h>
#endif
#ifdef KOALA_IOS
#include <spawn.h>
#endif
#include <cstdlib>
#include <cstdio>
#include <unistd.h>
#ifndef KOALA_WINDOWS
#include <dlfcn.h>
#include <sys/ucontext.h>
#include <sys/poll.h>
#endif
#include <sys/time.h>
#include <cstring>
#include <vector>


// UTF-8 validation helper: returns number of bytes that form valid UTF-8 sequences
// within the given buffer up to max_len. Sets *used to the number of bytes consumed.
static size_t utf8_valid_length(const uint8_t* data, size_t max_len, size_t* used) {
    size_t pos = 0;
    while (pos < max_len) {
        uint8_t b = data[pos];
        if (b <= 0x7F) {
            // ASCII character, single byte
            pos++;
            continue;
        }
        // Multi-byte sequence
        if ((b & 0xE0) == 0xC0) {
            // 2-byte sequence
            if (pos + 1 >= max_len) break; // incomplete
            if ((data[pos + 1] & 0xC0) != 0x80) break; // invalid continuation
            // Check for overlong encoding: must not be 0xC0 0x80 (overlong null)
            if (b == 0xC0 && data[pos + 1] == 0x80) break;
            pos += 2;
        } else if ((b & 0xF0) == 0xE0) {
            // 3-byte sequence
            if (pos + 2 >= max_len) break;
            if ((data[pos + 1] & 0xC0) != 0x80) break;
            if ((data[pos + 2] & 0xC0) != 0x80) break;
            // Check for overlong encoding: must not be 0xE0 0x80 0x80
            if (b == 0xE0 && data[pos + 1] == 0x80 && data[pos + 2] == 0x80) break;
            pos += 3;
        } else if ((b & 0xF8) == 0xF0) {
            // 4-byte sequence
            if (pos + 3 >= max_len) break;
            if ((data[pos + 1] & 0xC0) != 0x80) break;
            if ((data[pos + 2] & 0xC0) != 0x80) break;
            if ((data[pos + 3] & 0xC0) != 0x80) break;
            // Check for overlong encoding: must not be 0xF0 0x80 0x80 0x80
            if (b == 0xF0 && data[pos + 1] == 0x80 && data[pos + 2] == 0x80 && data[pos + 3] == 0x80) break;
            // Check for code points beyond U+10FFFF (i.e., > 0xF4 0x8F 0xBF 0xBF)
            if (b > 0xF4 || (b == 0xF4 && data[pos + 1] > 0x8F)) break;
            pos += 4;
        } else {
            // Invalid leading byte
            break;
        }
    }
    *used = pos;
    return pos;
}

#ifndef KOALA_WINDOWS
// Previous signal handlers for chaining (using sigaction)
static struct sigaction prev_sigsegv_action;
static struct sigaction prev_sigbus_action;
static struct sigaction prev_sigabrt_action;
static struct sigaction prev_sigfpe_action;
static struct sigaction prev_sigill_action;
static struct sigaction prev_sigtrap_action;
#endif

#ifndef KOALA_WINDOWS
static void crash_handler(int sig, siginfo_t* info, void* context) {
    // TODO: (ekorobeinikov) backtrace functions are not supported in Bionic.
    // Must be implemented via android log for example.
#ifdef KOALA_ANDROID
    return;
#else
    const char* sig_name = "unknown signal";
    if (sig == SIGSEGV) sig_name = "SIGSEGV";
    else if (sig == SIGBUS) sig_name = "SIGBUS";
    else if (sig == SIGABRT) sig_name = "SIGABRT";
    else if (sig == SIGFPE) sig_name = "SIGFPE";
    else if (sig == SIGILL) sig_name = "SIGILL";
    else if (sig == SIGTRAP) sig_name = "SIGTRAP";

    // Write signal info with fault address if available
    char buf[256];
    int len;
    if (info && (sig == SIGSEGV || sig == SIGBUS || sig == SIGILL || sig == SIGFPE || sig == SIGTRAP)) {
        len = snprintf(buf, sizeof(buf), "Caught %s (%d) at address %p\n",
                      sig_name, sig, info->si_addr);
    } else {
        len = snprintf(buf, sizeof(buf), "Caught %s (%d)\n", sig_name, sig);
    }
    (void)write(STDERR_FILENO, buf, len < (int)sizeof(buf) ? len : (int)sizeof(buf) - 1);

    // Get backtrace from context if available
    void* array[50];
    size_t size = backtrace(array, 50);

    // Write backtrace header
    const char* bt_header = "Backtrace:\n";
    (void)write(STDERR_FILENO, bt_header, strlen(bt_header));

    // Try to get symbols with backtrace_symbols_fd (async-signal-safe)
    backtrace_symbols_fd(array, size, STDERR_FILENO);

    // Chain to previous handler if it exists
    struct sigaction* prev_action = nullptr;
    if (sig == SIGSEGV) prev_action = &prev_sigsegv_action;
    else if (sig == SIGBUS) prev_action = &prev_sigbus_action;
    else if (sig == SIGABRT) prev_action = &prev_sigabrt_action;
    else if (sig == SIGFPE) prev_action = &prev_sigfpe_action;
    else if (sig == SIGILL) prev_action = &prev_sigill_action;
    else if (sig == SIGTRAP) prev_action = &prev_sigtrap_action;

    if (prev_action && prev_action->sa_handler != nullptr &&
        prev_action->sa_handler != (void (*)(int))crash_handler) {
        const char* chain_msg = "Chaining to previous signal handler...\n";
        (void)write(STDERR_FILENO, chain_msg, strlen(chain_msg));

        if (prev_action->sa_flags & SA_SIGINFO) {
            if (prev_action->sa_sigaction) {
                prev_action->sa_sigaction(sig, info, context);
            }
        } else {
            if (prev_action->sa_handler) {
                prev_action->sa_handler(sig);
            }
        }
    }

    _exit(1);
#endif
}
#endif

// errno()
KInt impl_Libc_Errno() {
    return errno;
}
KOALA_INTEROP_DIRECT_0(Libc_Errno, KInt)

// strerror(i32 errnum)
KStringPtr impl_Libc_Strerror(KInt errnum) {
    const char* msg = strerror(errnum);
    return KStringPtr(msg, strlen(msg), true);
}
KOALA_INTEROP_1(Libc_Strerror, KStringPtr, KInt)

// strerror_current()
KStringPtr impl_Libc_Strerror_current() {
    const char* msg = strerror(errno);
    return KStringPtr(msg, strlen(msg), true);
}
KOALA_INTEROP_0(Libc_Strerror_current, KStringPtr)

// getenv(String name)
KStringPtr impl_Libc_Getenv(const KStringPtr& name) {
    std::string nameStr = kStringPtrToString(name);
    const char* value = getenv(nameStr.c_str());
    if (value == nullptr) {
        return KStringPtr("");
    }
    return KStringPtr(value, strlen(value), true);
}
KOALA_INTEROP_1(Libc_Getenv, KStringPtr, KStringPtr)

// getpid()
KInt impl_Libc_Getpid() {
    return getpid();
}
KOALA_INTEROP_DIRECT_0(Libc_Getpid, KInt)

void impl_Libc_Exit(KInt code) {
    exit(code);
}
KOALA_INTEROP_DIRECT_V1(Libc_Exit, KInt)

void impl_Libc_Usleep(KInt us) {
    usleep(us);
}
KOALA_INTEROP_V1(Libc_Usleep, KInt)

KInt impl_Libc_Pipe(KInt* readfd, KInt* writefd) {
    int fds[2];
#ifdef KOALA_WINDOWS
    int result = _pipe(fds, 0, _O_BINARY);
#else
    int result = pipe(fds);
#endif
    if (result == 0) {
        if (readfd) readfd[0] = fds[0];
        if (writefd) writefd[0] = fds[1];
    } else {
        if (readfd) readfd[0] = -1;
        if (writefd) writefd[0] = -1;
    }
    return result;
}
KOALA_INTEROP_2(Libc_Pipe, KInt, KInt*, KInt*)

#ifdef KOALA_WINDOWS
#include <windows.h>
#include <io.h>
#include <stdio.h>

// pollfd structure (if not using winsock2.h)
struct pollfd {
    int fd;
    short events;
    short revents;
};

int pipe_poll(struct pollfd* fds, int nfds, int timeout_ms) {
    int ready_count = 0;
    DWORD start_time = GetTickCount();

    do {
        ready_count = 0;
        for (int i = 0; i < nfds; i++) {
            fds[i].revents = 0;
            if (fds[i].fd < 0) continue;

            // Convert CRT file descriptor to Win32 HANDLE
            HANDLE hPipe = (HANDLE)_get_osfhandle(fds[i].fd);
            if (hPipe == INVALID_HANDLE_VALUE) {
                fds[i].revents |= 0x0008; // POLLNVAL
                ready_count++;
                continue;
            }

            DWORD bytesAvail = 0;
            // Check for data available to read (POLLIN)
            if (fds[i].events & 0x0001) { // POLLIN
                if (PeekNamedPipe(hPipe, NULL, 0, NULL, &bytesAvail, NULL)) {
                    if (bytesAvail > 0) {
                        fds[i].revents |= 0x0001; // POLLIN
                    }
                } else {
                    // PeekNamedPipe fails if the pipe is closed/broken
                    if (GetLastError() == ERROR_BROKEN_PIPE) {
                        fds[i].revents |= 0x0010; // POLLHUP
                    } else {
                        fds[i].revents |= 0x0008; // POLLNVAL
                    }
                }
            }

            // Note: POLLOUT is harder to check for pipes without blocking.
            // Most emulations assume pipes are always writable if not broken.
            if (fds[i].events & 0x0004) { // POLLOUT
                fds[i].revents |= 0x0004;
            }

            if (fds[i].revents != 0) {
                ready_count++;
            }
        }

        if (ready_count > 0 || timeout_ms == 0) break;
        
        Sleep(10); // Avoid 100% CPU usage in the loop
    } while (timeout_ms == -1 || (GetTickCount() - start_time) < (DWORD)timeout_ms);

    return ready_count;
}
#endif

KInt impl_Libc_Poll(KNativePointer fds, KInt nfds, KInt timeout_ms) {
#ifdef KOALA_WINDOWS
    // Only works on pipes.
    int result = pipe_poll(reinterpret_cast<struct pollfd*>(fds), nfds, timeout_ms);
#else
    int result = poll(reinterpret_cast<struct pollfd*>(fds), nfds, timeout_ms);
#endif
    return static_cast<KInt>(result);
}
KOALA_INTEROP_3(Libc_Poll, KInt, KNativePointer, KInt, KInt)

KLong impl_Libc_Gettimeofday_us() {
    struct timeval tv;
    gettimeofday(&tv, nullptr);
    return static_cast<KLong>(tv.tv_sec) * 1000000 + static_cast<KLong>(tv.tv_usec);
}
KOALA_INTEROP_DIRECT_0(Libc_Gettimeofday_us, KLong)

void impl_Libc_InitCrashHandlers() {
#ifndef KOALA_WINDOWS
    // Set up sigaction structure
    struct sigaction sa;
    sigemptyset(&sa.sa_mask);
    sa.sa_sigaction = crash_handler;
    sa.sa_flags = SA_SIGINFO | SA_RESTART;

    // Save previous handlers and install ours for common fatal signals
    sigaction(SIGSEGV, &sa, &prev_sigsegv_action);
    sigaction(SIGBUS, &sa, &prev_sigbus_action);
    sigaction(SIGABRT, &sa, &prev_sigabrt_action);
    sigaction(SIGFPE, &sa, &prev_sigfpe_action);
    sigaction(SIGILL, &sa, &prev_sigill_action);
    sigaction(SIGTRAP, &sa, &prev_sigtrap_action);
#endif
}
KOALA_INTEROP_DIRECT_V0(Libc_InitCrashHandlers)

KInteropBuffer impl_Libc_DataToArrayBuffer(
    KNativePointer data, KInt offset, KInt length)
{
    if (!data || offset < 0 || length < 0) return KInteropBuffer { 0, nullptr, 0, nullptr };
    return KInteropBuffer { length, (uint8_t*)data + offset, 0, nullptr };
}
KOALA_INTEROP_3(Libc_DataToArrayBuffer, KInteropBuffer, KNativePointer, KInt, KInt)

KStringPtr impl_Libc_BufferToString(KInteropBuffer buffer, KInt offset, KInt length, KInt* usedBytes)
{
    // Validate offset and length within buffer bounds
    if (offset < 0 || length < 0 || offset + length > buffer.length) {
        // Invalid parameters: return empty string and set usedBytes to 0
        if (usedBytes) {
            usedBytes[0] = 0;
        }
        return KStringPtr("");
    }

    const uint8_t* data = static_cast<const uint8_t*>(buffer.data) + offset;
    size_t max_len = static_cast<size_t>(length);
    size_t used = 0;

    // Determine how many bytes form valid UTF-8 sequences
    utf8_valid_length(data, max_len, &used);

    // Create string from the valid UTF-8 bytes (could be zero length)
    KStringPtr result(reinterpret_cast<const char*>(data), used, false);
    if (usedBytes) {
        usedBytes[0] = used;
    }
    return result;
}
KOALA_INTEROP_4(Libc_BufferToString, KStringPtr, KInteropBuffer, KInt, KInt, KInt*)


KStringPtr impl_Libc_DirectBufferToString(KNativePointer dataBuffer, KInt dataLength, KInt offset, KInt length, KInt* usedBytes)
{
    // Validate offset and length within buffer bounds
    if (offset < 0 || length < 0 || offset + length > dataLength) {
        // Invalid parameters: return empty string and set usedBytes to 0
        return KStringPtr("");
    }

    const uint8_t* data = static_cast<const uint8_t*>(dataBuffer) + offset;
    size_t max_len = static_cast<size_t>(length);
    size_t used = 0;

    // Determine how many bytes form valid UTF-8 sequences
    utf8_valid_length(data, max_len, &used);

    // Create string from the valid UTF-8 bytes (could be zero length)
    KStringPtr result(reinterpret_cast<const char*>(data), used, false);
    if (usedBytes) {
        usedBytes[0] = used;
    }
    return result;
}
KOALA_INTEROP_5(Libc_DirectBufferToString, KStringPtr, KNativePointer, KInt, KInt, KInt, KInt*)

void impl_Libc_StringToBuffer(const KStringPtr& string, KInteropBuffer buffer, KInt offset, KInt length)
{
    if (!buffer.data || offset < 0) return;
    KInt left = buffer.length - offset;
    if (left > 0) {
        memcpy((char*)buffer.data + offset, string.data(), string.length() < left ? string.length() : left);
    }
}
KOALA_INTEROP_V4(Libc_StringToBuffer, KStringPtr, KInteropBuffer, KInt, KInt)

KInt impl_Libc_StringToData(const KStringPtr& string, KNativePointer buffer, KInt offset, KInt length)
{
    KInt real = string.length() < length ? string.length() : length;
    memcpy((char*)buffer + offset, string.data(), real);
    return real;
}
KOALA_INTEROP_4(Libc_StringToData, KInt, KStringPtr, KNativePointer, KInt, KInt)

void impl_Libc_MemoryCopy(KNativePointer destination, KInt destinationLength, KNativePointer source, KInt sourceLength) {
    if (!destination || !source || destinationLength < 0 || sourceLength < 0) return;
    memmove(destination, source, sourceLength > destinationLength ? destinationLength : sourceLength);
}
KOALA_INTEROP_DIRECT_V4(Libc_MemoryCopy, KNativePointer, KInt, KNativePointer, KInt)


void impl_Libc_BufferCopy(KNativePointer destination, KInt destinationLength,  KInteropBuffer source, KInt sourceOffset, KInt sourceLength) {
    if (!destination || !source.data || destinationLength < 0 || sourceLength < 0 || sourceOffset < 0) return;
    memmove(destination, (uint8_t*)source.data + sourceOffset, sourceLength > destinationLength ? destinationLength : sourceLength);
}
KOALA_INTEROP_V5(Libc_BufferCopy, KNativePointer, KInt, KInteropBuffer, KInt, KInt)

KInt impl_Libc_BufferReadI8(KNativePointer buffer, KInt offset) {
    if (!buffer || offset < 0) return 0;
    return *((uint8_t*)buffer + offset);
}
KOALA_INTEROP_DIRECT_2(Libc_BufferReadI8, KInt, KNativePointer, KInt)

void impl_Libc_BufferWriteI8(KNativePointer buffer, KInt offset, KInt value) {
    if (!buffer || offset < 0) return;
    *((uint8_t*)buffer + offset) = value;
}
KOALA_INTEROP_DIRECT_V3(Libc_BufferWriteI8, KNativePointer, KInt, KInt)


KInt impl_Libc_BufferReadI16(KNativePointer buffer, KInt offset) {
    if (!buffer || offset < 0) return 0;
    return *(uint16_t*)((uint8_t*)buffer + offset);
}
KOALA_INTEROP_DIRECT_2(Libc_BufferReadI16, KInt, KNativePointer, KInt)

void impl_Libc_BufferWriteI16(KNativePointer buffer, KInt offset, KInt value) {
    if (!buffer || offset < 0) return;
    *(uint16_t*)((uint8_t*)buffer + offset) = value;
}
KOALA_INTEROP_DIRECT_V3(Libc_BufferWriteI16, KNativePointer, KInt, KInt)

KInt impl_Libc_BufferReadI32(KNativePointer buffer, KInt offset) {
    if (!buffer || offset < 0) return 0;
    return *(uint32_t*)((uint8_t*)buffer + offset);
}
KOALA_INTEROP_DIRECT_2(Libc_BufferReadI32, KInt, KNativePointer, KInt)

void impl_Libc_BufferWriteI32(KNativePointer buffer, KInt offset, KInt value) {
    if (!buffer || offset < 0) return;
    *(uint32_t*)((uint8_t*)buffer + offset) = value;
}
KOALA_INTEROP_DIRECT_V3(Libc_BufferWriteI32, KNativePointer, KInt, KInt)

KFloat impl_Libc_BufferReadF32(KNativePointer buffer, KInt offset) {
    if (!buffer || offset < 0) return 0;
    return *(float*)((uint8_t*)buffer + offset);
}
KOALA_INTEROP_DIRECT_2(Libc_BufferReadF32, KFloat, KNativePointer, KInt)

void impl_Libc_BufferWriteF32(KNativePointer buffer, KInt offset, KFloat value) {
    if (!buffer || offset < 0) return;
    *(float*)((uint8_t*)buffer + offset) = value;
}
KOALA_INTEROP_DIRECT_V3(Libc_BufferWriteF32, KNativePointer, KInt, KFloat)

KDouble impl_Libc_BufferReadF64(KNativePointer buffer, KInt offset) {
    if (!buffer || offset < 0) return 0;
    return *(double*)((uint8_t*)buffer + offset);
}
KOALA_INTEROP_DIRECT_2(Libc_BufferReadF64, KDouble, KNativePointer, KInt)

void impl_Libc_BufferWriteF64(KNativePointer buffer, KInt offset, KDouble value) {
    if (!buffer || offset < 0) return;
    *(double*)((uint8_t*)buffer + offset) = value;
}
KOALA_INTEROP_DIRECT_V3(Libc_BufferWriteF64, KNativePointer, KInt, KDouble)

KLong impl_Libc_GetProcessMemoryRSS() {
// OHOS runs a Linux kernel, so /proc/self/status is available there too
#if defined(KOALA_LINUX) || defined(KOALA_OHOS)
    FILE* f = fopen("/proc/self/status", "r");
    if (!f) return 0;
    char line[256];
    KLong rss = 0;
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "VmRSS:", 6) == 0) {
            sscanf(line + 6, "%ld", &rss);
            break;
        }
    }
    fclose(f);
    return rss;
#else
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_0(Libc_GetProcessMemoryRSS, KLong)

#ifndef KOALA_WINDOWS
KInt impl_Libc_Exec(const KStringPtr& command, KNativePointer stdout_buf,
    KInt stdout_buf_size, KInt* stdout_written)
{
    if (stdout_written) stdout_written[0] = 0;
    std::string cmd = kStringPtrToString(command);
    FILE* pipe = popen(cmd.c_str(), "r");
    if (!pipe) return -1;
    int total = 0;
    char tmp[4096];
    while (size_t n = fread(tmp, 1, sizeof(tmp), pipe)) {
        int toCopy = std::min(static_cast<int>(n), stdout_buf_size - total);
        if (toCopy > 0) {
            memcpy((uint8_t*)stdout_buf + total, tmp, toCopy);
            total += toCopy;
        }
    }
    if (stdout_written) stdout_written[0] = total;
    int status = pclose(pipe);
    return WEXITSTATUS(status);
}
KOALA_INTEROP_4(Libc_Exec, KInt, KStringPtr, KNativePointer, KInt, KInt*)
#else
KInt impl_Libc_Exec(const KStringPtr& command, KNativePointer stdout_buf,
    KInt stdout_buf_size, KInt* stdout_written)
{
    if (stdout_written) stdout_written[0] = 0;
    return -1; // Not supported on Windows
}
KOALA_INTEROP_4(Libc_Exec, KInt, KStringPtr, KNativePointer, KInt, KInt*)
#endif

KInt impl_Libc_Spawn(const KStringPtr& command)
{
    std::string cmd = kStringPtrToString(command);
#ifdef KOALA_IOS
    // system() is unavailable on iOS, use posix_spawn with /bin/sh -c
    pid_t pid;
    const char* argv[] = { "/bin/sh", "-c", cmd.c_str(), nullptr };
    int ret = posix_spawn(&pid, "/bin/sh", nullptr, nullptr, (char* const*)argv, nullptr);
    if (ret != 0) {
        return -1;
    }
    int status;
    waitpid(pid, &status, 0);
    return WEXITSTATUS(status);
#else
    return system(cmd.c_str());
#endif
}
KOALA_INTEROP_1(Libc_Spawn, KInt, KStringPtr)

#ifndef KOALA_WINDOWS
#include <unordered_map>
#include <sys/wait.h>
#include <fcntl.h>
#include <mutex>
#if defined(KOALA_LINUX) || defined(KOALA_OHOS)
#include <sys/prctl.h>
#endif
#include <signal.h>

static std::mutex g_pipe_mutex;
static std::unordered_map<int, pid_t> g_pipe_children;

KInt impl_Libc_PipeExec(const KStringPtr& command) {
    int pipefd[2];
    if (pipe(pipefd) == -1) return -1;

    pid_t pid = fork();
    if (pid == -1) {
        close(pipefd[0]);
        close(pipefd[1]);
        return -1;
    }

    if (pid == 0) {
        setpgid(0, 0);
        close(pipefd[0]);
        dup2(pipefd[1], STDOUT_FILENO);
        close(pipefd[1]);
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull != -1) {
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        execl("/bin/sh", "sh", "-c", command.c_str(), nullptr);
        _exit(127);
    }

    close(pipefd[1]);
    setpgid(pid, pid); // Also set from parent to avoid race
    {
        std::lock_guard<std::mutex> lock(g_pipe_mutex);
        g_pipe_children[pipefd[0]] = pid;
    }
    return pipefd[0];
}
KOALA_INTEROP_1(Libc_PipeExec, KInt, KStringPtr)

// fork/exec a command as a child process (non-blocking), returning the child pid.
// Unlike pipeExec this does NOT setpgid (keeps the child in our process group)
// and — on Linux/OHOS — arms PR_SET_PDEATHSIG so the child is SIGTERM'd when the
// parent exits. macOS has no prctl, so there the child is not reaped by the
// kernel and outlives a crashed parent.
KInt impl_Libc_ForkExec(const KStringPtr& command) {
    std::string cmd = kStringPtrToString(command);
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
#if defined(KOALA_LINUX) || defined(KOALA_OHOS)
        prctl(PR_SET_PDEATHSIG, SIGTERM);
#endif
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull != -1) {
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        // `exec` replaces the shell with the command so the returned pid IS the
        // child (not a grandchild behind /bin/sh). That way PR_SET_PDEATHSIG
        // actually lands on the child and kill(pid) kills the child, not a dead
        // shell wrapper — otherwise chromium outlives a crashed/killed parent.
        std::string shellCmd = "exec " + cmd;
        execl("/bin/sh", "sh", "-c", shellCmd.c_str(), static_cast<char*>(nullptr));
        _exit(127);
    }
    return pid;
}
KOALA_INTEROP_1(Libc_ForkExec, KInt, KStringPtr)

KInt impl_Libc_PipeClose(KInt fd) {
    if (fd < 0) return -1;
    close(fd);
    pid_t pid = -1;
    {
        std::lock_guard<std::mutex> lock(g_pipe_mutex);
        auto it = g_pipe_children.find(fd);
        if (it != g_pipe_children.end()) {
            pid = it->second;
            g_pipe_children.erase(it);
        }
    }
    if (pid > 0) {
        killpg(pid, SIGTERM);
        int status;
        for (int i = 0; i < 10; i++) {
            if (waitpid(pid, &status, WNOHANG) == pid) {
                return 0;
            }
            usleep(100000);
        }
        killpg(pid, SIGKILL);
        waitpid(pid, nullptr, 0);
    }
    return 0;
}
// DIRECT: synchronous blocking call (close + waitpid), safe to call without VM thread marshaling
KOALA_INTEROP_DIRECT_1(Libc_PipeClose, KInt, KInt)

KInt impl_Libc_SetNonBlocking(KInt fd) {
    if (fd < 0) return -1;
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags == -1) return -1;
    return fcntl(fd, F_SETFL, flags | O_NONBLOCK);
}
KOALA_INTEROP_DIRECT_1(Libc_SetNonBlocking, KInt, KInt)

KLong impl_Libc_ReadFd(KInt fd, KNativePointer buf, KLong count) {
    if (fd < 0 || !buf || count <= 0) return -1;
    ssize_t n = read(fd, reinterpret_cast<void*>(buf), static_cast<size_t>(count));
    return static_cast<KLong>(n);
}
KOALA_INTEROP_DIRECT_3(Libc_ReadFd, KLong, KInt, KNativePointer, KLong)
#else
KInt impl_Libc_PipeExec(const KStringPtr& command) { return -1; }
KOALA_INTEROP_1(Libc_PipeExec, KInt, KStringPtr)
KInt impl_Libc_PipeClose(KInt fd) { return -1; }
KOALA_INTEROP_DIRECT_1(Libc_PipeClose, KInt, KInt)
#endif

static const char base64_table[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

KStringPtr impl_Libc_Base64Encode(KNativePointer data, KInt length)
{
    auto* src = static_cast<const uint8_t*>(data);
    if (!src || length <= 0) {
        return KStringPtr("", 0, true);
    }

    int outputLength = 4 * ((length + 2) / 3);
    std::string result;
    result.reserve(outputLength);

    for (int i = 0; i < length; i += 3) {
        uint32_t octet_a = src[i];
        uint32_t octet_b = (i + 1 < length) ? src[i + 1] : 0;
        uint32_t octet_c = (i + 2 < length) ? src[i + 2] : 0;

        uint32_t triple = (octet_a << 16) | (octet_b << 8) | octet_c;

        result += base64_table[(triple >> 18) & 0x3F];
        result += base64_table[(triple >> 12) & 0x3F];
        result += (i + 1 < length) ? base64_table[(triple >> 6) & 0x3F] : '=';
        result += (i + 2 < length) ? base64_table[triple & 0x3F] : '=';
    }

    return KStringPtr(result.c_str(), result.length(), true);
}
KOALA_INTEROP_2(Libc_Base64Encode, KStringPtr, KNativePointer, KInt)

static int base64_decode_char(char c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}

KInt impl_Libc_Base64Decode(const KStringPtr& base64, KNativePointer out_buf, KInt buf_size)
{
    std::string str = kStringPtrToString(base64);
    int len = static_cast<int>(str.length());

    // Skip leading whitespace and compute cleaned length
    int cleaned = 0;
    for (int i = 0; i < len; i++) {
        char c = str[i];
        if (c != ' ' && c != '\t' && c != '\n' && c != '\r') {
            cleaned++;
        }
    }
    if (cleaned == 0 || cleaned % 4 != 0) return -1;

    // Calculate output length
    int padding = 0;
    if (str[len - 1] == '=') padding++;
    if (len >= 2 && str[len - 2] == '=') padding++;
    int outputLen = (cleaned * 3) / 4 - padding;

    if (!out_buf || outputLen <= 0 || outputLen > buf_size) return -1;

    auto* dst = static_cast<uint8_t*>(out_buf);
    int outIdx = 0;
    uint32_t buf = 0;
    int bits = 0;

    for (int i = 0; i < len && outIdx < outputLen; i++) {
        char c = str[i];
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r') continue;
        if (c == '=') break;
        int val = base64_decode_char(c);
        if (val < 0) return -1;
        buf = (buf << 6) | val;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            dst[outIdx++] = (buf >> bits) & 0xFF;
        }
    }

    return outIdx;
}
KOALA_INTEROP_3(Libc_Base64Decode, KInt, KStringPtr, KNativePointer, KInt)

#ifndef KOALA_WINDOWS
KStringPtr impl_Libc_Mktemp(const KStringPtr& templateStr) {
    std::string tmpl = kStringPtrToString(templateStr);
    // mkstemp modifies tmpl in-place and returns fd
    int fd = mkstemp(&tmpl[0]);
    if (fd < 0) {
        return KStringPtr("");
    }
    close(fd); // We just need the path, not the fd
    return KStringPtr(tmpl.c_str(), tmpl.length(), true);
}
KOALA_INTEROP_1(Libc_Mktemp, KStringPtr, KStringPtr)
#else
KStringPtr impl_Libc_Mktemp(const KStringPtr& templateStr) {
    // Windows: not supported
    return KStringPtr("");
}
KOALA_INTEROP_1(Libc_Mktemp, KStringPtr, KStringPtr)
#endif

// Runtime gate: dlopen-family functions are only available when the
// KOALA_DLOPEN_ENABLED environment variable is set to "1". Without it
// all operations return error/null — prevents arbitrary native code
// execution in sandboxed contexts like the playground.
static bool dlopen_allowed() {
    const char* val = getenv("KOALA_DLOPEN_ENABLED");
    return val && val[0] == '1' && val[1] == '\0';
}

#ifndef KOALA_WINDOWS
// dlopen: Open a shared library. Returns handle (pointer) or nullptr on error.
// Gated by KOALA_DLOPEN_ENABLED=1 environment variable.
KNativePointer impl_Libc_Dlopen(const KStringPtr& filename, KInt flags) {
    if (!dlopen_allowed()) return nullptr;
    std::string name = kStringPtrToString(filename);
    return dlopen(name.c_str(), flags);
}
KOALA_INTEROP_2(Libc_Dlopen, KNativePointer, KStringPtr, KInt)

// dlsym: Look up a symbol in a shared library handle. Returns pointer or nullptr.
// Gated by KOALA_DLOPEN_ENABLED=1 environment variable.
KNativePointer impl_Libc_Dlsym(KNativePointer handle, const KStringPtr& symbol) {
    if (!dlopen_allowed()) return nullptr;
    std::string sym = kStringPtrToString(symbol);
    return dlsym(handle, sym.c_str());
}
KOALA_INTEROP_2(Libc_Dlsym, KNativePointer, KNativePointer, KStringPtr)

// dlclose: Close a shared library handle. Returns 0 on success, non-zero on error.
// Gated by KOALA_DLOPEN_ENABLED=1 environment variable.
KInt impl_Libc_Dlclose(KNativePointer handle) {
    if (!dlopen_allowed()) return -1;
    if (!handle) return -1;
    return dlclose(handle);
}
KOALA_INTEROP_DIRECT_1(Libc_Dlclose, KInt, KNativePointer)

// dlerror: Return a human-readable string describing the most recent dlopen/dlsym/dlclose error.
// Returns empty string if no error has occurred since last dlerror call.
KStringPtr impl_Libc_Dlerror() {
    if (!dlopen_allowed()) return KStringPtr("dlopen is not enabled: set KOALA_DLOPEN_ENABLED=1");
    const char* err = dlerror();
    if (err == nullptr) return KStringPtr("");
    return KStringPtr(err, strlen(err), true);
}
KOALA_INTEROP_0(Libc_Dlerror, KStringPtr)
#else
#include <windows.h>

// dlopen: Open a shared library via LoadLibrary.
// Gated by KOALA_DLOPEN_ENABLED=1 environment variable.
KNativePointer impl_Libc_Dlopen(const KStringPtr& filename, KInt flags) {
    if (!dlopen_allowed()) return nullptr;
    (void)flags;
    std::string name = kStringPtrToString(filename);
    HMODULE mod = LoadLibraryA(name.c_str());
    return reinterpret_cast<KNativePointer>(mod);
}
KOALA_INTEROP_2(Libc_Dlopen, KNativePointer, KStringPtr, KInt)

// dlsym: Look up a symbol in a loaded module. Returns pointer or nullptr.
// Gated by KOALA_DLOPEN_ENABLED=1 environment variable.
KNativePointer impl_Libc_Dlsym(KNativePointer handle, const KStringPtr& symbol) {
    if (!dlopen_allowed()) return nullptr;
    std::string sym = kStringPtrToString(symbol);
    FARPROC proc = GetProcAddress(reinterpret_cast<HMODULE>(handle), sym.c_str());
    return reinterpret_cast<KNativePointer>(proc);
}
KOALA_INTEROP_2(Libc_Dlsym, KNativePointer, KNativePointer, KStringPtr)

// dlclose: Close a loaded module. Returns 0 on success, non-zero on error.
// Gated by KOALA_DLOPEN_ENABLED=1 environment variable.
KInt impl_Libc_Dlclose(KNativePointer handle) {
    if (!dlopen_allowed()) return -1;
    if (!handle) return -1;
    BOOL ok = FreeLibrary(reinterpret_cast<HMODULE>(handle));
    return ok ? 0 : -1;
}
KOALA_INTEROP_DIRECT_1(Libc_Dlclose, KInt, KNativePointer)

// dlerror: Return a human-readable string describing the most recent LoadLibrary/GetProcAddress/FreeLibrary error.
// Returns empty string if no error has occurred since last call.
KStringPtr impl_Libc_Dlerror() {
    DWORD error = GetLastError();
    if (error == 0) return KStringPtr("");
    LPSTR messageBuffer = nullptr;
    DWORD size = FormatMessageA(
        FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
        nullptr, error, MAKELANGID(LANG_NEUTRAL, SUBLANG_DEFAULT),
        reinterpret_cast<LPSTR>(&messageBuffer), 0, nullptr);
    if (size == 0) {
        // Fallback: format error code as hex
        char buf[32];
        int len = snprintf(buf, sizeof(buf), "LoadLibrary error %lu", error);
        return KStringPtr(buf, len < (int)sizeof(buf) ? len : (int)sizeof(buf) - 1, true);
    }
    // Strip trailing newline/carriage return (FormatMessageA includes them)
    while (size > 0 && (messageBuffer[size - 1] == '\n' || messageBuffer[size - 1] == '\r')) {
        size--;
    }
    KStringPtr result(messageBuffer, size, true);
    LocalFree(messageBuffer);
    return result;
}
KOALA_INTEROP_0(Libc_Dlerror, KStringPtr)
#endif

// callStringArrayFn: Call a native function pointer with (argc, argv) convention.
// The function pointer is obtained from dlsym/GetProcAddress.
// The native function must have the signature: const char* fn(int argc, const char* argv[]);
// Returns the function's result, or empty string if fn is null or returned null
// (the ETS layer converts empty to undefined for callLibraryFunction).
// Gated by KOALA_DLOPEN_ENABLED=1 environment variable.
KStringPtr impl_Libc_CallStringArrayFn(KNativePointer fn, KStringList args) {
    if (!dlopen_allowed() || !fn || !args.strings) return KStringPtr("");

    auto& vec = *args.strings;
    KInt argc = static_cast<KInt>(vec.size());
    std::vector<const char*> argv(static_cast<size_t>(argc));

    for (KInt i = 0; i < argc; i++) {
        argv[static_cast<size_t>(i)] = vec[static_cast<size_t>(i)].c_str();
    }

    using Fn = const char* (*)(int, const char**);
    auto func = reinterpret_cast<Fn>(fn);
    const char* result = func(static_cast<int>(argc), argv.data());
    if (!result) return KStringPtr("");
    return KStringPtr(result, strlen(result), true);
}
KOALA_INTEROP_2(Libc_CallStringArrayFn, KStringPtr, KNativePointer, KStringList)
