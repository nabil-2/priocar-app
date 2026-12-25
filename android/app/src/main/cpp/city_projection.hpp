#pragma once

#include <mln/style/layers/custom_layer_render_parameters.hpp>
#include <algorithm>
#include <cmath>

namespace city {
using Camera = mln::style::CustomLayerRenderParameters;

// Shared by the tour and the larger survey so that silhouettes and facades
// stay on the same ground plane as the user zooms, rotates and tilts.
struct Origin {
    double x{}, y{}, unit{};

    Origin() = default;
    Origin(double lon, double lat) {
        const double radians = lat * M_PI / 180.;
        x = (180. + lon) / 360.;
        y = (1. - std::asinh(std::tan(radians)) / M_PI) / 2.;
        unit = 1. / (40075016.68557849 * std::cos(radians));
    }

    template<class Bounds>
    bool project(float* m, const Bounds& entry, const Camera& camera, double scale, double rise) const {
        // Translate before converting to float: two world coordinates near
        // 30 million pixels lose several metres if subtracted on the GPU.
        const auto& p = camera.nearClippedProjectionMatrix;
        for (int i = 0; i < 4; ++i) {
            m[i] = p[i] * scale * unit;
            m[i+4] = -p[i+4] * scale * unit;
            m[i+8] = p[i+8] * rise; // MapLibre native z is already metres.
            m[i+12] = (p[i] * x + p[i+4] * y) * scale + p[i+12];
        }
        // Reject a local AABB against all six clip planes before uploading it.
        for (int i = 0; i < 3; ++i) {
            for (float sign : {-1.f, 1.f}) {
                const float end = m[11] + sign * m[8+i];
                float support = m[15] + sign * m[12+i]
                    + std::abs(m[3] + sign * m[i]) * entry.east
                    + std::abs(m[7] + sign * m[4+i]) * entry.north
                    + std::max(end * entry.height, end * entry.bottom);
                if (support < 0) return false;
            }
        }
        return true;
    }
};
} // namespace city
