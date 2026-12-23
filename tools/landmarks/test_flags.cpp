// Device-independent checks on the same cloth simulation as the map.
#include "../../android/app/src/main/cpp/town_flags.hpp"
#include <algorithm>
#include <cassert>
#include <cstdio>

float length(town::Vec a) {
    return std::sqrt(a.x*a.x + a.y*a.y + a.z*a.z);
}

int main() {
    using namespace town;
    Cloth cloth;
    for (auto i: cloth.triangles) assert(i < cloth.verts.size());
    assert(!find(9.98472,53.54186)); // Elbphilharmonie
    for (const auto& m : mounts) {
        assert(find(m.lon,m.lat)==&m);
        float lo=1e6f, hi=-1e6f;
        Vec prev{};
        // Check a whole cycle including its wrap with a long-running clock.
        for (int tick=0;tick<=6000;++tick) {
            double t = 930050.0+tick/60.;
            cloth.update(m,t);
            for (int j=0;j<=Cloth::rows;++j) {
                int start=j*(Cloth::cols+1);
                auto edge=cloth.verts[start].position;
                assert(length(edge - m.wind*.065f + Vec{0,0,m.length*.5f*j/Cloth::rows}) < 1e-5f);
                for (int i=1;i<=Cloth::cols;++i) {
                    auto& vertex=cloth.verts[start+i];
                    auto delta=vertex.position-cloth.verts[start+i-1].position;
                    assert(std::abs(length(delta)-m.length/Cloth::cols)<.00001f);
                    assert(std::abs(length(vertex.normal)-1.f)<.0001f);
                    assert(vertex.u>0.f && vertex.u<=1.f && vertex.v>=0.f && vertex.v<=1.f);
                }
            }
            auto corner=cloth.verts[Cloth::fabric-1].position;
            if (tick) assert(length(prev-corner)<m.length*.06f);
            prev=corner;
            hi=std::max(hi,corner.z);
            lo=std::min(lo,corner.z);
        }
        assert(hi-lo > m.length*.08f);
        std::printf("%.6f: moving hem range %.2f m\n",m.lat,hi-lo);
    }
}
