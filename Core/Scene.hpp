#pragma once
#include "ModelBridge.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <filesystem>
#include <map>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>
struct MVJob {
  std::atomic<bool> cancelled{false};
  std::atomic<double> progress{0};
  std::string error;
  bool previewLimitExceeded = false;
  void check() const {
    if (cancelled.load())
      throw std::runtime_error("加载已取消");
  }
};
struct Mesh {
  std::vector<simd_float3> positions;
  std::vector<uint32_t> indices, faceColors;
  simd_double3 origin{};
  void vertex(double x, double y, double z) {
    const simd_double3 world{x, y, z};
    if (positions.empty())
      origin = world;
    const auto p = __builtin_convertvector(world - origin, simd_float3);
    if (!std::isfinite(p.x) || !std::isfinite(p.y) || !std::isfinite(p.z))
      throw std::runtime_error("模型包含无效坐标");
    positions.push_back(p);
  }
};
constexpr uint64_t maxPreviewTriangles = 1'000'000;
constexpr uint64_t maxPreviewBytes = 96ull << 20;
struct PreviewLimitExceeded : std::runtime_error {
  using std::runtime_error::runtime_error;
};
[[noreturn]] inline void previewTooLarge() {
  throw PreviewLimitExceeded("模型超出交互预览预算，请用主应用打开");
}
struct PreviewBudget {
  bool enabled;
  uint64_t triangles = 0, bytes = 0, drawn = 0;
  void addGeometry(uint64_t vertices, uint64_t faces) {
    if (!enabled)
      return;
    triangles += faces;
    // Reserve enough for positions, UInt32 indices and a per-face color.
    bytes += vertices * sizeof(simd_float3) + faces * 16;
    if (triangles > maxPreviewTriangles || bytes > maxPreviewBytes)
      previewTooLarge();
  }
  void addInstance(const Mesh &mesh) {
    if (!enabled)
      return;
    drawn += mesh.indices.size() / 3;
    if (drawn > maxPreviewTriangles)
      previewTooLarge();
  }
};

constexpr simd_float4 defaultColor{0.62f, 0.73f, 0.78f, 1};
struct Node {
  std::string name;
  int parent, mesh;
  simd_double4x4 local;
  simd_float4 color;
  uint32_t modelResourceID = 0;
  bool hasMaterialColor = false;
};
struct MVScene {
  MVBounds bounds;
  void measure(const MVJob &job);
  std::vector<Mesh> meshes;
  std::vector<Node> nodes;
  int node(std::string name, int parent,
           simd_double4x4 local = matrix_identity_double4x4, int mesh = -1,
           simd_float4 color = defaultColor) {
    if (nodes.size() >= 1000000)
      throw std::runtime_error("模型实例数量过大");
    nodes.push_back({std::move(name), parent, mesh, local, color});
    return int(nodes.size() - 1);
  }
};
void readCAD(MVScene &, MVJob &, const std::string &, bool, bool);
void read3MF(MVScene &, MVJob &, const std::string &, bool preview);
