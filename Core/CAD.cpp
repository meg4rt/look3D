#include "Scene.hpp"
#include <BRepMesh_IncrementalMesh.hxx>
#include <BRep_Tool.hxx>
#include <Message_ProgressIndicator.hxx>
#include <NCollection_UtfString.hxx>
#include <Poly_MergeNodesTool.hxx>
#include <Quantity_Color.hxx>
#include <STEPCAFControl_Reader.hxx>
#include <TDF_Tool.hxx>
#include <TDataStd_Name.hxx>
#include <TDocStd_Document.hxx>
#include <TopExp_Explorer.hxx>
#include <TopoDS.hxx>
#include <XCAFDoc_ColorTool.hxx>
#include <XCAFDoc_DocumentTool.hxx>
#include <XCAFDoc_ShapeTool.hxx>
#include <cstring>
#include <fstream>
#include <locale>
#include <strings.h>
namespace {
class Progress : public Message_ProgressIndicator {
  MVJob &job;

public:
  explicit Progress(MVJob &j) : job(j) {}
  Standard_Boolean UserBreak() override { return job.cancelled; }
  void Show(const Message_ProgressScope &, Standard_Boolean) override {
    job.progress = GetPosition();
  }
};
void append(Mesh &mesh, const Handle(Poly_Triangulation) & t,
            const TopLoc_Location &location, bool reversed, MVJob &job) {
  uint32_t offset = uint32_t(mesh.positions.size());
  for (int i = 1; i <= t->NbNodes(); i++) {
    if (i % 65536 == 0)
      job.check();
    auto p = t->Node(i).Transformed(location.Transformation());
    mesh.vertex(p.X(), p.Y(), p.Z());
  }
  for (int i = 1; i <= t->NbTriangles(); i++) {
    if (i % 65536 == 0)
      job.check();
    int a, b, c;
    t->Triangle(i).Get(a, b, c);
    if (reversed)
      std::swap(b, c);
    for (auto k : {a, b, c})
      mesh.indices.push_back(offset + k - 1);
  }
}
std::string labelName(const TDF_Label &label) {
  Handle(TDataStd_Name) name;
  if (label.FindAttribute(TDataStd_Name::GetID(), name))
    return NCollection_Utf8String(name->Get().ToExtString()).ToCString();
  return {};
}
simd_double4x4 matrix(const TopLoc_Location &loc) {
  auto m = matrix_identity_double4x4;
  for (int c = 0; c < 4; c++)
    for (int r = 0; r < 3; r++)
      m.columns[c][r] = loc.Transformation().Value(r + 1, c + 1);
  return m;
}
struct Assembly {
  MVScene &scene;
  MVJob &job;
  Handle(XCAFDoc_ColorTool) colors;
  PreviewBudget &budget;
  std::map<std::string, int> meshes;
  void visit(TDF_Label label, int parent, simd_float4 inherited, int depth) {
    job.check();
    if (depth > 200)
      throw std::runtime_error("STEP 装配层级过深");
    auto definition = label;
    TopLoc_Location location;
    if (XCAFDoc_ShapeTool::IsReference(label)) {
      XCAFDoc_ShapeTool::GetReferredShape(label, definition);
      location = XCAFDoc_ShapeTool::GetLocation(label);
    }
    auto name = labelName(label);
    if (name.empty())
      name = labelName(definition);
    TCollection_AsciiString entry;
    TDF_Tool::Entry(definition, entry);
    Quantity_Color c;
    auto tint = inherited;
    for (auto l : {label, definition}) {
      if (colors->GetColor(l, XCAFDoc_ColorSurf, c) ||
          colors->GetColor(l, XCAFDoc_ColorGen, c)) {
        tint = {float(c.Red()), float(c.Green()), float(c.Blue()), 1};
        break;
      }
    }
    auto node = scene.node(
        name.empty() ? std::string("零件 ") + entry.ToCString() : name, parent,
        matrix(location), -1, tint);
    TDF_LabelSequence children;
    if (XCAFDoc_ShapeTool::GetComponents(definition, children) &&
        children.Length()) {
      for (const auto &child : children)
        visit(child, node, tint, depth + 1);
      return;
    }
    auto found = meshes.find(entry.ToCString());
    if (found != meshes.end()) {
      budget.addInstance(scene.meshes[found->second]);
      scene.nodes[node].mesh = found->second;
      return;
    }
    auto shape = XCAFDoc_ShapeTool::GetShape(definition);
    if (shape.IsNull())
      return;
    Handle(Progress) progress = new Progress(job);
    IMeshTools_Parameters params;
    params.Deflection = budget.enabled ? 0.004 : 0.001;
    params.Relative = true;
    params.Angle = budget.enabled ? 0.45 : 0.25;
    if (!budget.enabled)
      BRepMesh_IncrementalMesh(shape, params, progress->Start());
    job.check();
    int id = int(scene.meshes.size());
    Mesh mesh;
    for (TopExp_Explorer ex(shape, TopAbs_FACE); ex.More(); ex.Next()) {
      job.check();
      auto face = TopoDS::Face(ex.Current());
      if (budget.enabled) {
        BRepMesh_IncrementalMesh mesher(face, params, progress->Start());
        job.check();
      }
      TopLoc_Location loc;
      auto t = BRep_Tool::Triangulation(face, loc);
      if (t.IsNull())
        continue;
      budget.addGeometry(t->NbNodes(), t->NbTriangles());
      auto previous = mesh.indices.size() / 3;
      append(mesh, t, loc, face.Orientation() == TopAbs_REVERSED, job);
      Quantity_Color faceColor;
      if (colors->GetColor(face, XCAFDoc_ColorSurf, faceColor) ||
          colors->GetColor(face, XCAFDoc_ColorGen, faceColor)) {
        mesh.faceColors.resize(previous, 0);
        auto byte = [](double v) {
          return uint32_t(std::clamp(v, 0.0, 1.0) * 255 + 0.5);
        };
        uint32_t rgba = byte(faceColor.Red()) | (byte(faceColor.Green()) << 8) |
                        (byte(faceColor.Blue()) << 16) | 0xff000000u;
        mesh.faceColors.resize(mesh.indices.size() / 3, rgba);
      } else if (!mesh.faceColors.empty())
        mesh.faceColors.resize(mesh.indices.size() / 3, 0);
    }
    if (!mesh.indices.empty()) {
      budget.addInstance(mesh);
      scene.meshes.push_back(std::move(mesh));
      meshes[entry.ToCString()] = id;
      scene.nodes[node].mesh = id;
    }
  }
};
// The binary header is arbitrary (it can even begin with "solid"). Read each
// counted binary domain explicitly; never ask a second reader to guess again.
class STLDomain {
  Poly_MergeNodesTool merge;

public:
  Mesh mesh;
  explicit STLDomain(int estimate) : merge(M_PI / 2, 0, estimate) {
    merge.ChangeOutput().Nullify();
  }
  void triangle(const gp_XYZ (&points)[3]) {
    merge.AddTriangle(points);
    uint32_t indices[3];
    for (int i = 0; i < 3; ++i) {
      indices[i] = merge.ElementNodeIndex(i);
      if (indices[i] == mesh.positions.size())
        mesh.vertex(points[i].X(), points[i].Y(), points[i].Z());
    }
    if (indices[0] != indices[1] && indices[1] != indices[2] &&
        indices[0] != indices[2])
      mesh.indices.insert(mesh.indices.end(), std::begin(indices),
                          std::end(indices));
  }
};
[[noreturn]] void invalidSTL() {
  throw std::runtime_error("STL 文件不完整或格式无效");
}

void storeSolid(MVScene &scene, STLDomain &domain, const std::string &name) {
  if (domain.mesh.indices.empty())
    return;
  const int mesh = static_cast<int>(scene.meshes.size());
  scene.meshes.push_back(std::move(domain.mesh));
  scene.node(name, -1, matrix_identity_double4x4, mesh);
}

void readBinarySTL(std::ifstream &stream, uint64_t fileSize, MVScene &scene,
                   MVJob &job, PreviewBudget &budget, const std::string &name) {
  uint64_t offset = 0;
  while (offset < fileSize) {
    job.check();
    char header[84];
    if (!stream.read(header, sizeof(header)))
      invalidSTL();
    uint32_t count;
    std::memcpy(&count, header + 80, 4);
    const uint64_t blockBytes = 84ull + 50ull * count;
    if (blockBytes > fileSize - offset)
      invalidSTL();
    if (budget.enabled && budget.triangles + count > maxPreviewTriangles)
      previewTooLarge();
    STLDomain domain(static_cast<int>(std::min(count, 1'000'000u)));
    for (uint32_t i = 0; i < count; ++i) {
      if ((i & 4095) == 0) {
        job.check();
        job.progress = double(offset + 84ull + 50ull * i) / fileSize;
      }
      char record[50];
      if (!stream.read(record, sizeof(record)))
        invalidSTL();
      float xyz[9];
      std::memcpy(xyz, record + 12, sizeof(xyz));
      gp_XYZ points[3];
      for (int v = 0; v < 3; ++v)
        points[v].SetCoord(xyz[3 * v], xyz[3 * v + 1], xyz[3 * v + 2]);
      domain.triangle(points);
    }
    budget.triangles += count;
    storeSolid(scene, domain, name);
    offset += blockBytes;
  }
}

bool keyword(const std::string &token, const char *expected) {
  return strcasecmp(token.c_str(), expected) == 0;
}
void expect(std::istream &stream, const char *word) {
  std::string token;
  if (!(stream >> token) || !keyword(token, word))
    invalidSTL();
}
void readTextSTL(std::ifstream &stream, uint64_t fileSize, MVScene &scene,
                 MVJob &job, PreviewBudget &budget,
                 const std::string &filename) {
  stream.imbue(std::locale::classic());
  std::string token, name;
  while (stream >> token) {
    job.check();
    if (!keyword(token, "solid"))
      invalidSTL();
    std::getline(stream, name);
    name.erase(0, name.find_first_not_of(" \t\r"));
    name.erase(name.find_last_not_of(" \t\r") + 1);
    STLDomain domain(1024);
    while (true) {
      if (!(stream >> token))
        invalidSTL();
      if (keyword(token, "endsolid")) {
        std::string endName;
        std::getline(stream, endName);
        break;
      }
      if (!keyword(token, "facet"))
        invalidSTL();
      // The stored normal is advisory. Accept facets both with and without one.
      if (!(stream >> token))
        invalidSTL();
      if (keyword(token, "normal")) {
        double x, y, z;
        if (!(stream >> x >> y >> z >> token))
          invalidSTL();
      }
      if (!keyword(token, "outer"))
        invalidSTL();
      expect(stream, "loop");
      gp_XYZ points[3];
      for (auto &p : points) {
        expect(stream, "vertex");
        double x, y, z;
        if (!(stream >> x >> y >> z))
          invalidSTL();
        p.SetCoord(x, y, z);
      }
      expect(stream, "endloop");
      expect(stream, "endfacet");
      ++budget.triangles;
      if (budget.enabled && budget.triangles > maxPreviewTriangles)
        previewTooLarge();
      if ((budget.triangles & 4095) == 0) {
        job.check();
        job.progress = double(stream.tellg()) / fileSize;
      }
      domain.triangle(points);
    }
    storeSolid(scene, domain, name.empty() ? filename : name);
  }
  if (stream.bad() || !stream.eof())
    invalidSTL();
}
void readSTL(MVScene &scene, MVJob &job, const std::string &path, uint64_t size,
             PreviewBudget &budget) {
  std::ifstream stream(path, std::ios::binary);
  if (!stream)
    throw std::runtime_error("无法打开 STL 文件");
  char header[84]{};
  stream.read(header, sizeof(header));
  auto n = stream.gcount();
  uint32_t count = 0;
  if (n == 84)
    std::memcpy(&count, header + 80, 4);
  bool binary = (n == 84 && 84ull + 50ull * count == size) ||
                std::find(header, header + n, '\0') != header + n;
  stream.clear();
  stream.seekg(0);
  const auto name = std::filesystem::path(path).stem().string();
  if (binary)
    readBinarySTL(stream, size, scene, job, budget, name);
  else
    readTextSTL(stream, size, scene, job, budget, name);
}
} // namespace
void readCAD(MVScene &s, MVJob &j, const std::string &path, bool stl,
             bool preview) {
  Handle(Progress) progress = new Progress(j);
  PreviewBudget budget{preview};
  const auto fileSize = std::filesystem::file_size(path);
  if (preview && fileSize > (stl ? 64ull << 20 : 32ull << 20))
    previewTooLarge();
  if (stl) {
    readSTL(s, j, path, fileSize, budget);
    return;
  }
  STEPCAFControl_Reader reader;
  reader.SetColorMode(true);
  reader.SetNameMode(true);
  if (reader.ReadFile(path.c_str()) != IFSelect_RetDone)
    throw std::runtime_error("STEP 文件无法读取");
  j.check();
  Handle(TDocStd_Document) doc = new TDocStd_Document("BinXCAF");
  XCAFDoc_DocumentTool::SetLengthUnit(doc, 0.001);
  if (reader.NbRootsForTransfer() == 0)
    return;
  if (!reader.Transfer(doc, progress->Start()))
    throw std::runtime_error("STEP 几何转换失败");
  TDF_LabelSequence roots;
  XCAFDoc_DocumentTool::ShapeTool(doc->Main())->GetFreeShapes(roots);
  Assembly assembly{s, j, XCAFDoc_DocumentTool::ColorTool(doc->Main()), budget};
  for (const auto &root : roots)
    assembly.visit(root, -1, defaultColor, 0);
}
