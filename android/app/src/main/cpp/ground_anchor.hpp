#pragma once

#include <mln/style/layers/custom_layer_host.hpp>
#include <cmath>

namespace ground {
struct Anchor { double x, y, depth; };

// Evaluate both the driver and the live signal with the matrix of the frame
// being drawn. Screen coordinates cached on Android can be a frame ahead.
inline bool project(const mln::style::CustomLayerRenderParameters& camera,
                    double latitude, double longitude, Anchor& point) {
    if (!std::isfinite(latitude) || !std::isfinite(longitude) || std::abs(latitude) >= 90.)
        return false;
    const double lon = camera.longitude + std::remainder(longitude - camera.longitude, 360.);
    const double world = 512. * std::exp2(camera.zoom);
    const double x = world * (lon + 180.) / 360.;
    const double y = world * .5 * (1. - std::asinh(std::tan(latitude * M_PI / 180.)) / M_PI);
    const auto& p = camera.nearClippedProjectionMatrix;
    double clip[4];
    for (int i = 0; i < 4; ++i) clip[i] = p[i] * x + p[i + 4] * y + p[i + 12];
    if (!(clip[3] > 0.)) return false;
    point = {clip[0] / clip[3], clip[1] / clip[3], clip[2] / clip[3]};
    return std::isfinite(point.x) && std::isfinite(point.y) && std::isfinite(point.depth);
}
} // namespace ground
