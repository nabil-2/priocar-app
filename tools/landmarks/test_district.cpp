// Host checks for the same index, decoder and worker as the Android map.
// Run with the path to the packaged region directory.
#include "../../android/app/src/main/cpp/district_stream.hpp"
#include "../../android/app/src/main/cpp/tour_pack.hpp"
#include <cassert>
#include <chrono>
#include <cstdio>
#include <fstream>
#include <string>

using namespace district;
using namespace std::chrono_literals;

namespace {
struct Fake {
    std::vector<Entry> entries = std::vector<Entry>(12);
    mutable std::mutex mutex;
    mutable std::condition_variable signal;
    mutable std::vector<uint32_t> reads;
    mutable bool release = false;

    bool read(uint32_t id, std::vector<uint8_t>& bytes) const {
        std::unique_lock<std::mutex> lock(mutex);
        reads.push_back(id);
        signal.notify_all();
        if (!id) assert(signal.wait_for(lock, 10s, [this] { return release; }));
        if (id == 2) return false;
        bytes.assign(1, uint8_t(id));
        return true;
    }

    void wait(size_t n) {
        std::unique_lock<std::mutex> lock(mutex);
        assert(signal.wait_for(lock, 10s, [this,n] { return reads.size() >= n; }));
    }
};

void testPanning() {
    Fake source;
    Stream<Fake> stream(source);
    assert(stream.request({0, 1}).empty());
    source.wait(1);
    // Pause in an actual read, move to another view and discard the result.
    assert(stream.request({4, 2, 7}).empty());
    {
        std::lock_guard<std::mutex> lock(source.mutex);
        source.release = true;
        source.signal.notify_all();
    }
    source.wait(4);
    std::vector<uint32_t> missing = {4, 2, 7};
    const auto timeout = std::chrono::steady_clock::now() + 10s;
    while (!missing.empty()) {
        auto done = stream.request(missing);
        for (auto& image : done) {
            assert(image.id == missing.front());
            if (image.id == 2) assert(image.bytes.empty());
            else assert(image.bytes == std::vector<uint8_t>{uint8_t(image.id)});
            missing.erase(missing.begin());
        }
        assert(std::chrono::steady_clock::now() < timeout);
        if (!missing.empty()) std::this_thread::sleep_for(1ms);
    }
    assert(stream.request({}).empty());
    {
        std::lock_guard<std::mutex> lock(source.mutex);
        assert((source.reads == std::vector<uint32_t>{0, 4, 2, 7}));
    }
    // Cancel a full queue with no consumer left. The destructor must join.
    stream.request({0, 1, 2, 3, 4, 5, 6, 7, 8, 9});
    source.wait(10);
}

void testTourIndex() {
    // The style cannot mask either set of buildings unless the renderer
    // has a usable original tour. Test the same preflight used on Android.
    uint32_t header[] = {1, 100};
    std::vector<uint8_t> data(100);
    std::memcpy(data.data(), "PRIOHH01", 8);
    std::memcpy(data.data() + 8, header, sizeof(header));
    std::vector<tour::Entry> entries;
    auto valid = [&](tour::Entry e) {
        std::memcpy(data.data() + 16, &e, sizeof(e));
        return tour::index(data.data(), data.size(), entries);
    };
    tour::Entry block{10, 53.55, 10, 12, 30, 0, 3, 3, 3, 64};
    assert(valid(block) && entries.size() == 1 && entries[0].offset == 64);
    assert(!tour::index(nullptr, data.size(), entries));
    assert(!tour::index(data.data(), 8, entries));
    assert(!tour::index(data.data(), 99, entries));
    auto broken = block;
    broken.offset = 16;
    assert(!valid(broken));
    broken = block;
    broken.vertices = 65536;
    assert(!valid(broken));
    broken = block;
    broken.total = 6;
    assert(!valid(broken));
    broken = block;
    broken.coarse = 2;
    assert(!valid(broken));
    broken = block;
    broken.lat = NAN;
    assert(!valid(broken));
    data[8] = 2;
    assert(!valid(block));
    data[8] = 1;
    data[0] = 0;
    assert(!valid(block));
}

void testIndexFormats() {
    // Both narrow and wide indices can follow an odd vertex count.
    for (uint32_t vertices : {3u, 65537u}) {
        Entry entry{};
        entry.walls = vertices;
        entry.triangles = 3;
        std::vector<uint8_t> raw(entry.detailSize(), 0), encoded, decoded;
        auto encode = [&](uint32_t last) {
            std::memcpy(raw.data() + vertices*10 + (entry.wide() ? 8 : 4),
                        &last, entry.wide() ? 4 : 2);
            uLongf size = compressBound(raw.size());
            encoded.resize(size);
            assert(compress(encoded.data(), &size, raw.data(), raw.size()) == Z_OK);
            entry.length = size;
            encoded.resize(size);
        };
        encode(vertices - 1);
        assert(decode(entry, encoded, decoded) && decoded == raw);
        encoded.push_back(1);
        entry.length++;
        assert(!decode(entry, encoded, decoded)); // Trailing bytes after the zlib stream.
        encode(vertices);
        assert(!decode(entry, encoded, decoded)); // Valid stream, invalid GPU index.
    }
}

void testFiles(const std::string& root, uint32_t expected) {
    std::ifstream file(root + "/blocks.pc3", std::ios::binary | std::ios::ate);
    assert(file && file.tellg() > 0 && file.tellg() <= std::streamoff(maxIndex));
    std::vector<uint8_t> data(file.tellg());
    file.seekg(0);
    assert(file.read(reinterpret_cast<char*>(data.data()), data.size()));
    std::vector<Entry> entries;
    std::vector<uint32_t> sizes, pages;
    const auto accepted = [&] {
        return district::index(data.data(), data.size(), entries, sizes, pages, expected);
    };
    assert(!district::index(nullptr, 0, entries, sizes, pages, expected));
    assert(!district::index(data.data(), data.size() - 1, entries, sizes, pages, expected));
    assert(accepted());
    // Tampered magic, counts, overview index, shard offsets and memory sizes.
    data[0] ^= 0x20;
    assert(!accepted());
    data[0] ^= 0x20;
    assert(accepted());
    auto first = entries[0];
    for (auto member : {&Entry::offset, &Entry::points, &Entry::vertices, &Entry::indices,
                        &Entry::walls, &Entry::triangles, &Entry::panels, &Entry::start,
                        &Entry::length, &Entry::shard}) {
        auto bad = first;
        bad.*member = UINT32_MAX;
        std::memcpy(data.data() + sizeof(Header), &bad, sizeof(bad));
        assert(!accepted());
    }
    std::memcpy(data.data() + sizeof(Header), &first, sizeof(first));
    assert(accepted());
    assert(first.offset == sizeof(Shard));
    auto skipped = first;
    skipped.offset += maxShard;
    std::memcpy(data.data() + sizeof(Header), &skipped, sizeof(skipped));
    assert(!accepted());
    std::memcpy(data.data() + sizeof(Header), &first, sizeof(first));
    assert(accepted());
    std::vector<std::ifstream> overview(pages.size());
    for (uint32_t i = 0; i < pages.size(); ++i) {
        char name[50];
        std::snprintf(name, sizeof(name), "/overview-%02u.pc3", i);
        auto& fd = overview[i];
        fd.open(root + name, std::ios::binary | std::ios::ate);
        assert(fd && fd.tellg() == pages[i]);
        fd.seekg(0);
        Shard h;
        assert(fd.read(reinterpret_cast<char*>(&h), sizeof(h)));
        assert(validPage(h, i) && !validPage(h, i + 1) && !valid(h, i));
    }
    std::vector<std::ifstream> files(sizes.size());
    for (uint32_t i = 0; i < sizes.size(); ++i) {
        char name[50];
        std::snprintf(name, sizeof(name), "/detail-%02u.pc3", i);
        auto& fd = files[i];
        fd.open(root + name, std::ios::binary | std::ios::ate);
        assert(fd && fd.tellg() == sizes[i]);
        fd.seekg(0);
        Shard h;
        assert(fd.read(reinterpret_cast<char*>(&h), sizeof(h)));
        assert(valid(h, i) && !valid(h, i + 1));
    }
    uint64_t bytes = 0;
    uint32_t peak = 0;
    for (const auto& entry : entries) {
        auto& page = overview.at(entry.page());
        assert(page.tellg() == entry.inPage());
        std::vector<uint8_t> coarse(entry.overviewSize());
        assert(page.read(reinterpret_cast<char*>(coarse.data()), coarse.size()));
        auto* indices = coarse.data() + (entry.vertices + entry.points)*10;
        assert(validIndices<uint16_t>(indices, entry.indices, entry.vertices));
        auto& fd = files[entry.shard];
        assert(fd.tellg() == entry.start);
        std::vector<uint8_t> input(entry.length), detail;
        assert(fd.read(reinterpret_cast<char*>(input.data()), input.size()));
        assert(decode(entry, input, detail));
        bytes += detail.size();
        peak = std::max(peak, uint32_t(detail.size()));
        if (&entry == entries.data()) {
            input.back() ^= 1;
            assert(!decode(entry, input, detail));
            input.pop_back();
            assert(!decode(entry, input, detail));
        }
    }
    std::printf("Passed %u buildings, %zu blocks, %zu pages, %zu shards, %llu bytes decoded, peak %u bytes\n",
                expected, entries.size(), pages.size(), sizes.size(),
                static_cast<unsigned long long>(bytes), peak);
}
} // namespace

int main(int argc, char** argv) {
    assert(argc == 2 || argc == 3);
    testPanning();
    testTourIndex();
    testIndexFormats();
    testFiles(argv[1], argc == 3 ? std::stoul(argv[2]) : 250000);
}
