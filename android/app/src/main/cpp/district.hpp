#pragma once

#include <GLES3/gl3.h>
#include <android/asset_manager.h>
#include "city_projection.hpp"
#include <memory>

namespace district {

bool available(AAssetManager* manager);

class Layer {
    struct View;
    std::unique_ptr<View> view;
public:
    Layer();
    ~Layer();
    void open(AAssetManager* manager);
    bool project(const city::Camera& camera, double scale, double rise);
    // Returns true while a visible block is waiting for its facade.
    bool draw(GLint matrix, GLint panels, GLint spark, float diameter, float strength);
    void reset(bool contextLost);
};

} // namespace district
