// Compare the neighbourhood cull with an exhaustive camera pass over the real
// pack. The only MapLibre input needed by city_projection.hpp is a clip matrix.
#include "../../android/app/src/main/cpp/district_visibility.hpp"
#include <cassert>
#include <cstdio>
#include <fstream>
#include <random>

namespace mln { class PaintParameters {}; }
namespace mln::style {
CustomLayerRenderParameters::CustomLayerRenderParameters(const PaintParameters&) {}
}

namespace {
city::Camera view(double lon, double lat, double zoom, double tilt, double angle, bool portrait) {
    mln::PaintParameters init;
    city::Camera cam(init);
    cam.width = portrait ? 392 : 1280;
    cam.height = portrait ? 840 : 720;
    cam.longitude = lon;
    cam.latitude = lat;
    cam.zoom = zoom;
    cam.pitch = tilt*M_PI/180;
    cam.bearing = angle;
    cam.fieldOfView = 2*std::atan(1./3.);
    cam.projectionMatrix.fill(0.);
    const city::Origin centre(lon, lat);
    const double scale = 512*std::exp2(zoom);
    auto& p = cam.nearClippedProjectionMatrix;
    p.fill(0.);
    const double d = cam.height*1.5, near = .05*d, far = d*6;
    const double sy = sin(cam.pitch), cy = cos(cam.pitch);
    const double sx = sin(angle*M_PI/180), cx = cos(angle*M_PI/180);
    p[0] = 2*d/cam.width*cx;
    p[4] = 2*d/cam.width*sx;
    p[1] = 2*d/cam.height*cy*sx;
    p[5] = -2*d/cam.height*cy*cx;
    p[9] = 2*d/cam.height*sy*scale*centre.unit;
    p[3] = sy*sx;
    p[7] = -sy*cx;
    p[11] = -cy*scale*centre.unit;
    for (int i = 0; i < 3; ++i) p[2+i*4] = p[3+i*4]*(far+near)/(far-near);
    for (int i = 0; i < 4; ++i) p[12+i] = -scale*(p[i]*centre.x + p[4+i]*centre.y);
    p[15] += d;
    p[14] += d*(far+near)/(far-near) - 2*near*far/(far-near);
    return cam;
}
} // namespace

int main(int argc, char** argv) {
    assert(argc == 2 || argc == 3);
    std::ifstream file(std::string(argv[1]) + "/blocks.pc3", std::ios::binary | std::ios::ate);
    assert(file && file.tellg() > 0 && file.tellg() <= std::streamoff(district::maxIndex));
    std::vector<uint8_t> data(file.tellg());
    file.seekg(0);
    assert(file.read(reinterpret_cast<char*>(data.data()), data.size()));
    std::vector<district::Entry> blocks;
    std::vector<uint32_t> parts, pages;
    assert(district::index(data.data(), data.size(), blocks, parts, pages,
                           argc == 3 ? std::stoul(argv[2]) : district::buildings));
    std::vector<city::Origin> origins;
    for (const auto& e : blocks) origins.emplace_back(e.lon, e.lat);
    district::Visibility index;
    index.build(blocks);
    std::mt19937 rng(193);
    constexpr int frames = 1000;
    size_t projected = 0, visible = 0;
    for (int frame = 0; frame < frames; ++frame) {
        const auto& base = blocks[rng() % blocks.size()];
        const double lon = base.lon + (int(rng() % 1001) - 500) * .00001;
        const double lat = base.lat + (int(rng() % 1001) - 500) * .00001;
        const double zoom = 13.01 + (rng() % 720)*.01;
        auto camera = view(lon, lat, zoom, rng() % 71, rng() % 360, frame % 2);
        const double scale = 512*std::exp2(zoom);
        const double t = std::clamp((zoom - 13.) / 1.1, 0., 1.);
        const double rise = t*t*(3.-2.*t);
        std::vector<uint8_t> checked(blocks.size());
        float m[16];
        index.candidates(camera, scale, rise, [&](uint32_t id, const city::Origin& origin) {
            assert(id < blocks.size() && !checked[id]);
            checked[id] = origin.project(m, blocks[id], camera, scale, rise) ? 2 : 1;
            ++projected;
        });
        for (size_t id = 0; id < blocks.size(); ++id) {
            const bool inside = origins[id].project(m, blocks[id], camera, scale, rise);
            assert(inside == (checked[id] == 2));
            visible += inside;
        }
    }
    const size_t total = blocks.size()*frames;
    assert(visible > 0 && projected < total/2);
    std::printf("%d camera views, %zu visible blocks, %zu/%zu block projections, none missed\n",
                frames, visible, projected, total);
}
