// Directory written by tools/landmarks/export.py. All supported Android
// ABIs use IEEE754 and little-endian order.
#pragma once

#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

namespace tour {
struct Entry {
    double lon, lat;
    float east, north, height, bottom;
    uint32_t vertices, coarse, total, offset;
};
static_assert(sizeof(Entry) == 48);

inline bool index(const uint8_t* data, int64_t length, std::vector<Entry>& entries) {
    if (!data || length < 16 || std::memcmp(data, "PRIOHH01", 8)) return false;
    uint32_t count, bytes;
    std::memcpy(&count, data + 8, 4);
    std::memcpy(&bytes, data + 12, 4);
    if (bytes != length || !count || count > 4096) return false;
    uint64_t next = 16 + count * sizeof(Entry);
    if (next > bytes) return false;
    entries.resize(count);
    std::memcpy(entries.data(), data + 16, count * sizeof(Entry));
    for (const auto& e : entries) {
        if (e.offset != next || !e.vertices || e.vertices > 65535 ||
            !e.total || e.coarse > e.total || e.total > 2000000 ||
            e.coarse % 3 || e.total % 3 || !(std::abs(e.lon) <= 180) ||
            !(std::abs(e.lat) <= 85.06) || !std::isfinite(e.east) ||
            !std::isfinite(e.north) || !std::isfinite(e.height) ||
            !std::isfinite(e.bottom)) return false;
        next += e.vertices * 10ULL + e.total * 2ULL;
        if (next > bytes) return false;
    }
    return next == bytes;
}
} // namespace tour
