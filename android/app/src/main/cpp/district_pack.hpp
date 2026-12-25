#pragma once

// On-disk contract with tools/landmarks/region/pack.py. Android ABIs are
// little endian. Read via memcpy, as APK entries need not be double aligned.
#include <cstdint>
#include <cstring>
#include <vector>
#include <zlib.h>

namespace district {

constexpr uint32_t MiB = 1024 * 1024;
constexpr uint32_t buildings = 250000;
constexpr uint32_t maxBlocks = 32768;
constexpr uint32_t maxPages = 8;
constexpr uint32_t maxShard = 32 * MiB;
constexpr uint32_t maxBlock = 4 * MiB;

struct Header {
    char signature[8];
    uint32_t blocks, length, shards, buildings;
};

struct Entry {
    double lon, lat;
    float east, north, height, bottom;
    uint32_t buildings, offset, vertices, indices, points;
    uint32_t walls, triangles, panels; // vertex, index and instance counts
    uint32_t shard, start, length, rank;

    bool wide() const { return walls > 65535; }
    // The logical offset names an uncompressed page and an offset in it.
    uint32_t page() const { return offset / maxShard; }
    uint32_t inPage() const { return offset % maxShard; }
    uint64_t overviewSize() const { return (vertices + uint64_t(points))*10 + indices*2ULL; }
    uint64_t detailSize() const {
        return walls*10ULL + triangles*(wide() ? 4ULL : 2ULL) + panels*16ULL;
    }
};

struct Shard {
    char signature[8];
    uint32_t index, reserved;
};

static_assert(sizeof(Header) == 24 && sizeof(Entry) == 80 && sizeof(Shard) == 16);
constexpr size_t maxIndex = sizeof(Header) + maxBlocks*sizeof(Entry);

inline bool valid(const Shard& part, uint32_t index) {
    return !std::memcmp(part.signature, "PRIOHD01", 8) &&
        part.index == index && !part.reserved;
}

inline bool validPage(const Shard& part, uint32_t index) {
    return !std::memcmp(part.signature, "PRIOHO01", 8) &&
        part.index == index && !part.reserved;
}

inline bool index(const uint8_t* data, size_t length, std::vector<Entry>& entries,
                  std::vector<uint32_t>& sizes, std::vector<uint32_t>& pages,
                  uint32_t expected = buildings) {
    if (!data || length < sizeof(Header) || length > maxIndex) return false;
    Header header;
    std::memcpy(&header, data, sizeof(header));
    if (std::memcmp(header.signature, "PRIOHN02", 8) || header.length != length ||
        header.buildings != expected || !header.blocks || header.blocks > maxBlocks ||
        !header.shards || header.shards > 64) return false;
    if (sizeof(header) + header.blocks*sizeof(Entry) != length) return false;
    entries.resize(header.blocks);
    std::memcpy(entries.data(), data + sizeof(header), length - sizeof(header));
    sizes.assign(header.shards, sizeof(Shard));
    pages.assign(1, sizeof(Shard));
    uint32_t total = 0;
    for (const Entry& e : entries) {
        if (!(9.6 < e.lon && e.lon < 10.4 && 53.38 < e.lat && e.lat < 53.8 &&
              0 < e.east && e.east < 328 && 0 < e.north && e.north < 328 &&
              0 <= e.bottom && e.bottom < e.height && e.height < 300) ||
            !e.buildings || e.buildings > 1024 || !e.rank || e.rank > buildings ||
            e.vertices < 3 || e.vertices > 65535 ||
            !e.indices || e.indices % 3 || e.overviewSize() > maxShard - sizeof(Shard) ||
            e.walls < 3 || !e.triangles || e.triangles % 3 || e.detailSize() > maxBlock ||
            e.shard >= sizes.size() || e.start != sizes[e.shard] ||
            !e.length || e.length > maxBlock + 65536 || e.length > maxShard - e.start)
            return false;
        // Pages are tightly packed except where a whole mesh would not fit.
        // Validate the full directory before any asset can mask the base map.
        if (e.overviewSize() > maxShard - pages.back()) {
            if (pages.size() == maxPages) return false;
            pages.push_back(sizeof(Shard));
        }
        if (e.page() != pages.size() - 1 || e.inPage() != pages.back()) return false;
        pages.back() += e.overviewSize();
        sizes[e.shard] += e.length;
        total += e.buildings;
    }
    for (uint32_t size : sizes) if (size == sizeof(Shard)) return false;
    return total == expected;
}

template <class T>
inline bool validIndices(const uint8_t* src, uint32_t count, uint32_t vertices) {
    for (uint32_t i = 0; i < count; ++i) {
        T id;
        std::memcpy(&id, src + i*sizeof(T), sizeof(T));
        if (id >= vertices) return false;
    }
    return true;
}

inline bool decode(const Entry& e, const std::vector<uint8_t>& input,
                   std::vector<uint8_t>& output) {
    if (e.length != input.size() || e.detailSize() > maxBlock) return false;
    output.resize(e.detailSize());
    z_stream stream{};
    stream.next_in = const_cast<Bytef*>(input.data());
    stream.avail_in = input.size();
    stream.next_out = output.data();
    stream.avail_out = output.size();
    if (inflateInit(&stream) != Z_OK) return false;
    const int result = inflate(&stream, Z_FINISH);
    const bool complete = result == Z_STREAM_END && !stream.avail_in && !stream.avail_out;
    inflateEnd(&stream);
    if (!complete) return false;
    const auto* indices = output.data() + e.walls*10;
    return e.wide() ? validIndices<uint32_t>(indices, e.triangles, e.walls)
                    : validIndices<uint16_t>(indices, e.triangles, e.walls);
}

} // namespace district
