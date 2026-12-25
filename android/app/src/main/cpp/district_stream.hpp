#pragma once

#include "district_pack.hpp"
#include <algorithm>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <system_error>
#include <thread>
#include <utility>

namespace district {

struct Detail {
    uint32_t id;
    std::vector<uint8_t> bytes; // Empty after a bad read. Keep drawing the overview.
};

// One decoder per active map. Only indices cross the lock while reading and
// inflating. Each new view replaces the demand from the previous frame.
template<class Source>
class Stream {
    const Source& source;
    std::mutex mutex;
    std::condition_variable changed;
    std::thread worker;
    bool stop = false;
    bool engaged = false, disabled = false; // Render thread only.
    std::deque<uint32_t> jobs;
    std::deque<Detail> ready;
    std::vector<uint8_t> wanted;
    uint32_t loading = UINT32_MAX;
    size_t staged = 0;

    bool canRead() const {
        if (jobs.empty() || ready.size() >= 6) return false;
        return ready.empty() || staged + source.entries[jobs.front()].detailSize() <= 3*MiB;
    }

    void run() {
        std::unique_lock<std::mutex> lock(mutex);
        while (true) {
            changed.wait(lock, [this] { return stop || canRead(); });
            if (stop) return;
            loading = jobs.front();
            jobs.pop_front();
            Detail next{loading, {}};
            lock.unlock();
            if (!source.read(next.id, next.bytes)) std::vector<uint8_t>().swap(next.bytes);
            lock.lock();
            if (wanted[loading] && !stop) {
                staged += next.bytes.size();
                ready.push_back(std::move(next));
            }
            loading = UINT32_MAX;
        }
    }

public:
    explicit Stream(const Source& input) : source(input), wanted(input.entries.size()) {}
    Stream(const Stream&) = delete;
    Stream& operator=(const Stream&) = delete;

    ~Stream() {
        if (!worker.joinable()) return;
        {
            std::lock_guard<std::mutex> lock(mutex);
            stop = true;
        }
        changed.notify_one();
        worker.join();
    }

    bool available() const { return !disabled; }

    // Called only on the renderer. Never wait here for disk or decompression.
    std::vector<Detail> request(const std::vector<uint32_t>& missing) {
        if (disabled || (missing.empty() && !engaged)) return {};
        engaged = !missing.empty();
        if (!worker.joinable()) {
            try {
                worker = std::thread(&Stream::run, this);
            } catch (const std::system_error&) {
                // Thread creation can fail under system resource pressure.
                // The overview remains complete without a decoder.
                disabled = true;
                return {};
            }
        }
        std::vector<Detail> uploads;
        size_t bytes = 0;
        {
            std::lock_guard<std::mutex> lock(mutex);
            std::fill(wanted.begin(), wanted.end(), 0);
            for (auto id : missing) wanted[id] = 1;
            for (auto it = ready.begin(); it != ready.end();) {
                const bool keep = wanted[it->id];
                wanted[it->id] = 0;
                if (keep && bytes && bytes + it->bytes.size() > 2*MiB) {
                    ++it;
                    continue;
                }
                staged -= it->bytes.size();
                if (keep) {
                    bytes += it->bytes.size();
                    uploads.push_back(std::move(*it));
                }
                it = ready.erase(it);
            }
            jobs.clear();
            for (auto id : missing) if (wanted[id] && id != loading) jobs.push_back(id);
        }
        if (engaged) changed.notify_one();
        return uploads;
    }
};
} // namespace district
