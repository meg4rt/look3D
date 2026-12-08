#include "Scene.hpp"
#include <lib3mf_implicit.hpp>
#include <set>
using namespace Lib3MF;
namespace {
simd_double4x4 transform(sTransform t, double unit) {
  auto m = matrix_identity_double4x4;
  for (int c = 0; c < 4; c++)
    for (int r = 0; r < 3; r++)
      m.columns[c][r] = t.m_Fields[c][r] * (c == 3 ? unit : 1);
  return m;
}
struct Importer {
  MVScene &scene;
  MVJob &job;
  PModel model;
  double unit;
  PreviewBudget budget;
  // lib3mf resolves (package part, local resource ID) to a package-wide unique
  // ID.
  std::map<unsigned, int> meshes;
  std::map<unsigned, simd_float4> colors;
  std::set<unsigned> active;
  std::map<std::pair<unsigned, unsigned>, uint32_t> palette;
  uint32_t material(unsigned group, unsigned prop) {
    if (!group)
      return 0;
    auto key = std::make_pair(group, prop);
    auto found = palette.find(key);
    if (found != palette.end())
      return found->second;
    auto type = model->GetPropertyTypeByID(group);
    sColor c{};
    if (type == ePropertyType::BaseMaterial)
      c = model->GetBaseMaterialGroupByID(group)->GetDisplayColor(prop);
    else if (type == ePropertyType::Colors)
      c = model->GetColorGroupByID(group)->GetColor(prop);
    else
      return palette[key] = 0;
    return palette[key] = uint32_t(c.m_Red) | (uint32_t(c.m_Green) << 8) |
                          (uint32_t(c.m_Blue) << 16) | 0xff000000u;
  }
  int loadMesh(const PMeshObject &object, unsigned id) {
    auto found = meshes.find(id);
    if (found != meshes.end())
      return found->second;
    if (budget.enabled)
      budget.addGeometry(object->GetVertexCount(), object->GetTriangleCount());
    auto index = int(scene.meshes.size());
    auto &mesh = scene.meshes.emplace_back();
    std::vector<sPosition> vertices;
    object->GetVertices(vertices);
    mesh.positions.reserve(vertices.size());
    for (size_t i = 0; i < vertices.size(); i++) {
      if (i % 65536 == 0)
        job.check();
      auto p = vertices[i].m_Coordinates;
      mesh.vertex(p[0] * unit, p[1] * unit, p[2] * unit);
    }
    std::vector<sPosition>().swap(vertices);
    std::vector<sTriangle> triangles;
    object->GetTriangleIndices(triangles);
    mesh.indices.reserve(triangles.size() * 3);
    for (size_t i = 0; i < triangles.size(); i++) {
      if (i % 65536 == 0)
        job.check();
      for (auto k : triangles[i].m_Indices) {
        if (k >= mesh.positions.size())
          throw std::runtime_error("3MF 三角面引用了缺失的顶点");
        mesh.indices.push_back(k);
      }
    }
    unsigned group, prop;
    auto color = defaultColor;
    if (object->GetObjectLevelProperty(group, prop)) {
      auto type = model->GetPropertyTypeByID(group);
      sColor c{};
      if (type == ePropertyType::BaseMaterial)
        c = model->GetBaseMaterialGroupByID(group)->GetDisplayColor(prop);
      else if (type == ePropertyType::Colors)
        c = model->GetColorGroupByID(group)->GetColor(prop);
      if (type == ePropertyType::Colors || type == ePropertyType::BaseMaterial)
        color = simd_float4{float(c.m_Red), float(c.m_Green), float(c.m_Blue),
                            255} /
                255.f;
    }
    // Avoid allocating property arrays for unpainted multi-million-triangle
    // prints.
    if (model->GetBaseMaterialGroups()->MoveNext() ||
        model->GetColorGroups()->MoveNext()) {
      std::vector<sTriangleProperties> props;
      object->GetAllTriangleProperties(props);
      if (props.size() == triangles.size()) {
        mesh.faceColors.reserve(props.size());
        for (size_t i = 0; i < props.size(); ++i) {
          if (i % 65536 == 0)
            job.check();
          const auto &p = props[i];
          mesh.faceColors.push_back(
              material(p.m_ResourceID, p.m_PropertyIDs[0]));
        }
      }
    }
    colors[id] = color;
    meshes[id] = index;
    return index;
  }
  void visit(const PObject &obj, int parent, simd_double4x4 local) {
    job.check();
    auto id = obj->GetUniqueResourceID();
    auto name = obj->GetName();
    if (name.empty())
      name = "零件 " + std::to_string(obj->GetModelResourceID());
    if (active.size() > 200 || !active.insert(id).second)
      throw std::runtime_error("3MF 组件引用循环或层级过深");
    auto node = scene.node(name, parent, local);
    if (obj->IsMeshObject()) {
      scene.nodes[node].mesh = loadMesh(model->GetMeshObjectByID(id), id);
      budget.addInstance(scene.meshes[scene.nodes[node].mesh]);
      scene.nodes[node].color = colors.at(id);
    } else if (obj->IsComponentsObject()) {
      auto parts = model->GetComponentsObjectByID(id);
      for (unsigned i = 0; i < parts->GetComponentCount(); i++) {
        auto c = parts->GetComponent(i);
        visit(c->GetObjectResource(), node,
              c->HasTransform() ? transform(c->GetTransform(), unit)
                                : matrix_identity_double4x4);
      }
    } else
      throw std::runtime_error("此 3MF 对象没有受支持的网格表示");
    active.erase(id);
  }
};
} // namespace
void read3MF(MVScene &s, MVJob &j, const std::string &path, bool preview) {
  auto api = CWrapper::loadLibrary();
  auto model = api->CreateModel();
  auto reader = model->QueryReader("3mf");
  reader->SetProgressCallback(
      [](bool *abort, double value, eProgressIdentifier, void *data) {
        auto &job = *static_cast<MVJob *>(data);
        *abort = job.cancelled;
        if (value >= 0)
          job.progress = value * 0.8;
      },
      &j);
  reader->ReadFromFile(path);
  j.check();
  for (unsigned i = 0; i < reader->GetWarningCount(); i++) {
    unsigned code;
    auto warning = reader->GetWarning(i, code);
    auto lower = warning;
    std::transform(lower.begin(), lower.end(), lower.begin(), ::tolower);
    if (lower.find("required extension") != std::string::npos ||
        lower.find("missing object") != std::string::npos)
      throw std::runtime_error(warning);
  }
  const double units[] = {0.001, 1, 10, 25.4, 304.8, 1000};
  double unit = units[int(model->GetUnit())];
  Importer importer{s, j, model, unit, {preview}};
  auto items = model->GetBuildItems();
  while (items->MoveNext()) {
    auto item = items->GetCurrent();
    importer.visit(item->GetObjectResource(), -1,
                   item->HasObjectTransform()
                       ? transform(item->GetObjectTransform(), unit)
                       : matrix_identity_double4x4);
  }
}
