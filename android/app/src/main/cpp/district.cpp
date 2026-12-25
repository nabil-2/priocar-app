// On-demand Hamburg survey. The catalogue and immutable overview are shared
// by the phone, radio and projected views. GL resources belong to one view.
#include "district.hpp"
#include "district_stream.hpp"
#include "district_visibility.hpp"
#include <android/asset_manager_jni.h>
#include <android/log.h>
#include <cerrno>
#include <cstdio>
#include <sys/mman.h>
#include <unistd.h>

namespace district {
namespace {
struct File {
    int fd = -1;
    off64_t begin = 0, size = 0;
    File() = default;
    File(const File&) = delete;
    File& operator=(const File&) = delete;
    ~File() { if (fd >= 0) close(fd); }

    bool open(AAssetManager* manager, const char* name) {
        AAsset* asset = AAssetManager_open(manager, name, AASSET_MODE_RANDOM);
        if (!asset) return false;
        fd = AAsset_openFileDescriptor64(asset, &begin, &size);
        AAsset_close(asset);
        return fd >= 0 && begin >= 0 && size > 0 && size <= INT64_MAX - begin;
    }

    bool read(void* output, uint32_t offset, size_t count) const {
        if (offset > size || count > size_t(size - offset)) return false;
        auto* p = static_cast<uint8_t*>(output);
        while (count) {
            ssize_t n = pread64(fd, p, count, begin + offset);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) return false;
            p += n;
            count -= n;
            offset += n;
        }
        return true;
    }
};

// The overview is split at whole-block boundaries. Each range can be
// mapped separately even on a 32-bit head unit with a fragmented address space.
struct Mapping {
    void* mapping = MAP_FAILED;
    size_t mapped = 0;
    const uint8_t* data = nullptr;

    Mapping() = default;
    Mapping(const Mapping&) = delete;
    Mapping& operator=(const Mapping&) = delete;
    ~Mapping() { if (mapping != MAP_FAILED) munmap(mapping, mapped); }

    bool open(const File& base) {
        const long page = sysconf(_SC_PAGESIZE);
        if (page <= 0 || base.size > maxShard) return false;
        const auto padding = base.begin % page;
        mapped = padding + base.size;
        mapping = mmap64(nullptr, mapped, PROT_READ, MAP_PRIVATE, base.fd, base.begin - padding);
        if (mapping == MAP_FAILED) return false;
        data = static_cast<const uint8_t*>(mapping) + padding;
        return true;
    }
};

struct Catalogue {
    std::vector<Entry> entries;
    Visibility visibility;
    std::unique_ptr<Mapping[]> overview;
    std::unique_ptr<File[]> files;

    bool open(AAssetManager* manager) {
        File directory;
        Mapping table;
        std::vector<uint32_t> sizes, pages;
        if (!directory.open(manager, "landmarks/region/blocks.pc3") ||
            directory.size > int64_t(maxIndex) || !table.open(directory) ||
            !index(table.data, directory.size, entries, sizes, pages)) return false;
        overview = std::make_unique<Mapping[]>(pages.size());
        for (uint32_t i = 0; i < pages.size(); ++i) {
            char name[64];
            std::snprintf(name, sizeof(name), "landmarks/region/overview-%02u.pc3", i);
            File page;
            Shard h;
            if (!page.open(manager, name) || page.size != pages[i] ||
                !page.read(&h, 0, sizeof(h)) || !validPage(h, i) ||
                !overview[i].open(page)) return false;
        }
        files = std::make_unique<File[]>(sizes.size());
        for (uint32_t i = 0; i < sizes.size(); ++i) {
            char name[64];
            std::snprintf(name, sizeof(name), "landmarks/region/detail-%02u.pc3", i);
            Shard h;
            if (!files[i].open(manager, name) || files[i].size != sizes[i] ||
                !files[i].read(&h, 0, sizeof(h)) || !valid(h, i)) return false;
        }
        visibility.build(entries);
        return true;
    }

    bool read(uint32_t id, std::vector<uint8_t>& bytes) const {
        const auto& e = entries[id];
        std::vector<uint8_t> input(e.length);
        return files[e.shard].read(input.data(), e.start, e.length) && decode(e, input, bytes);
    }
};

// The mapping is file-backed, with no copy of the full asset on the heap.
// Keep the descriptor ownership independent of the Java AssetManager.
const Catalogue* catalogue(AAssetManager* manager) {
    if (!manager) return nullptr;
    static const std::unique_ptr<Catalogue> data = [manager] {
        auto source = std::make_unique<Catalogue>();
        if (!source->open(manager)) {
            __android_log_print(ANDROID_LOG_WARN, "PrioCity", "Hamburg district data unavailable");
            source.reset();
        }
        return source;
    }();
    return data.get();
}

void attribute(GLuint slot, GLint count, GLenum type, GLsizei stride, uintptr_t offset,
               GLuint divisor = 0) {
    glEnableVertexAttribArray(slot);
    glVertexAttribPointer(slot, count, type, GL_FALSE, stride, reinterpret_cast<void*>(offset));
    glVertexAttribDivisor(slot, divisor);
}

struct Mesh {
    GLuint vao{}, quads{}, buffer{};
    uint32_t size{};
    void reset(bool lost) {
        if (!lost && buffer) {
            glDeleteVertexArrays(1, &vao);
            if (quads) glDeleteVertexArrays(1, &quads);
            glDeleteBuffers(1, &buffer);
        }
        vao = quads = buffer = size = 0;
    }

    // One allocation, with vertices, indices and panel diagonals. A wide
    // element array may need a two-byte prefix for 32-bit index alignment.
    void upload(const uint8_t* src, uint32_t bytes, uint32_t prefix, uint32_t panels = 0) {
        size = bytes + prefix;
        glGenVertexArrays(1, &vao);
        glBindVertexArray(vao);
        glGenBuffers(1, &buffer);
        glBindBuffer(GL_ARRAY_BUFFER, buffer);
        glBufferData(GL_ARRAY_BUFFER, size, prefix ? nullptr : src, GL_STATIC_DRAW);
        if (prefix) glBufferSubData(GL_ARRAY_BUFFER, prefix, bytes, src);
        attribute(0, 3, GL_SHORT, 10, prefix);
        attribute(1, 4, GL_UNSIGNED_BYTE, 10, prefix + 6);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, buffer);
        if (panels) {
            glGenVertexArrays(1, &quads);
            glBindVertexArray(quads);
            const auto start = size - 16*panels;
            attribute(0, 3, GL_SHORT, 16, start, 1);
            attribute(2, 3, GL_SHORT, 16, start + 6, 1);
            attribute(1, 4, GL_UNSIGNED_BYTE, 16, start + 12, 1);
        }
    }
};

struct Tile {
    Mesh overview, detail;
    uint32_t seen{}, used{};
    bool badDetail = false, badOverview = false, cached = false;

    bool detailed(const Entry& e, GLint panels) const {
        if (!detail.vao) return false;
        const uintptr_t offset = e.walls*10 + (detail.size - e.detailSize());
        glBindVertexArray(detail.vao);
        glDrawElements(GL_TRIANGLES, e.triangles, e.wide() ? GL_UNSIGNED_INT : GL_UNSIGNED_SHORT,
                       reinterpret_cast<void*>(offset));
        if (detail.quads) {
            glBindVertexArray(detail.quads);
            glUniform1i(panels, 1);
            glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, e.panels);
            glUniform1i(panels, 0);
        }
        return true;
    }

    bool coarse(const Entry& e, const uint8_t* src, GLint spark, float diameter, float strength) {
        const uintptr_t offset = (e.vertices + e.points)*10;
        if (!overview.vao) {
            if (badOverview) return false;
            if (!validIndices<uint16_t>(src + offset, e.indices, e.vertices)) {
                badOverview = true;
                return false;
            }
            overview.upload(src, e.overviewSize(), 0);
        }
        glBindVertexArray(overview.vao);
        glDrawElements(GL_TRIANGLES, e.indices, GL_UNSIGNED_SHORT, reinterpret_cast<void*>(offset));
        if (strength > 0 && e.points) {
            glDepthMask(GL_FALSE);
            glEnable(GL_BLEND);
            glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            glUniform2f(spark, diameter, strength);
            glDrawArrays(GL_POINTS, e.vertices, e.points);
            glUniform2f(spark, 0, 0);
            glDisable(GL_BLEND);
            glDepthMask(GL_TRUE);
        }
        return true;
    }
};

struct Draw {
    uint32_t id;
    float m[16];
    float priority = 0;
    bool detail = false;
};

constexpr size_t gpuLimit = 24 * MiB;
constexpr size_t offscreenLimit = 8 * MiB;
constexpr uint32_t faceLimit = 640000;

// Record aggregate counters for instrumented pan and lifecycle checks only.
#ifdef PRIOCAR_DEBUG
std::mutex statsLock;
using Stats = std::array<jint, 10>;
Stats stats;
void record(const Stats& values) {
    std::lock_guard<std::mutex> lock(statsLock);
    stats = values;
}
#endif
} // namespace

struct Layer::View {
    const Catalogue& source;
    Stream<Catalogue> stream;
    std::vector<Tile> tiles;
    std::vector<uint32_t> cached;
    std::vector<Draw> visible;
    std::vector<uint32_t> missing;
    uint32_t frame = 0;

    explicit View(const Catalogue& input)
        : source(input), stream(input), tiles(input.entries.size()) {}

    void expire(double zoom) {
        // Touch only previously drawn tiles. Scanning every building block
        // each frame would defeat the neighbourhood visibility check.
        // A series of jumps across the city must not cache the whole pack.
        // Keep a small history in addition to *all* currently visible meshes.
        size_t offscreen = 0;
        size_t kept = 0;
        for (uint32_t id : cached) {
            Tile& tile = tiles[id];
            if (tile.overview.vao && tile.seen != frame) {
                if (frame - tile.seen > 12 || offscreen + tile.overview.size > offscreenLimit) {
                    tile.overview.reset(false);
                } else {
                    offscreen += tile.overview.size;
                }
            }
            // No detailed block can be drawn at overview scale. A stationary
            // map may never tick the normal pan-cache eviction timer again.
            if (tile.detail.vao && (zoom <= 14.8 || frame - tile.used > 70)) {
                tile.detail.reset(false);
                tile.used = 0;
            }
            tile.cached = tile.overview.vao || tile.detail.vao;
            if (tile.cached) cached[kept++] = id;
        }
        cached.resize(kept);
    }

    bool project(const city::Camera& camera, double scale, double rise) {
        ++frame;
        const bool hadBlocks = !visible.empty();
        visible.clear();
        missing.clear();
        source.visibility.candidates(camera, scale, rise, [&](uint32_t id, const city::Origin& origin) {
            const auto& e = source.entries[id];
            Draw next{id, {}};
            if (!origin.project(next.m, e, camera, scale, rise)) return;
            Tile& tile = tiles[id];
            tile.seen = frame;
            if (camera.zoom > 14.8 && stream.available() && !tile.badDetail) {
                // Screen pixels per horizontal metre at this depth. The
                // horizon stays cheap even in a steep navigation view.
                const float* m = next.m;
                const float w = std::max(.01f, m[15]);
                const float pixels = .5f * camera.width * std::hypot(m[0], m[4]) / w;
                const bool recent = frame - tile.used == 1 && tile.used;
                if (pixels > (recent ? .76f : .91f)) {
                    const float x = m[12]/w, y = m[13]/w;
                    const float rank = 1.f - float(e.rank)/buildings;
                    next.priority = pixels * (1.f + .12f*rank + (recent ? .14f : 0.f)) /
                                    (1.f + .5f*(x*x + y*y));
                }
            }
            visible.push_back(next);
        });
        if (visible.empty()) {
            // The broad tour bounds include open water and Neuwerk. A
            // stationary camera there may never tick an eviction timer.
            if (hadBlocks) reset(false);
            return false;
        }
        expire(camera.zoom);
        if (camera.zoom <= 14.8 || !stream.available()) return true;
        std::sort(visible.begin(), visible.end(), [](const Draw& a, const Draw& b) {
            if (a.priority == b.priority) return a.id < b.id;
            return a.priority > b.priority;
        });
        // Limit both VRAM and drawn faces. The overview keeps the remaining
        // buildings in the depth buffer even while panning at high speed.
        size_t bytes = 0;
        uint32_t faces = 0;
        for (auto& draw : visible) {
            if (!draw.priority) break;
            auto& tile = tiles[draw.id];
            const auto& e = source.entries[draw.id];
            uint32_t cost = e.triangles/3 + 2*e.panels;
            if (bytes + e.detailSize() + 2 > gpuLimit ||
                (faces && faces + cost > faceLimit)) continue;
            bytes += e.detailSize() + 2;
            faces += cost;
            draw.detail = true;
            tile.used = frame;
            if (!tile.detail.vao) missing.push_back(draw.id);
        }
        return true;
    }

    void makeRoom(const std::vector<Detail>& uploads) {
        if (uploads.empty()) return;
        size_t total = 0;
        for (auto id : cached) total += tiles[id].detail.size;
        for (auto& add : uploads) total += add.bytes.size() + 2;
        if (total <= gpuLimit) return;
        std::vector<Tile*> old;
        for (auto id : cached) {
            auto& t = tiles[id];
            if (t.detail.vao && t.used != frame) old.push_back(&t);
        }
        std::sort(old.begin(), old.end(), [this](const Tile* a, const Tile* b) {
            return frame - a->used > frame - b->used;
        });
        for (auto* tile : old) {
            if (total <= gpuLimit) break;
            total -= tile->detail.size;
            tile->detail.reset(false);
        }
    }

    bool draw(GLint matrix, GLint panels, GLint spark, float diameter, float strength) {
        auto uploads = stream.request(missing);
        makeRoom(uploads);
        for (auto& add : uploads) {
            auto& tile = tiles[add.id];
            if (add.bytes.empty()) {
                tile.badDetail = true;
                __android_log_print(ANDROID_LOG_WARN, "PrioCity", "Invalid block %u", add.id);
                continue;
            }
            const auto& e = source.entries[add.id];
            const uint32_t prefix = e.wide() && (e.walls & 1) ? 2 : 0;
            tile.detail.upload(add.bytes.data(), add.bytes.size(), prefix, e.panels);
        }
#ifdef PRIOCAR_DEBUG
        Stats s{};
        s[2] = stream.available() ? missing.size() - uploads.size() : 0;
        s[9] = frame;
#endif
        for (auto& draw : visible) {
            const auto& e = source.entries[draw.id];
            auto& tile = tiles[draw.id];
            if (!tile.cached) {
                tile.cached = true;
                cached.push_back(draw.id);
            }
            glUniformMatrix4fv(matrix, 1, GL_FALSE, draw.m);
            const bool detailed = draw.detail && tile.detailed(e, panels);
            if (!detailed && !tile.coarse(e, source.overview[e.page()].data + e.inPage(),
                                         spark, diameter, strength))
                continue;
#ifdef PRIOCAR_DEBUG
            s[0] += e.buildings;
            s[1] += detailed ? e.buildings : 0;
            s[5] += detailed ? e.panels : 0;
            s[6] += !detailed && strength > 0 ? e.points : 0;
            s[7] += detailed ? e.triangles/3 + 2*e.panels : e.indices/3;
#endif
        }
#ifdef PRIOCAR_DEBUG
        for (const auto& t : tiles) {
            s[3] += t.overview.size;
            s[4] += t.detail.size;
            s[8] += t.badDetail || t.badOverview;
        }
        record(s);
#endif
        return stream.available() && missing.size() > uploads.size();
    }

    void reset(bool lost) {
        stream.request({});
        for (auto id : cached) {
            auto& tile = tiles[id];
            tile.overview.reset(lost);
            tile.detail.reset(lost);
            tile.seen = tile.used = 0;
            tile.cached = false;
        }
        cached.clear();
        visible.clear();
        missing.clear();
#ifdef PRIOCAR_DEBUG
        record({});
#endif
    }
};

bool available(AAssetManager* manager) { return catalogue(manager) != nullptr; }
Layer::Layer() = default;
Layer::~Layer() = default;

void Layer::open(AAssetManager* manager) {
    if (auto* source = catalogue(manager)) view = std::make_unique<View>(*source);
}
bool Layer::project(const city::Camera& camera, double scale, double rise) {
    return view && view->project(camera, scale, rise);
}
bool Layer::draw(GLint matrix, GLint panels, GLint spark, float diameter, float strength) {
    return view && view->draw(matrix, panels, spark, diameter, strength);
}
void Layer::reset(bool lost) {
    if (view) view->reset(lost);
}

#ifdef PRIOCAR_DEBUG
extern "C" JNIEXPORT jintArray JNICALL
Java_de_nabil_priocar_DistrictProbe_snapshot(JNIEnv* env, jobject) {
    std::lock_guard<std::mutex> lock(statsLock);
    auto result = env->NewIntArray(stats.size());
    if (result) env->SetIntArrayRegion(result, 0, stats.size(), stats.data());
    return result;
}
#endif

} // namespace district

extern "C" JNIEXPORT jboolean JNICALL
Java_de_nabil_priocar_CityLandmarks_hasDistricts(JNIEnv* env, jobject, jobject assets) {
    return district::available(AAssetManager_fromJava(env, assets));
}
