#pragma once
#include <simd/simd.h>
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct MVJob MVJob;
typedef struct MVScene MVScene;
typedef struct {
  const simd_float3 *positions;
  const uint32_t *indices;
  const uint32_t
      *faceColors; // RGBA8 per triangle; zero inherits the instance color.
  int32_t vertexCount, indexCount;
  simd_double3 origin;
} MVMeshView;
typedef struct {
  simd_double3 minimum, maximum;
} MVBounds;
typedef struct {
  const char *name;
  int32_t parent, mesh;
  simd_double4x4 local;
  simd_float4 color;
  uint32_t modelResourceID; // Original object ID within its 3MF model part.
  bool hasMaterialColor;
} MVNodeView;
MVJob *mvJobCreate(void);
void mvJobCancel(MVJob *job);
void mvJobFree(MVJob *job);
double mvProgress(const MVJob *job);
// Returned scene owns all borrowed buffers and UTF-8 strings until mvSceneFree.
MVScene *mvLoad(MVJob *job, const char *path, bool preview);
bool mvExceededPreviewLimit(const MVJob *job);
const char *mvError(const MVJob *job);
void mvSceneFree(MVScene *scene);
MVBounds mvBounds(const MVScene *scene);
int32_t mvMeshCount(const MVScene *scene);
int32_t mvNodeCount(const MVScene *scene);
MVMeshView mvMesh(const MVScene *scene, int32_t index);
MVNodeView mvNode(const MVScene *scene, int32_t index);
#ifdef __cplusplus
}
#endif
