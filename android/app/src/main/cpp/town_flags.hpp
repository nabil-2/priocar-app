#pragma once
#include <array>
#include <cmath>
#include <cstdint>

namespace town {
struct Vec {
    float x,y,z;
    Vec operator+(Vec p) const { return {x+p.x,y+p.y,z+p.z}; }
    Vec operator-(Vec p) const { return {x-p.x,y-p.y,z-p.z}; }
    Vec operator*(float s) const { return {x*s,y*s,z*s}; }
    Vec cross(Vec p) const { return {y*p.z-z*p.y,z*p.x-x*p.z,x*p.y-y*p.x}; }
    Vec unit() const { return *this * (1.f/std::sqrt(x*x+y*y+z*z)); }
};

// Local metres (east, north, up) in hamburg.pc3. Use model origins, not
// catalogue indices, so inserting or reordering landmarks is harmless.
struct Mount {
    double lon, lat;
    Vec hoist, wind;
    float length, phase;
    bool addPole;
};
constexpr Mount mounts[] = {
    {9.992222,53.550278, {24.892f,27.471f,111.78f}, {-.891007f,.453990f,0},10.6f,0.f,false},
    {9.97953908,53.45965484, {18.01f,-4.18f,30.26f}, {.559193f,.829038f,0},8.f,1.71f,true}
};
inline const Mount* find(double lon, double lat) {
    for (const auto& m : mounts)
        if (std::abs(lon-m.lon)<1e-7 && std::abs(lat-m.lat)<1e-7) return &m;
    return nullptr;
}

struct Vertex {
    Vec position, normal;
    float u, v; // cloth coordinates from the top of the hoist, or u < 0 for hardware
};

// A strip is integrated from the sewn edge to the fly. Normalizing each
// segment keeps its length even in a gust: a billow shortens its projection.
struct Cloth {
    static constexpr int cols = 56, rows = 18, sides = 12;
    static constexpr int fabric = (cols+1)*(rows+1);
    static constexpr int rings = 7;
    static constexpr int indices = cols*rows*6;
    static constexpr float tau = 6.28318530718f;
    std::array<Vertex, fabric + sides*rings> verts{};
    std::array<uint16_t, indices + (rings-1)*sides*6> triangles{};

    Cloth() {
        int n=0;
        auto quad = [&](int a, int b, int c, int d) {
            for (auto k : {a,b,c,c,b,d}) triangles[n++]=static_cast<uint16_t>(k);
        };
        for (int j=0; j<rows; ++j) for (int i=0; i<cols; ++i) {
            int k=j*(cols+1)+i;
            quad(k,k+1,k+cols+1,k+cols+2);
        }
        // Harburg's gable needs its own tapered brass staff and finial.
        // Hamburg already has a mast in the original architectural mesh.
        const float radius[rings] = {.102f,.078f,.105f,.192f,.17f,.09f,0.f};
        const float height[rings] = {-5.6f,.06f,.10f,.20f,.30f,.37f,.40f};
        for (int j=0; j<rings; ++j) for (int i=0; i<sides; ++i) {
            const float a=tau*i/sides;
            int k=fabric+j*sides+i;
            Vec dir{std::cos(a),std::sin(a),0};
            verts[k]={dir*radius[j]+Vec{0,0,height[j]},dir,-1,0};
            int next=fabric+j*sides+(i+1)%sides;
            if (j+1<rings) quad(k,next,k+sides,next+sides);
        }
    }

    void update(const Mount& m, double seconds) {
        // All rates are integer cycles per 100 s. Reduce time in double
        // precision before converting to float, even on long-running radios.
        float t = float(std::fmod(seconds,100.0)) * (tau/100.f);
        float phase = m.phase;
        float gust = .81f + .13f*std::sin(17*t+phase) + .06f*std::cos(31*t);
        float flow = 69*t + phase + .34f*std::sin(17*t + phase);
        Vec side{-m.wind.y,m.wind.x,0};
        float turn = .12f*std::sin(11*t+phase) + .065f*std::sin(24*t);
        Vec forward = m.wind*std::cos(turn) + side*std::sin(turn);
        side = {-forward.y,forward.x,0};
        const float step=m.length/cols;
        for (int j=0;j<=rows;++j) {
            float v=float(j)/rows;
            Vec p = m.wind*.065f + Vec{0,0,-v*m.length*.5f};
            int k=j*(cols+1);
            verts[k]={p,{},0,v};
            for (int i=1;i<=cols;++i) {
                float u=(i-.5f)/cols;
                // The lower hem trails the upper edge. Shorter ripples travel
                // independently and grow near the unsupported free corners.
                float a=tau*1.14f*u-flow+.88f*v;
                float b=tau*2.35f*u-137*t-.94f*v+phase;
                float c=tau*3.86f*u-227*t+1.67f*v;
                float lateral=gust*((.42f+.38f*u)*std::sin(a)
                    + (.12f+.25f*u)*std::sin(b)+.19f*u*u*std::sin(c));
                float lift=-.105f + .10f*(gust-.8f) + .058f*std::sin(37*t+phase-v)
                    + (.055f+.22f*u)*std::cos(a+.6f) + .17f*u*std::sin(b)
                    + .12f*u*u*std::cos(c+.9f*v);
                p=p+(forward+side*lateral+Vec{0,0,lift}).unit()*step;
                verts[k+i]={p,{},float(i)/cols,v};
            }
        }
        // Smooth normals from neighbouring deformed vertices on both axes.
        for (int j=0;j<=rows;++j) for (int i=0;i<=cols;++i) {
            int k=j*(cols+1)+i;
            Vec dx=verts[k+(i<cols)].position-verts[k-(i>0)].position;
            Vec dy=verts[k+(j<rows)*(cols+1)].position-verts[k-(j>0)*(cols+1)].position;
            verts[k].normal=dx.cross(dy).unit();
        }
    }
};
}
