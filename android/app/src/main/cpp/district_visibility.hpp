#pragma once

#include "city_projection.hpp"
#include "district_pack.hpp"
#include <map>
#include <utility>

namespace district {

// Reject whole neighbourhoods before doing a matrix and six plane tests
// per block. The test uses the same camera as the individual meshes and
// includes their overhangs, height and tilt. No fixed viewing distance.
class Visibility {
    struct Sector {
        city::Origin centre;
        float east{}, north{}, height{}, bottom{};
        std::vector<uint32_t> ids;
    };
    std::vector<Sector> sectors;
    std::vector<city::Origin> origins;

public:
    void build(const std::vector<Entry>& entries) {
        constexpr double grid = 16384; // about 1.45 km at Hamburg's latitude
        std::map<std::pair<int, int>, size_t> cells;
        origins.clear();
        sectors.clear();
        origins.reserve(entries.size());
        for (uint32_t id = 0; id < entries.size(); ++id) {
            const auto& e = entries[id];
            const auto& o = origins.emplace_back(e.lon, e.lat);
            const int x = int(o.x * grid), y = int(o.y * grid);
            auto [it, added] = cells.emplace(std::make_pair(x, y), sectors.size());
            if (added) {
                auto& centre = sectors.emplace_back().centre;
                centre.x = (x + .5) / grid;
                centre.y = (y + .5) / grid;
                centre.unit = o.unit;
            }
            auto& s = sectors[it->second];
            // Convert each half-extent to the sector's own metres. Add
            // a metre for rounding at the clip planes of a tilted camera.
            const auto& c = s.centre;
            s.east = std::max(s.east, float((std::abs(o.x - c.x) + e.east*o.unit)/c.unit + 1));
            s.north = std::max(s.north, float((std::abs(o.y - c.y) + e.north*o.unit)/c.unit + 1));
            s.height = std::max(s.height, e.height + 1);
            s.ids.push_back(id);
        }
    }

    template <class Visit>
    void candidates(const city::Camera& camera, double scale, double rise, Visit visit) const {
        float m[16];
        for (const auto& sector : sectors) {
            if (!sector.centre.project(m, sector, camera, scale, rise)) continue;
            for (auto id : sector.ids) visit(id, origins[id]);
        }
    }
};

} // namespace district
