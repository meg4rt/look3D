#include "Scene.hpp"
#include <Standard_Failure.hxx>
MVJob *mvJobCreate() { return new MVJob; }
void mvJobCancel(MVJob *j) { j->cancelled = true; }
void mvJobFree(MVJob *j) { delete j; }
double mvProgress(const MVJob *j) { return j->progress; }
bool mvExceededPreviewLimit(const MVJob *job) {
  return job->previewLimitExceeded;
}
const char *mvError(const MVJob *j) { return j->error.c_str(); }
MVScene *mvLoad(MVJob *j, const char *path, bool preview) {
  try {
    j->previewLimitExceeded = false;
    auto s = std::make_unique<MVScene>();
    auto ext = std::filesystem::path(path).extension().string();
    std::transform(ext.begin(), ext.end(), ext.begin(), ::tolower);
    j->check();
    if (ext == ".3mf")
      read3MF(*s, *j, path, preview);
    else if (ext == ".step" || ext == ".stp" || ext == ".stl")
      readCAD(*s, *j, path, ext == ".stl", preview);
    else
      throw std::runtime_error("不支持的文件格式");
    j->check();
    if (std::none_of(s->meshes.begin(), s->meshes.end(),
                     [](const Mesh &m) { return !m.indices.empty(); }))
      throw std::runtime_error("文件中没有可显示的几何体");
    s->measure(*j);
    j->progress = 1;
    return s.release();
  } catch (const PreviewLimitExceeded &e) {
    j->error = e.what();
    j->previewLimitExceeded = true;
  } catch (const Standard_Failure &e) {
    j->error = e.GetMessageString() ? e.GetMessageString() : "CAD 读取失败";
  } catch (const std::exception &e) {
    j->error = e.what();
  } catch (...) {
    j->error = "模型读取失败";
  }
  return nullptr;
}
// Only the linear part changes a mesh's extent. Reuse that result for
// translated copies.
void MVScene::measure(const MVJob &job) {
  struct Extent {
    simd_double4x4 basis{};
    MVBounds box{};
    bool valid = false;
  };
  std::vector<Extent> cache(meshes.size());
  std::vector<simd_double4x4> worlds;
  worlds.reserve(nodes.size());
  const simd_double3 infinity{INFINITY, INFINITY, INFINITY};
  bounds = {infinity, -infinity};
  for (const auto &node : nodes) {
    job.check();
    auto world = node.parent < 0 ? node.local
                                 : simd_mul(worlds[node.parent], node.local);
    worlds.push_back(world);
    if (node.mesh < 0)
      continue;
    const auto &mesh = meshes[node.mesh];
    if (mesh.indices.empty())
      continue;
    auto offset = simd_mul(world, simd_make_double4(mesh.origin, 1)).xyz;
    world.columns[3] = {0, 0, 0, 1};
    auto &extent = cache[node.mesh];
    if (!extent.valid || !simd_equal(extent.basis, world)) {
      extent.basis = world;
      extent.box = {infinity, -infinity};
      for (size_t i = 0; i < mesh.indices.size(); ++i) {
        if ((i & 65535) == 0)
          job.check();
        auto v = __builtin_convertvector(mesh.positions[mesh.indices[i]],
                                         simd_double3);
        auto p = simd_mul(world, simd_make_double4(v, 0)).xyz;
        extent.box.minimum = simd_min(extent.box.minimum, p);
        extent.box.maximum = simd_max(extent.box.maximum, p);
      }
      extent.valid = true;
    }
    bounds.minimum = simd_min(bounds.minimum, extent.box.minimum + offset);
    bounds.maximum = simd_max(bounds.maximum, extent.box.maximum + offset);
  }
}
MVBounds mvBounds(const MVScene *scene) { return scene->bounds; }
void mvSceneFree(MVScene *s) { delete s; }
int32_t mvMeshCount(const MVScene *s) { return int32_t(s->meshes.size()); }
int32_t mvNodeCount(const MVScene *s) { return int32_t(s->nodes.size()); }
MVMeshView mvMesh(const MVScene *s, int32_t i) {
  const auto &m = s->meshes.at(i);
  return {m.positions.data(),
          m.indices.data(),
          m.faceColors.empty() ? nullptr : m.faceColors.data(),
          int32_t(m.positions.size()),
          int32_t(m.indices.size()),
          m.origin};
}
MVNodeView mvNode(const MVScene *s, int32_t i) {
  const auto &n = s->nodes.at(i);
  return {n.name.c_str(), n.parent, n.mesh, n.local, n.color, n.modelResourceID,
          n.hasMaterialColor};
}
