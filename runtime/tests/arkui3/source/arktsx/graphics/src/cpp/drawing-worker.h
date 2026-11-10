/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#pragma once

#ifdef KOALA_ANI
#include <thread>
#include <mutex>
#include <condition_variable>
#include <queue>
#include <memory>

template <class T> class DrawJobWorker;

class DrawingWorker {
private:
    std::thread workerThread;
    std::mutex queueMutex;
    std::condition_variable cv;
    std::queue<DrawJobWorker<KVMDeferred>*> jobQueue;
    bool stopping = false;
    void run();
public:
    DrawingWorker();
    ~DrawingWorker();
    void submit(DrawJobWorker<KVMDeferred>* job);
    static DrawingWorker& get();
};

template <>
class DrawJobWorker<KVMDeferred> {
    KVMDeferred deferred;
public:
    DrawJobWorker(KVMDeferred deferred) : deferred(deferred) {}
    static const bool lock = true;
    void OnOK() { deferred.resolve(&deferred, nullptr, 0); }
    void Queue() { DrawingWorker::get().submit(this); }
    virtual void Execute() = 0;
    virtual ~DrawJobWorker() = default;
};

template <>
class DrawJobWorker<int> {
public:
    DrawJobWorker(int dummy) {}
    static const bool lock = false;
    void OnOK() {}
    void Queue() {}
    virtual void Execute() = 0;
    virtual ~DrawJobWorker() = default;
};

inline void DrawingWorker::run() {
    while (true) {
        DrawJobWorker<KVMDeferred>* job = nullptr;
        {
            std::unique_lock<std::mutex> lock(queueMutex);
            cv.wait(lock, [this]() { return !jobQueue.empty() || stopping; });
            if (stopping && jobQueue.empty()) break;
            job = jobQueue.front();
            jobQueue.pop();
        }
        job->Execute();
        job->OnOK();
        delete job;
    }
}

inline DrawingWorker::DrawingWorker() { workerThread = std::thread(&DrawingWorker::run, this); }
inline DrawingWorker::~DrawingWorker() {
    { std::lock_guard<std::mutex> lock(queueMutex); stopping = true; }
    cv.notify_all();
    if (workerThread.joinable()) workerThread.join();
}
inline void DrawingWorker::submit(DrawJobWorker<KVMDeferred>* job) {
    std::lock_guard<std::mutex> lock(queueMutex);
    jobQueue.push(job);
    cv.notify_one();
}
inline DrawingWorker& DrawingWorker::get() {
    static DrawingWorker instance;
    return instance;
}
#endif // KOALA_ANI
