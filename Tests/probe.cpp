#include "ModelBridge.h"
#include <chrono>
#include <cmath>
#include <iostream>
#include <sys/resource.h>
#include <vector>
int main(int argc, char **argv) {
  if (argc < 2 || argc > 3)
    return 2;
  auto start = std::chrono::steady_clock::now();
  auto *job = mvJobCreate();
  auto *scene =
      mvLoad(job, argv[1], argc == 3 && std::string(argv[2]) == "--preview");
  if (!scene) {
    std::cerr << mvError(job) << "\n";
    mvJobFree(job);
    return 1;
  }
  long long triangles = 0, roots = 0;
  const auto bounds = mvBounds(scene);
  auto lo = bounds.minimum, hi = bounds.maximum;
  for (int i = 0; i < mvNodeCount(scene); i++) {
    auto n = mvNode(scene, i);
    if (n.parent < 0)
      roots++;
    if (n.mesh < 0)
      continue;
    auto m = mvMesh(scene, n.mesh);
    triangles += m.indexCount / 3;
  }
  if (argc == 3 && std::string(argv[2]) == "--check-box") {
    const auto m = mvMesh(scene, 0);
    for (int i = 0; i < m.indexCount; i += 3) {
      auto a = m.positions[m.indices[i]], b = m.positions[m.indices[i + 1]],
           c = m.positions[m.indices[i + 2]];
      if (simd_dot(simd_cross(b - a, c - a),
                   (a + b + c) / 3.f - __builtin_convertvector(
                                           (simd_double3{1, 1.5, 2} - m.origin),
                                           simd_float3)) <= 0) {
        std::cerr << "Inward box face";
        return 1;
      }
    }
  }
  rusage usage{};
  getrusage(RUSAGE_SELF, &usage);
  std::cout << "RESULT " << roots << " " << mvNodeCount(scene) << " "
            << mvMeshCount(scene) << " " << triangles << " "
            << std::chrono::duration<double>(std::chrono::steady_clock::now() -
                                             start)
                   .count()
            << " " << usage.ru_maxrss / 1048576 << " " << (hi - lo).x << " "
            << (hi - lo).y << " " << (hi - lo).z << "\n";
  mvSceneFree(scene);
  mvJobFree(job);
}
