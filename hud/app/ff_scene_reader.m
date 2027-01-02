#import "ff_scene_reader.h"
#import "ff_proc_mem.h"
#import <math.h>
#import <pthread.h>
#import <stdatomic.h>
#import <stdio.h>
#import <string.h>
#import <time.h>
#import <unistd.h>

typedef struct {
    float x, y, z, w;
} FFVec4;

typedef struct {
    FFVec4 pos;
    FFVec4 rot;
    FFVec4 scale;
} FFTransformNode; // 48 bytes

typedef struct {
    float m[16];
} FFMat4;

#define FF_MAX_ICEWALLS 48

typedef struct {
    FFVec3 center;
    FFVec4 rot;
    FFVec3 halfExtents;
} FFIceWallOBB;

static BOOL gFOVModified = NO;
static float gOriginalFOV = 60.0f;
static uint32_t gSceneResetGen = 1;
static pid_t gSceneActivePID = -1;
static BOOL gAimTargetActive = NO;

#pragma mark - Math Helpers

static inline FFVec3 FFV3Add(FFVec3 a, FFVec3 b) {
    return (FFVec3){a.x + b.x, a.y + b.y, a.z + b.z};
}

static inline FFVec3 FFV3Sub(FFVec3 a, FFVec3 b) {
    return (FFVec3){a.x - b.x, a.y - b.y, a.z - b.z};
}

static inline float FFV3Dist(FFVec3 a, FFVec3 b) {
    FFVec3 d = FFV3Sub(a, b);
    return sqrtf(d.x * d.x + d.y * d.y + d.z * d.z);
}

static inline float FFV3LenSq(FFVec3 v) {
    return v.x * v.x + v.y * v.y + v.z * v.z;
}

static inline float FFV3Len(FFVec3 v) {
    return sqrtf(FFV3LenSq(v));
}

static inline double FFNowSeconds(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static inline FFVec3 FFRotateByQuat(FFVec4 q, FFVec3 v) {
    float x2 = q.x + q.x, y2 = q.y + q.y, z2 = q.z + q.z;
    float xx = q.x * x2, yy = q.y * y2, zz = q.z * z2;
    float xy = q.x * y2, xz = q.x * z2, yz = q.y * z2;
    float wx = q.w * x2, wy = q.w * y2, wz = q.w * z2;
    return (FFVec3){
        (1.0f - (yy + zz)) * v.x + (xy - wz) * v.y + (xz + wy) * v.z,
        (xy + wz) * v.x + (1.0f - (xx + zz)) * v.y + (yz - wx) * v.z,
        (xz - wy) * v.x + (yz + wx) * v.y + (1.0f - (xx + yy)) * v.z,
    };
}

typedef FFVec4 FFQuat;

static inline FFVec3 FFCross(FFVec3 a, FFVec3 b) {
    return (FFVec3){
        a.y * b.z - a.z * b.y,
        a.z * b.x - a.x * b.z,
        a.x * b.y - a.y * b.x,
    };
}

static inline FFQuat FFLookRotationQuat(FFVec3 forward) {
    float flen = FFV3Len(forward);
    if (!isfinite(flen) || flen < 1e-6f) return (FFQuat){0.0f, 0.0f, 0.0f, 1.0f};
    FFVec3 f = {forward.x / flen, forward.y / flen, forward.z / flen};
    FFVec3 up = (fabsf(f.x) < 1e-4f && fabsf(f.z) < 1e-4f)
        ? (FFVec3){1.0f, 0.0f, 0.0f} : (FFVec3){0.0f, 1.0f, 0.0f};
    FFVec3 r = FFCross(up, f);
    float rlen = FFV3Len(r);
    if (!isfinite(rlen) || rlen < 1e-6f) return (FFQuat){0.0f, 0.0f, 0.0f, 1.0f};
    r.x /= rlen; r.y /= rlen; r.z /= rlen;
    FFVec3 u = FFCross(f, r);

    float m00 = r.x, m01 = u.x, m02 = f.x;
    float m10 = r.y, m11 = u.y, m12 = f.y;
    float m20 = r.z, m21 = u.z, m22 = f.z;
    float trace = m00 + m11 + m22;
    FFQuat q = {0.0f, 0.0f, 0.0f, 1.0f};
    if (trace > 0.0f) {
        float s = sqrtf(trace + 1.0f) * 2.0f;
        q.w = 0.25f * s;
        q.x = (m21 - m12) / s;
        q.y = (m02 - m20) / s;
        q.z = (m10 - m01) / s;
    } else if (m00 > m11 && m00 > m22) {
        float s = sqrtf(1.0f + m00 - m11 - m22) * 2.0f;
        q.w = (m21 - m12) / s;
        q.x = 0.25f * s;
        q.y = (m01 + m10) / s;
        q.z = (m02 + m20) / s;
    } else if (m11 > m22) {
        float s = sqrtf(1.0f + m11 - m00 - m22) * 2.0f;
        q.w = (m02 - m20) / s;
        q.x = (m01 + m10) / s;
        q.y = 0.25f * s;
        q.z = (m12 + m21) / s;
    } else {
        float s = sqrtf(1.0f + m22 - m00 - m11) * 2.0f;
        q.w = (m10 - m01) / s;
        q.x = (m02 + m20) / s;
        q.y = (m12 + m21) / s;
        q.z = 0.25f * s;
    }
    float qlen = sqrtf(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
    if (isfinite(qlen) && qlen > 1e-6f) {
        q.x /= qlen; q.y /= qlen; q.z /= qlen; q.w /= qlen;
    } else {
        q = (FFQuat){0.0f, 0.0f, 0.0f, 1.0f};
    }
    return q;
}

static inline FFVec3 FFRotateByQuatConj(FFVec4 q, FFVec3 v) {
    FFVec4 qc = {-q.x, -q.y, -q.z, q.w};
    return FFRotateByQuat(qc, v);
}

static inline FFMat4 FFMat4Mul(const FFMat4 *a, const FFMat4 *b) {
    // Unity Matrix4x4 is column-major (m[col*4 + row])
    FFMat4 r = {0};
    for (int col = 0; col < 4; ++col) {
        for (int row = 0; row < 4; ++row) {
            r.m[col * 4 + row] =
                a->m[0 * 4 + row] * b->m[col * 4 + 0] +
                a->m[1 * 4 + row] * b->m[col * 4 + 1] +
                a->m[2 * 4 + row] * b->m[col * 4 + 2] +
                a->m[3 * 4 + row] * b->m[col * 4 + 3];
        }
    }
    return r;
}

static void FFSanitizePoseBones(FFVec3 rootWorld,
                                FFVec3 posePos[FFBoneCount],
                                BOOL poseValid[FFBoneCount]) {
    if (!isfinite(rootWorld.x) || !isfinite(rootWorld.y) || !isfinite(rootWorld.z)) return;
    BOOL hasHips = poseValid[FFBoneHips] &&
                   isfinite(posePos[FFBoneHips].x) &&
                   FFV3LenSq(posePos[FFBoneHips]) > 0.25f &&
                   FFV3Dist(posePos[FFBoneHips], rootWorld) <= 1.35f;
    FFVec3 hipsPos = hasHips ? posePos[FFBoneHips] : rootWorld;
    for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
        if (!poseValid[b]) continue;
        FFVec3 bp = posePos[b];
        if (!isfinite(bp.x) || !isfinite(bp.y) || !isfinite(bp.z) || FFV3LenSq(bp) <= 0.25f) {
            poseValid[b] = NO;
            continue;
        }
        float dRoot = FFV3Dist(bp, rootWorld);
        float dHips = FFV3Dist(bp, hipsPos);
        if (!isfinite(dRoot) || !isfinite(dHips) ||
            dRoot > 1.65f || dHips > 1.25f ||
            fabsf(bp.y - rootWorld.y) > 2.20f) {
            poseValid[b] = NO;
        }
    }
}

static BOOL FFProjectWorldToScreen(const FFMat4 *vp,
                                   FFVec3 world,
                                   CGSize screenPts,
                                   CGPoint *outPt,
                                   float *outClipW) {
    // Column-major matrix * column vector
    float cx = vp->m[0] * world.x + vp->m[4] * world.y + vp->m[8]  * world.z + vp->m[12];
    float cy = vp->m[1] * world.x + vp->m[5] * world.y + vp->m[9]  * world.z + vp->m[13];
    float cw = vp->m[3] * world.x + vp->m[7] * world.y + vp->m[11] * world.z + vp->m[15];
    if (outClipW) *outClipW = cw;
    if (cw < 0.12f) return NO;
    float invW = 1.0f / cw;
    float ndcX = cx * invW;
    float ndcY = cy * invW;
    // UIKit / CoreGraphics origin is top-left (y down); OpenGL/Unity NDC y is up (+1 top, -1 bottom)
    CGFloat sx = (ndcX * 0.5f + 0.5f) * screenPts.width;
    CGFloat sy = (0.5f - ndcY * 0.5f) * screenPts.height;
    if (!isfinite(sx) || !isfinite(sy)) return NO;
    if (outPt) *outPt = CGPointMake(sx, sy);
    return YES;
}

/// Ray-OBB intersection test: returns YES if segment [camPos -> targetPos] hits the oriented box.
static BOOL FFSegmentIntersectsOBB(FFVec3 camPos, FFVec3 targetPos, const FFIceWallOBB *obb) {
    FFVec3 seg = FFV3Sub(targetPos, camPos);
    FFVec3 relStart = FFRotateByQuatConj(obb->rot, FFV3Sub(camPos, obb->center));
    FFVec3 relDir = FFRotateByQuatConj(obb->rot, seg);

    float tMin = 0.02f;
    float tMax = 0.97f;
    const float *s = &relStart.x;
    const float *d = &relDir.x;
    const float *e = &obb->halfExtents.x;

    for (int axis = 0; axis < 3; ++axis) {
        if (fabsf(d[axis]) < 1e-6f) {
            if (s[axis] < -e[axis] || s[axis] > e[axis]) return NO;
        } else {
            float invD = 1.0f / d[axis];
            float t1 = (-e[axis] - s[axis]) * invD;
            float t2 = ( e[axis] - s[axis]) * invD;
            if (t1 > t2) { float tmp = t1; t1 = t2; t2 = tmp; }
            if (t1 > tMin) tMin = t1;
            if (t2 < tMax) tMax = t2;
            if (tMin > tMax) return NO;
        }
    }
    return tMin <= tMax && tMax >= 0.02f && tMin <= 0.97f;
}

#pragma mark - IL2CPP Object & Transform Readers

static NSString *FFReadObjClassName(uint64_t obj, const FFGameOffsets *off);
static uint64_t FFReadValidObjectKlass(uint64_t obj);

static inline uint64_t FFStripTBI(uint64_t p) {
    return ((p & (UINT64_C(1) << 55)) != 0) ? 0ULL : (p & 0x0000ffffffffffffULL);
}

static BOOL FFIsUserPtr(uint64_t p) {
    p = FFStripTBI(p);
    return p >= 0x100000000ULL && p < 0x0000800000000000ULL && (p & 3ULL) == 0;
}

static BOOL FFIsKlassPtr(uint64_t p) {
    p = FFStripTBI(p);
    return p >= 0x100000000ULL && p < 0x0000800000000000ULL && (p & 7ULL) == 0;
}

static BOOL FFIsCStringPtr(uint64_t p) {
    p = FFStripTBI(p);
    return p >= 0x100000000ULL && p < 0x0000800000000000ULL;
}

static BOOL FFProcReadU64Resilient(uint64_t va, uint64_t *outVal);

static BOOL FFReadKlassNameCStr(uint64_t klass, const FFGameOffsets *off, char *outBuf, size_t maxBytes) {
    if (!outBuf || maxBytes < 2) return NO;
    outBuf[0] = '\0';
    if (!FFIsKlassPtr(klass) || !off) return NO;
    uint64_t namePtr = 0;
    if (!FFProcReadU64Resilient(klass + off->il2cppClassNameOffset, &namePtr)) return NO;
    namePtr = FFStripTBI(namePtr);
    if (!FFIsCStringPtr(namePtr)) return NO;
    return FFProcReadCString(namePtr, outBuf, maxBytes) && outBuf[0] != '\0';
}

static uint32_t FFUnityInstanceHash(int32_t instanceID) {
    uint32_t u = (uint32_t)instanceID;
    uint32_t w8 = (u + (u << 12)) + 0x7ed55d16U;
    w8 = w8 ^ (w8 >> 19);
    w8 = w8 ^ 0xc761c23cU;
    w8 = w8 + (w8 << 5);
    uint32_t w9 = w8 + 0xe9f8cc1dU;
    uint32_t w10 = 0xaccf6200U + (w8 << 9);
    w8 = w9 ^ w10;
    w8 = (w8 + (w8 << 3)) + 0xfd7046c5U;
    w8 = w8 ^ (w8 >> 16);
    return w8 ^ 0xb55a4f09U;
}

static uint64_t FFResolveUnityObjectByInstanceID(const FFTargetProcessInfo *pi,
                                                 const FFGameOffsets *off,
                                                 int32_t instanceID) {
    if (!pi || !pi->unityFrameworkBase || !off || instanceID == 0) return 0;
    uint8_t flag = off->instanceIdFlagRVA ? FFProcReadU8(pi->unityFrameworkBase + off->instanceIdFlagRVA) : 0;
    uint32_t h = FFUnityInstanceHash(instanceID);
    uint32_t wantTag = h & 0xfffffffcU;

    if (flag == 1 && off->instanceIdOpenHashRVA) {
        uint64_t tbl = FFProcReadU64(pi->unityFrameworkBase + off->instanceIdOpenHashRVA);
        if (!FFIsUserPtr(tbl)) return 0;
        uint64_t buckets = FFProcReadU64(tbl);
        uint32_t mask = FFProcReadU32(tbl + 8);
        if (!FFIsUserPtr(buckets) || mask == 0) return 0;

        uint32_t byteOff = h & mask;
        uint32_t step = 0x10;
        for (int probe = 0; probe < 128; ++probe) {
            uint64_t entryAddr = buckets + byteOff;
            uint32_t e[2] = {0};
            if (!FFProcMemRead(entryAddr, e, sizeof(e))) break;
            if (e[0] == wantTag && (int32_t)e[1] == instanceID) {
                return FFProcReadU64(entryAddr + 8);
            }
            if ((int32_t)e[0] == -1) break;
            byteOff = (byteOff + step) & mask;
            step += 0x10;
        }
    } else if (off->instanceIdTreeRVA) {
        uint64_t tbl = FFProcReadU64(pi->unityFrameworkBase + off->instanceIdTreeRVA);
        if (!FFIsUserPtr(tbl)) return 0;
        uint64_t buckets = FFProcReadU64(tbl);
        uint32_t mask = FFProcReadU32(tbl + 8);
        if (!FFIsUserPtr(buckets) || mask == 0) return 0;

        uint32_t offUnits = h & mask;
        uint32_t step = 8;
        for (int probe = 0; probe < 128; ++probe) {
            uint64_t entryAddr = buckets + (uint64_t)offUnits * 3ULL;
            uint32_t e[3] = {0};
            if (!FFProcMemRead(entryAddr, e, sizeof(e))) break;
            if (e[0] == wantTag && (int32_t)e[2] == instanceID) {
                return FFProcReadU64(entryAddr + 0x10);
            }
            if ((int32_t)e[0] == -1) break;
            offUnits = (offUnits + step) & mask;
            step += 8;
        }
    }
    return 0;
}

static BOOL FFProcReadU64Resilient(uint64_t va, uint64_t *outVal) {
    if (!outVal) return NO;
    *outVal = 0;
    if (!FFIsUserPtr(va)) return NO;
    FFMemReadStatus st = FFMemReadOK;
    uint64_t val = 0, pte = 0;
    if (FFProcMemReadU64Status(va, &val, &st, &pte)) {
        *outVal = val;
        return YES;
    }
    if (st == FFMemReadErrPTENotResident || st == FFMemReadErrPAPT) {
        FFProcMemFlushTLB();
        if (FFProcMemReadU64Status(va, &val, &st, &pte)) {
            *outVal = val;
            return YES;
        }
    }
    return NO;
}

static int FFIsKlassSubclassOfState(uint64_t klass, uint64_t targetCls) {
    klass = FFStripTBI(klass);
    targetCls = FFStripTBI(targetCls);
    if (!FFIsUserPtr(klass) || !FFIsUserPtr(targetCls)) return -1;
    if (klass == targetCls) return 1;
    uint8_t kDepth = 0, tDepth = 0;
    if (!FFProcMemRead(klass + 0x130, &kDepth, 1) || !FFProcMemRead(targetCls + 0x130, &tDepth, 1)) {
        FFProcMemFlushTLB();
        if (!FFProcMemRead(klass + 0x130, &kDepth, 1) || !FFProcMemRead(targetCls + 0x130, &tDepth, 1)) {
            return -1;
        }
    }
    if (tDepth == 0 || kDepth == 0 || tDepth > 32 || kDepth > 32) return -1;
    if (kDepth < tDepth) return 0;
    uint64_t th = 0;
    if (!FFProcReadU64Resilient(klass + 0xc8, &th)) return -1;
    th = FFStripTBI(th);
    if (!FFIsUserPtr(th)) return -1;
    uint64_t anc = 0;
    if (!FFProcReadU64Resilient(th + ((uint64_t)tDepth - 1ULL) * 8ULL, &anc)) return -1;
    anc = FFStripTBI(anc);
    return (anc == targetCls) ? 1 : 0;
}

#define FF_TF_ACCESS_CACHE_CAP 64
#define FF_TF_NODE_CACHE_CAP   1024 // power of 2

typedef struct {
    uint64_t tfAccess;
    uint64_t matrixArray;
    uint64_t parentArray;
    uint32_t frameId;
} FFTfAccessCacheEntry;

typedef struct {
    uint64_t tfAccess;
    int32_t index;
    uint32_t frameId;
    FFTransformNode node;
    int32_t parentIdx;
} FFTfNodeCacheEntry;

static uint32_t gTfCacheFrame = 1;
static FFTfAccessCacheEntry gTfAccessCache[FF_TF_ACCESS_CACHE_CAP];
static FFTfNodeCacheEntry gTfNodeCache[FF_TF_NODE_CACHE_CAP];

static void FFTfBeginFrameCache(void) {
    gTfCacheFrame++;
    if (gTfCacheFrame == 0) {
        gTfCacheFrame = 1;
        memset(gTfAccessCache, 0, sizeof(gTfAccessCache));
        memset(gTfNodeCache, 0, sizeof(gTfNodeCache));
    }
}

static BOOL FFTfLookupArrays(uint64_t tfAccess, uint64_t *outMatArr, uint64_t *outParentArr) {
    uint32_t slot = (uint32_t)((tfAccess >> 4) & (FF_TF_ACCESS_CACHE_CAP - 1));
    for (uint32_t step = 0; step < 8; ++step) {
        FFTfAccessCacheEntry *e = &gTfAccessCache[(slot + step) & (FF_TF_ACCESS_CACHE_CAP - 1)];
        if (e->frameId == gTfCacheFrame && e->tfAccess == tfAccess) {
            *outMatArr = e->matrixArray;
            *outParentArr = e->parentArray;
            return YES;
        }
    }
    struct {
        uint64_t matrixArray;
        uint64_t parentArray;
    } pair = {0, 0};
    if (!FFProcMemRead(tfAccess + 0x18, &pair, sizeof(pair))) {
        return NO;
    }
    if (!FFIsUserPtr(pair.matrixArray) || !FFIsUserPtr(pair.parentArray)) return NO;

    for (uint32_t step = 0; step < 8; ++step) {
        FFTfAccessCacheEntry *e = &gTfAccessCache[(slot + step) & (FF_TF_ACCESS_CACHE_CAP - 1)];
        if (e->frameId != gTfCacheFrame || step == 7) {
            e->frameId = gTfCacheFrame;
            e->tfAccess = tfAccess;
            e->matrixArray = pair.matrixArray;
            e->parentArray = pair.parentArray;
            break;
        }
    }
    *outMatArr = pair.matrixArray;
    *outParentArr = pair.parentArray;
    return YES;
}

static BOOL FFTfReadCachedNode(uint64_t tfAccess,
                               uint64_t matrixArray,
                               uint64_t parentArray,
                               int32_t idx,
                               FFTransformNode *outNode,
                               int32_t *outParentIdx) {
    uint64_t h = tfAccess ^ ((uint64_t)(uint32_t)idx * 0x9e3779b97f4a7c15ULL);
    uint32_t baseSlot = (uint32_t)(h ^ (h >> 32)) & (FF_TF_NODE_CACHE_CAP - 1);
    for (uint32_t step = 0; step < 4; ++step) {
        FFTfNodeCacheEntry *e = &gTfNodeCache[(baseSlot + step) & (FF_TF_NODE_CACHE_CAP - 1)];
        if (e->frameId == gTfCacheFrame && e->tfAccess == tfAccess && e->index == idx) {
            *outNode = e->node;
            *outParentIdx = e->parentIdx;
            return YES;
        }
    }

    FFTransformNode node = {0};
    int32_t pIdx = -1;
    if (!FFProcMemRead(matrixArray + (uint64_t)idx * sizeof(FFTransformNode), &node, sizeof(node)) ||
        !FFProcMemRead(parentArray + (uint64_t)idx * 4ULL, &pIdx, sizeof(pIdx))) {
        return NO;
    }

    FFTfNodeCacheEntry *dst = &gTfNodeCache[baseSlot];
    for (uint32_t step = 0; step < 4; ++step) {
        FFTfNodeCacheEntry *e = &gTfNodeCache[(baseSlot + step) & (FF_TF_NODE_CACHE_CAP - 1)];
        if (e->frameId != gTfCacheFrame) {
            dst = e;
            break;
        }
    }
    dst->frameId = gTfCacheFrame;
    dst->tfAccess = tfAccess;
    dst->index = idx;
    dst->node = node;
    dst->parentIdx = pIdx;

    *outNode = node;
    *outParentIdx = pIdx;
    return YES;
}

static BOOL FFReadHierarchyIndexWorldPos(uint64_t tfAccess,
                                           int32_t index,
                                           FFVec3 *outPos) {
    if (!FFIsUserPtr(tfAccess) || index < 0 || index > 65536) return NO;

    uint64_t matrixArray = 0, parentArray = 0;
    if (!FFTfLookupArrays(tfAccess, &matrixArray, &parentArray)) return NO;

    FFTransformNode node = {0};
    int32_t parentIdx = -1;
    if (!FFTfReadCachedNode(tfAccess, matrixArray, parentArray, index, &node, &parentIdx)) {
        return NO;
    }
    FFVec3 pos = {node.pos.x, node.pos.y, node.pos.z};

    for (int depth = 0; depth < 32 && parentIdx >= 0 && parentIdx < 65536; ++depth) {
        FFTransformNode pnode = {0};
        int32_t nextParent = -1;
        if (!FFTfReadCachedNode(tfAccess, matrixArray, parentArray, parentIdx, &pnode, &nextParent)) {
            return NO;
        }
        FFVec3 scaled = {pos.x * pnode.scale.x, pos.y * pnode.scale.y, pos.z * pnode.scale.z};
        FFVec3 rotated = FFRotateByQuat(pnode.rot, scaled);
        pos.x = rotated.x + pnode.pos.x;
        pos.y = rotated.y + pnode.pos.y;
        pos.z = rotated.z + pnode.pos.z;

        parentIdx = nextParent;
    }
    if (!isfinite(pos.x) || !isfinite(pos.y) || !isfinite(pos.z)) return NO;
    *outPos = pos;
    return YES;
}

static BOOL FFReadNativeTransformWorldPos(uint64_t nativeTf,
                                          const FFGameOffsets *off,
                                          FFVec3 *outPos) {
    if (!FFIsUserPtr(nativeTf)) return NO;
    uint64_t tfAccess = FFProcReadU64(nativeTf + off->transformDataOffset);
    int32_t index = FFProcReadS32(nativeTf + off->transformIndexOffset);
    return FFReadHierarchyIndexWorldPos(tfAccess, index, outPos);
}

static uint64_t FFExtractNativeTransformPtr(uint64_t objOrTransformPtr,
                                            const FFGameOffsets *off) {
    if (!FFIsUserPtr(objOrTransformPtr)) return 0;

    static uint32_t sTfResetGen = 0;
    static pid_t sTfPID = -1;
    static uint64_t sTransformKlass = 0;
    static uint64_t sNonTransformKlass = 0;
    if (sTfResetGen != gSceneResetGen || sTfPID != gSceneActivePID) {
        sTfResetGen = gSceneResetGen;
        sTfPID = gSceneActivePID;
        sTransformKlass = 0;
        sNonTransformKlass = 0;
    }

    uint64_t tfPtr = objOrTransformPtr;
    uint64_t klass = FFProcReadU64(tfPtr);
    if (!FFIsUserPtr(klass)) return 0;

    BOOL isTransform = NO;
    if (klass == sTransformKlass) {
        isTransform = YES;
    } else if (klass != sNonTransformKlass) {
        char cname[32] = {0};
        FFReadKlassNameCStr(klass, off, cname, sizeof(cname));
        if (strcmp(cname, "Transform") == 0) {
            sTransformKlass = klass;
            isTransform = YES;
        } else if (cname[0]) {
            sNonTransformKlass = klass;
        }
    }
    if (!isTransform) {
        // TransformNode / ADMNGLOGIDL wraps UnityEngine.Transform at +0x10
        tfPtr = FFProcReadU64(tfPtr + off->transformNodeTransformOffset);
        if (!FFIsUserPtr(tfPtr)) return 0;
    }

    // UnityEngine.Transform->m_CachedPtr (+0x10) -> C++ Unity::Transform
    return FFProcReadU64(tfPtr + 0x10);
}

static BOOL FFReadTransformHierarchyRef(uint64_t objOrTransformPtr,
                                        const FFGameOffsets *off,
                                        uint64_t *outTfAccess,
                                        int32_t *outIndex) {
    uint64_t nativeTf = FFExtractNativeTransformPtr(objOrTransformPtr, off);
    if (!FFIsUserPtr(nativeTf)) return NO;
    uint64_t tfAccess = FFProcReadU64(nativeTf + off->transformDataOffset);
    int32_t index = FFProcReadS32(nativeTf + off->transformIndexOffset);
    if (!FFIsUserPtr(tfAccess) || index < 0 || index > 65536) return NO;
    if (outTfAccess) *outTfAccess = tfAccess;
    if (outIndex) *outIndex = index;
    return YES;
}

static BOOL FFReadTransformWorldPos(uint64_t objOrTransformPtr,
                                    const FFGameOffsets *off,
                                    FFVec3 *outPos) {
    uint64_t nativeTf = FFExtractNativeTransformPtr(objOrTransformPtr, off);
    return FFReadNativeTransformWorldPos(nativeTf, off, outPos);
}

static BOOL FFReadComponentWorldPos(uint64_t componentPtr,
                                    const FFGameOffsets *off,
                                    FFVec3 *outPos) {
    uint64_t nativeComp = FFProcReadU64(componentPtr + 0x10);
    if (!FFIsUserPtr(nativeComp)) return NO;
    uint64_t gameObj = FFProcReadU64(nativeComp + 0x30);
    if (!FFIsUserPtr(gameObj)) return NO;
    uint64_t compContainer = FFProcReadU64(gameObj + 0x30);
    if (!FFIsUserPtr(compContainer)) return NO;
    uint64_t compEntry = FFProcReadU64(compContainer + 0x8);
    if (!FFIsUserPtr(compEntry)) return NO;
    if (FFProcReadU32(compEntry + 0x20) != 2) return NO; // ClassID 2 = Transform
    uint64_t nativeTf = FFProcReadU64(compEntry + 0x28);
    return FFReadNativeTransformWorldPos(nativeTf, off, outPos);
}

static BOOL FFIsPlayerObject(uint64_t objPtr,
                             uint64_t playerRootCls,
                             pid_t gamePID,
                             const FFGameOffsets *off) {
    if (!FFIsUserPtr(objPtr)) return NO;
    uint64_t klass = 0;
    if (!FFProcReadU64Resilient(objPtr, &klass) || !FFIsUserPtr(klass)) return NO;

    static pid_t sCachedPID = -1;
    static uint64_t sPlayerRootKlass = 0;
    static uint64_t sPlayerKlasses[24] = {0};
    static uint64_t sBadKlasses[256] = {0};
    static int sBadNext = 0;

    if (gamePID != sCachedPID) {
        sCachedPID = gamePID;
        sPlayerRootKlass = 0;
        memset(sPlayerKlasses, 0, sizeof(sPlayerKlasses));
        memset(sBadKlasses, 0, sizeof(sBadKlasses));
        sBadNext = 0;
    }
    if (FFIsUserPtr(playerRootCls) && sPlayerRootKlass != playerRootCls) {
        sPlayerRootKlass = playerRootCls;
        memset(sBadKlasses, 0, sizeof(sBadKlasses));
        sBadNext = 0;
    }

    for (int i = 0; i < 24; ++i) {
        if (sPlayerKlasses[i] == klass) return YES;
    }
    for (int i = 0; i < 256; ++i) {
        if (sBadKlasses[i] == klass) return NO;
    }

    char cname[48] = {0};
    FFReadKlassNameCStr(klass, off, cname, sizeof(cname));

    if (cname[0] && strstr(cname, "Watching") != NULL) {
        sBadKlasses[sBadNext & 255] = klass;
        sBadNext++;
        return NO;
    }

    int subState = -1;
    BOOL matched = NO;
    if (FFIsUserPtr(sPlayerRootKlass)) {
        subState = FFIsKlassSubclassOfState(klass, sPlayerRootKlass);
        matched = (subState == 1);
    } else if (cname[0]) {
        if (strstr(cname, "Player") != NULL || strcmp(cname, "AFJJDJHACFN") == 0) {
            uint8_t depth = 0;
            uint64_t th = 0;
            if (FFProcMemRead(klass + 0x130, &depth, 1) && depth > 0 && depth <= 16 &&
                FFProcReadU64Resilient(klass + 0xc8, &th) && FFIsUserPtr(th)) {
                BOOL allAncReadOK = YES;
                for (uint8_t d = 0; d < depth; ++d) {
                    uint64_t anc = 0;
                    if (!FFProcReadU64Resilient(th + (uint64_t)d * 8ULL, &anc) || !FFIsUserPtr(anc)) {
                        allAncReadOK = NO;
                        break;
                    }
                    uint64_t apName = 0, apNs = 0;
                    char anm[24] = {0}, ans[24] = {0};
                    if (!FFProcReadU64Resilient(anc + off->il2cppClassNameOffset, &apName) ||
                        !FFProcReadU64Resilient(anc + off->il2cppClassNameOffset + 8, &apNs)) {
                        allAncReadOK = NO;
                        break;
                    }
                    if (FFIsCStringPtr(apName)) FFProcReadCString(apName, anm, sizeof(anm));
                    if (FFIsCStringPtr(apNs)) FFProcReadCString(apNs, ans, sizeof(ans));
                    if (strcmp(anm, "Player") == 0 && strcmp(ans, "COW.GamePlay") == 0) {
                        sPlayerRootKlass = anc;
                        matched = YES;
                        break;
                    }
                }
                if (allAncReadOK && !matched) subState = 0;
            } else if (strcmp(cname, "Player") == 0 || strcmp(cname, "PlayerSocial") == 0 ||
                       strcmp(cname, "PlayerNetwork") == 0 || strcmp(cname, "Player_TrainingHumanTarget") == 0) {
                matched = YES;
            }
        } else {
            subState = 0;
        }
    }

    if (matched) {
        for (int i = 0; i < 24; ++i) {
            if (sPlayerKlasses[i] == 0) {
                sPlayerKlasses[i] = klass;
                break;
            }
        }
        return YES;
    }

    // Only cache negative result when class reads actually succeeded without transient PTE faults
    if (subState == 0) {
        sBadKlasses[sBadNext & 255] = klass;
        sBadNext++;
    }
    return NO;
}

static BOOL FFReadPRIDataInt32(uint64_t priPool, uint32_t keyIndex, const FFGameOffsets *off, int32_t *outVal) {
    if (!FFIsUserPtr(priPool)) return NO;
    uint64_t datasArr = FFProcReadU64(priPool + off->priDataPoolDatasOffset);
    if (!FFIsUserPtr(datasArr)) return NO;
    uint32_t arrLen = FFProcReadU32(datasArr + 0x18);
    if (keyIndex >= arrLen || arrLen > 1024) return NO;
    uint64_t item = FFProcReadU64(datasArr + 0x20 + (uint64_t)keyIndex * 8ULL);
    if (!FFIsUserPtr(item)) return NO;
    *outVal = FFProcReadS32(item + off->priDataValueOffset);
    return YES;
}

static void FFCollectPlayersFromList(uint64_t listObj,
                                     uint64_t playerRootCls,
                                     pid_t gamePID,
                                     const FFGameOffsets *off,
                                     uint64_t *outArr,
                                     int *ioCount,
                                     int maxOut) {
    if (!FFIsUserPtr(listObj) || *ioCount >= maxOut) return;
    uint64_t items = FFProcReadU64(listObj + 0x10);
    int32_t size = FFProcReadS32(listObj + 0x18);
    if (!FFIsUserPtr(items) || size <= 0 || size > 256) return;
    uint32_t cap = FFProcReadU32(items + 0x18);
    if ((uint32_t)size > cap) size = (int32_t)cap;

    for (int32_t i = 0; i < size && *ioCount < maxOut; ++i) {
        uint64_t p = FFProcReadU64(items + 0x20 + (uint64_t)i * 8ULL);
        if (!FFIsPlayerObject(p, playerRootCls, gamePID, off)) continue;
        BOOL dup = NO;
        for (int j = 0; j < *ioCount; ++j) {
            if (outArr[j] == p) { dup = YES; break; }
        }
        if (!dup) outArr[(*ioCount)++] = p;
    }
}

static void FFCollectPlayersFromDict(uint64_t dictObj,
                                     uint32_t entryStride,
                                     uint32_t valOffset,
                                     int32_t maxScanCount,
                                     uint64_t playerRootCls,
                                     pid_t gamePID,
                                     const FFGameOffsets *off,
                                     uint64_t *outArr,
                                     int *ioCount,
                                     int maxOut) {
    if (!FFIsUserPtr(dictObj) || *ioCount >= maxOut) return;
    uint64_t entries = FFProcReadU64(dictObj + 0x18);
    int32_t count = FFProcReadS32(dictObj + 0x20);
    if (!FFIsUserPtr(entries) || count <= 0 || count > maxScanCount) return;
    uint32_t arrLen = FFProcReadU32(entries + 0x18);
    if ((uint32_t)count > arrLen) count = (int32_t)arrLen;

    uint32_t stride = entryStride >= 24 ? entryStride : 24;
    uint32_t voff = valOffset >= 16 ? valOffset : 16;

    int added = 0;
    if (stride <= 128 && voff + sizeof(uint64_t) <= stride) {
        uint8_t chunk[4080];
        uint32_t entriesPerChunk = (uint32_t)(sizeof(chunk) / stride);
        if (entriesPerChunk == 0) entriesPerChunk = 1;
        for (int32_t baseIdx = 0; baseIdx < count && *ioCount < maxOut; baseIdx += (int32_t)entriesPerChunk) {
            uint32_t batchCnt = (uint32_t)(count - baseIdx);
            if (batchCnt > entriesPerChunk) batchCnt = entriesPerChunk;
            BOOL chunkOK = FFProcMemRead(entries + 0x20 + (uint64_t)baseIdx * (uint64_t)stride,
                                         chunk, (size_t)batchCnt * (size_t)stride);
            for (uint32_t k = 0; k < batchCnt && *ioCount < maxOut; ++k) {
                uint8_t singleEp[128];
                const uint8_t *ep = NULL;
                if (chunkOK) {
                    ep = chunk + (size_t)k * (size_t)stride;
                } else {
                    if (!FFProcMemRead(entries + 0x20 + (uint64_t)(baseIdx + (int32_t)k) * (uint64_t)stride,
                                       singleEp, (size_t)stride)) {
                        continue;
                    }
                    ep = singleEp;
                }
                int32_t hashCode = 0;
                uint64_t val = 0;
                memcpy(&hashCode, ep, sizeof(hashCode));
                if (hashCode < 0) continue;
                memcpy(&val, ep + voff, sizeof(val));
                if (!FFIsPlayerObject(val, playerRootCls, gamePID, off)) continue;
                BOOL dup = NO;
                for (int j = 0; j < *ioCount; ++j) {
                    if (outArr[j] == val) { dup = YES; break; }
                }
                if (!dup) {
                    outArr[(*ioCount)++] = val;
                    added++;
                }
            }
        }
    }
    // Auto-fallback between 24B/16B-val and 40B/32B-val layouts if a dynamic dict key shifted layout
    if (added == 0 && stride == 24 && count <= 4096) {
        uint8_t chunk40[4080];
        uint32_t perChunk40 = (uint32_t)(sizeof(chunk40) / 40U);
        for (int32_t baseIdx = 0; baseIdx < count && *ioCount < maxOut; baseIdx += (int32_t)perChunk40) {
            uint32_t batchCnt = (uint32_t)(count - baseIdx);
            if (batchCnt > perChunk40) batchCnt = perChunk40;
            BOOL chunkOK = FFProcMemRead(entries + 0x20 + (uint64_t)baseIdx * 40ULL,
                                         chunk40, (size_t)batchCnt * 40U);
            for (uint32_t k = 0; k < batchCnt && *ioCount < maxOut; ++k) {
                uint8_t singleEp40[40];
                const uint8_t *ep = NULL;
                if (chunkOK) {
                    ep = chunk40 + (size_t)k * 40U;
                } else {
                    if (!FFProcMemRead(entries + 0x20 + (uint64_t)(baseIdx + (int32_t)k) * 40ULL,
                                       singleEp40, 40U)) {
                        continue;
                    }
                    ep = singleEp40;
                }
                int32_t hashCode = 0;
                uint64_t val = 0;
                memcpy(&hashCode, ep, sizeof(hashCode));
                if (hashCode < 0) continue;
                memcpy(&val, ep + 0x20, sizeof(val));
                if (!FFIsPlayerObject(val, playerRootCls, gamePID, off)) continue;
                BOOL dup = NO;
                for (int j = 0; j < *ioCount; ++j) {
                    if (outArr[j] == val) { dup = YES; break; }
                }
                if (!dup) outArr[(*ioCount)++] = val;
            }
        }
    }
}

static void FFCollectPlayersFromHashSet(uint64_t setObj,
                                        uint64_t playerRootCls,
                                        pid_t gamePID,
                                        const FFGameOffsets *off,
                                        uint64_t *outArr,
                                        int *ioCount,
                                        int maxOut) {
    if (!FFIsUserPtr(setObj) || *ioCount >= maxOut) return;
    uint64_t slots = FFProcReadU64(setObj + 0x18);
    int32_t count = FFProcReadS32(setObj + 0x20);
    int32_t lastIdx = FFProcReadS32(setObj + 0x24);
    if (!FFIsUserPtr(slots) || count <= 0) return;
    uint32_t cap = FFProcReadU32(slots + 0x18);
    int32_t lim = (lastIdx > count) ? lastIdx : count;
    if ((uint32_t)lim > cap) lim = (int32_t)cap;
    if (lim <= 0 || lim > 512) return;

    for (int32_t i = 0; i < lim && *ioCount < maxOut; ++i) {
        uint64_t sAddr = slots + 0x20 + (uint64_t)i * 16ULL;
        int32_t hc = FFProcReadS32(sAddr);
        if (hc < 0) continue;
        uint64_t val = FFProcReadU64(sAddr + 8);
        if (!FFIsPlayerObject(val, playerRootCls, gamePID, off)) continue;
        BOOL dup = NO;
        for (int j = 0; j < *ioCount; ++j) {
            if (outArr[j] == val) { dup = YES; break; }
        }
        if (!dup) outArr[(*ioCount)++] = val;
    }
}

#pragma mark - Camera Resolution & FOV Control

static void FFClearSilentAimTarget(pid_t pid, uint64_t localPlayer, uint64_t followCam, const FFGameOffsets *off);
static void FFClearNoSpreadPatch(pid_t pid);

void FFSceneResetState(void) {
    gFOVModified = NO;
    gOriginalFOV = 60.0f;
    gSceneResetGen++;
    gAimTargetActive = NO;
    FFClearSilentAimTarget(0, 0, 0, NULL);
    FFClearNoSpreadPatch(0);
}

/// Drives FOV purely through FollowCamera (`FOVOffset` + `INFAMJJMHMD` lerp) so
/// `FollowCamera::EEPEEIINKEN` invokes `Camera::set_fieldOfView` natively on Unity's main thread
/// without writing directly to `nativeCam`.
static void FFApplyFollowCameraFOV(uint64_t followCam,
                                     float liveFOV,
                                     float targetFOV,
                                     float fovDelta,
                                     const FFGameOffsets *off,
                                     BOOL allowLerpTrigger) {
    if (!FFIsUserPtr(followCam) || !off) return;
    if (off->followCamFOVOffset) {
        float curDelta = FFProcReadF32(followCam + off->followCamFOVOffset);
        if (!isfinite(curDelta) || fabsf(curDelta - fovDelta) > 0.1f) {
            FFProcMemWriteNoReadback(followCam + off->followCamFOVOffset, &fovDelta, sizeof(fovDelta));
        }
    }
    if (!allowLerpTrigger || fabsf(liveFOV - targetFOV) <= 0.25f) return;

    uint64_t fovLerp = off->followCamFovLerpOffset
        ? FFProcReadU64(followCam + off->followCamFovLerpOffset) : 0;
    if (!FFIsUserPtr(fovLerp)) return;

    // speed > 0 with cur >= dest makes OOGGPENLLED clamp to destFOV and clear active=0
    // after calling UnityEngine.Camera::set_fieldOfView(destFOV) natively.
    if (off->fovLerpActiveOffset == 0x10 && off->fovLerpCurOffset == 0x14 &&
        off->fovLerpDestOffset == 0x18 && off->fovLerpSpeedOffset == 0x1c) {
        struct {
            uint8_t active;
            uint8_t pad[3];
            float curFOV;
            float destFOV;
            float speed;
        } lerpState = {1, {0, 0, 0}, targetFOV, targetFOV, 1.0f};
        FFProcMemWriteNoReadback(fovLerp + 0x10, &lerpState, sizeof(lerpState));
    } else {
        uint8_t active = 1;
        float speed = 1.0f;
        if (off->fovLerpCurOffset) FFProcMemWriteNoReadback(fovLerp + off->fovLerpCurOffset, &targetFOV, sizeof(targetFOV));
        if (off->fovLerpDestOffset) FFProcMemWriteNoReadback(fovLerp + off->fovLerpDestOffset, &targetFOV, sizeof(targetFOV));
        if (off->fovLerpSpeedOffset) FFProcMemWriteNoReadback(fovLerp + off->fovLerpSpeedOffset, &speed, sizeof(speed));
        if (off->fovLerpActiveOffset) FFProcMemWriteNoReadback(fovLerp + off->fovLerpActiveOffset, &active, sizeof(active));
    }
    if (off->followCamNeedUpdateOffset) {
        uint8_t needUpd = 1;
        FFProcMemWriteNoReadback(followCam + off->followCamNeedUpdateOffset, &needUpd, sizeof(needUpd));
    }
}

static void FFAddUniqueCam(uint64_t *arr, int *cnt, int maxCnt, uint64_t cam) {
    if (!FFIsUserPtr(cam) || *cnt >= maxCnt) return;
    for (int i = 0; i < *cnt; ++i) {
        if (arr[i] == cam) return;
    }
    arr[(*cnt)++] = cam;
}

static int FFScoreNativeCamera(uint64_t cam, const FFGameOffsets *off, BOOL preferredFromCtrl) {
    if (!FFIsUserPtr(cam)) return -1;
    float fov = FFProcReadF32(cam + off->cameraFieldOfViewOffset);
    if (!isfinite(fov) || fov < 15.0f || fov > 135.0f) return -1;

    FFMat4 proj = {0}, w2c = {0};
    if (!FFProcMemRead(cam + off->cameraProjectionOffset, &proj, sizeof(proj)) ||
        !FFProcMemRead(cam + off->cameraWorldToCamOffset, &w2c, sizeof(w2c))) {
        return -1;
    }
    if (!isfinite(proj.m[0]) || !isfinite(proj.m[5]) || !isfinite(proj.m[11]) || !isfinite(proj.m[15])) return -1;
    if (fabsf(proj.m[0]) < 0.05f || fabsf(proj.m[5]) < 0.05f) return -1;
    if (!isfinite(w2c.m[12]) || !isfinite(w2c.m[13]) || !isfinite(w2c.m[14])) return -1;

    int score = 1;
    BOOL isPersp = (fabsf(proj.m[15]) < 0.05f && fabsf(proj.m[11] + 1.0f) < 0.15f);
    if (isPersp) score += 1000;
    if (FFProcReadU8(cam + 0x39) == 1) score += 200; // Unity Behaviour::m_Enabled
    if (preferredFromCtrl) score += 50;
    if (fov >= 35.0f && fov <= 125.0f) score += 25;
    if (fabsf(w2c.m[12]) + fabsf(w2c.m[13]) + fabsf(w2c.m[14]) > 0.01f) score += 15;
    return score;
}

static uint64_t FFFindActiveNativeCamera(const FFTargetProcessInfo *pi,
                                         const FFGameOffsets *off,
                                         uint64_t matchGame,
                                         uint64_t altGame) {
    uint64_t cands[48] = {0};
    int candCount = 0;

    // 1. CameraControllerManager (both primary HAOKEMHFCMJ +0x20 and secondary KDKLNFCKKMI +0x28)
    uint64_t games[2] = {matchGame, (altGame && altGame != matchGame) ? altGame : 0};
    for (int gi = 0; gi < 2; ++gi) {
        uint64_t g = games[gi];
        if (!FFIsUserPtr(g)) continue;
        uint64_t camCtrl = FFProcReadU64(g + off->matchGameCamControllerOffset);
        if (!FFIsUserPtr(camCtrl)) continue;
        uint64_t mgd1 = FFProcReadU64(camCtrl + off->camControllerGameCameraOffset);
        uint64_t mgd2 = FFProcReadU64(camCtrl + off->camControllerGameCameraOffset + 8);
        if (FFIsUserPtr(mgd1)) FFAddUniqueCam(cands, &candCount, 48, FFProcReadU64(mgd1 + 0x10));
        if (FFIsUserPtr(mgd2)) FFAddUniqueCam(cands, &candCount, 48, FFProcReadU64(mgd2 + 0x10));
    }
    int ctrlEnd = candCount;

    // 2. Unity C++ GetCameraManager() active cameras vector (0xbece3b0) + InstanceID map (0xbfb88e0/8d8)
    if (off->cameraManagerVecRVA && pi && pi->unityFrameworkBase) {
        uint64_t mgr = FFProcReadU64(pi->unityFrameworkBase + off->cameraManagerVecRVA);
        if (FFIsUserPtr(mgr)) {
            uint64_t vecPtrs[2] = {FFProcReadU64(mgr + 0x10), FFProcReadU64(mgr + 0x38)};
            uint64_t vecCnts[2] = {FFProcReadU64(mgr + 0x20), FFProcReadU64(mgr + 0x48)};
            for (int v = 0; v < 2; ++v) {
                if (!FFIsUserPtr(vecPtrs[v]) || vecCnts[v] == 0 || vecCnts[v] > 64) continue;
                int32_t ids[64] = {0};
                if (FFProcMemRead(vecPtrs[v], ids, (size_t)vecCnts[v] * sizeof(int32_t))) {
                    for (uint64_t i = 0; i < vecCnts[v]; ++i) {
                        uint64_t cam = FFResolveUnityObjectByInstanceID(pi, off, ids[i]);
                        FFAddUniqueCam(cands, &candCount, 48, cam);
                    }
                }
            }
        }
    }

    uint64_t bestCam = 0;
    int bestScore = -1;
    for (int i = 0; i < candCount; ++i) {
        int s = FFScoreNativeCamera(cands[i], off, i < ctrlEnd);
        if (s > bestScore) {
            bestScore = s;
            bestCam = cands[i];
        }
    }
    return bestCam;
}

// Returns: 1 = confirmed MatchGame / COW.GamePlay.*, 0 = confirmed non-match (FrontEndGame / HotupdaterGame),
// -1 = transient unreadable pointer or class metadata
static int FFClassifyMatchGameObject(uint64_t g, uint64_t matchGameCls, const FFGameOffsets *off) {
    if (!FFIsUserPtr(g)) return -1;
    uint64_t gKlass = 0;
    if (FFProcReadU64Resilient(g, &gKlass) && FFIsUserPtr(matchGameCls)) {
        int st = FFIsKlassSubclassOfState(gKlass, matchGameCls);
        if (st == 1) return 1;
        if (st == 0) return 0;
    }
    NSString *cn = FFReadObjClassName(g, off);
    if (!cn || [cn hasPrefix:@"bad"] || [cn hasPrefix:@"cls="] || [cn isEqualToString:@"nil"]) return -1;
    if ([cn containsString:@"FrontEndGame"] || [cn containsString:@"HotupdaterGame"]) return 0;
    if ([cn containsString:@"MatchGame"] || [cn containsString:@"GamePlay."]) return 1;
    return 0;
}

static inline BOOL FFIsMatchGameObject(uint64_t g, uint64_t matchGameCls, const FFGameOffsets *off) {
    return FFClassifyMatchGameObject(g, matchGameCls, off) == 1;
}

#pragma mark - IceWall Collector

static int FFCollectIceWalls(uint64_t matchGame,
                             const FFGameOffsets *off,
                             FFIceWallOBB *outWalls,
                             int maxWalls) {
    if (!FFIsUserPtr(matchGame) || maxWalls <= 0) return 0;
    uint64_t repDict = FFProcReadU64(matchGame + off->matchGameReplicationEntitiesOffset);
    if (!FFIsUserPtr(repDict)) return 0;
    uint64_t entries = FFProcReadU64(repDict + 0x18);
    int32_t count = FFProcReadS32(repDict + 0x20);
    if (!FFIsUserPtr(entries) || count <= 0 || count > 2048) return 0;
    uint32_t arrLen = FFProcReadU32(entries + 0x18);
    if ((uint32_t)count > arrLen) count = (int32_t)arrLen;

    static uint32_t sIceResetGen = 0;
    static pid_t sIcePID = -1;
    static uint64_t sIceMatchGame = 0;
    static uint64_t sIceWallKlass = 0;
    static uint64_t sNonIceKlasses[256] = {0};
    static int sNonIceNext = 0;
    static uint64_t sCachedEntries = 0;
    static int32_t sCachedCount = -1;
    static uint64_t sCachedWalls[FF_MAX_ICEWALLS] = {0};
    static int sCachedWallCount = 0;
    static uint32_t sIceScanTicks = 0;

    if (sIceResetGen != gSceneResetGen || sIcePID != gSceneActivePID || sIceMatchGame != matchGame) {
        sIceResetGen = gSceneResetGen;
        sIcePID = gSceneActivePID;
        sIceMatchGame = matchGame;
        sIceWallKlass = 0;
        memset(sNonIceKlasses, 0, sizeof(sNonIceKlasses));
        sNonIceNext = 0;
        sCachedEntries = 0;
        sCachedCount = -1;
        memset(sCachedWalls, 0, sizeof(sCachedWalls));
        sCachedWallCount = 0;
        sIceScanTicks = 0;
    }

    sIceScanTicks++;
    BOOL needRescan = (sCachedEntries != entries || sCachedCount != count || (sIceScanTicks % 30U) == 0U);
    if (needRescan) {
        sCachedEntries = entries;
        sCachedCount = count;
        sCachedWallCount = 0;
        const uint32_t stride = 40U; // repEnts uses 40B (+0x20 value) in FF v1.135.1
        const uint32_t voff = 0x20U;
        uint8_t iceChunk[4080];
        const uint32_t perChunk = (uint32_t)(sizeof(iceChunk) / stride);
        for (int32_t baseIdx = 0; baseIdx < count && sCachedWallCount < FF_MAX_ICEWALLS; baseIdx += (int32_t)perChunk) {
            uint32_t batchCnt = (uint32_t)(count - baseIdx);
            if (batchCnt > perChunk) batchCnt = perChunk;
            BOOL chunkOK = FFProcMemRead(entries + 0x20 + (uint64_t)baseIdx * (uint64_t)stride, iceChunk, (size_t)batchCnt * (size_t)stride);
            for (uint32_t bi = 0; bi < batchCnt && sCachedWallCount < FF_MAX_ICEWALLS; ++bi) {
                uint8_t singleIce[40];
                const uint8_t *ep = NULL;
                if (chunkOK) {
                    ep = iceChunk + (size_t)bi * (size_t)stride;
                } else {
                    if (!FFProcMemRead(entries + 0x20 + (uint64_t)(baseIdx + (int32_t)bi) * (uint64_t)stride, singleIce, stride)) {
                        continue;
                    }
                    ep = singleIce;
                }
                int32_t hash = 0;
                uint64_t entity = 0;
                memcpy(&hash, ep, sizeof(hash));
                if (hash < 0) continue;
                memcpy(&entity, ep + voff, sizeof(entity));
                entity = FFStripTBI(entity);
                if (!FFIsUserPtr(entity)) continue;

                uint64_t klass = FFReadValidObjectKlass(entity);
                if (!klass) continue;

                BOOL isIce = (klass == sIceWallKlass);
                if (!isIce) {
                    BOOL knownNotIce = NO;
                    for (int k = 0; k < 256; ++k) {
                        if (sNonIceKlasses[k] == klass) { knownNotIce = YES; break; }
                    }
                    if (knownNotIce) continue;

                    char cname[32] = {0};
                    if (!FFReadKlassNameCStr(klass, off, cname, sizeof(cname))) continue;
                    if (strstr(cname, "IceWall") != NULL) {
                        sIceWallKlass = klass;
                        isIce = YES;
                    } else {
                        sNonIceKlasses[sNonIceNext & 255] = klass;
                        sNonIceNext++;
                    }
                }
                if (isIce) {
                    sCachedWalls[sCachedWallCount++] = entity;
                }
            }
        }
    }

    int found = 0;
    for (int i = 0; i < sCachedWallCount && found < maxWalls; ++i) {
        uint64_t entity = sCachedWalls[i];
        if (!FFIsUserPtr(entity) || !FFReadValidObjectKlass(entity)) continue;
        if (off->attackableIsDeadOffset && FFProcReadU8(entity + off->attackableIsDeadOffset) != 0) continue;

        uint64_t lvlWall = FFProcReadU64(entity + off->iceWallLevelIceWallOffset);
        if (!FFIsUserPtr(lvlWall) || !FFReadValidObjectKlass(lvlWall)) continue;

        FFVec3 pos = {0};
        FFVec4 rot = {0, 0, 0, 1};
        if (FFProcMemRead(lvlWall + off->levelIceWallPosOffset, &pos, sizeof(pos)) &&
            FFProcMemRead(lvlWall + off->levelIceWallRotOffset, &rot, sizeof(rot)) &&
            isfinite(pos.x) && isfinite(pos.y) && isfinite(pos.z) &&
            (fabsf(pos.x) + fabsf(pos.z)) > 0.5f) {
            float rLenSq = rot.x * rot.x + rot.y * rot.y + rot.z * rot.z + rot.w * rot.w;
            if (!isfinite(rLenSq) || rLenSq < 0.5f) rot = (FFVec4){0, 0, 0, 1};
            // Standard Free Fire gloo wall collider bounds (~3.4m wide x 2.2m tall x 0.45m thick)
            outWalls[found].center = (FFVec3){pos.x, pos.y + 1.0f, pos.z};
            outWalls[found].rot = rot;
            outWalls[found].halfExtents = (FFVec3){1.75f, 1.15f, 0.30f};
            found++;
        }
    }
    return found;
}

static NSString *FFReadCachedPlayerNick(uint64_t playerPtr, pid_t gamePID, const FFGameOffsets *off) {
    typedef struct {
        uint64_t ptr;
        uint64_t strPtr;
        char name[64];
        BOOL hasName;
    } FFNickCacheEntry;
    static pid_t sNickPID = -1;
    static FFNickCacheEntry sNickCache[96];
    static int sNickNext = 0;

    if (gamePID != sNickPID) {
        sNickPID = gamePID;
        memset(sNickCache, 0, sizeof(sNickCache));
        sNickNext = 0;
    }
    uint64_t curStrPtr = 0;
    if (!FFProcReadU64Resilient(playerPtr + off->playerNickNameOffset, &curStrPtr)) {
        return nil;
    }
    for (int i = 0; i < 96; ++i) {
        if (sNickCache[i].ptr == playerPtr && sNickCache[i].strPtr == curStrPtr) {
            return sNickCache[i].hasName ? [NSString stringWithUTF8String:sNickCache[i].name] : nil;
        }
    }
    if (curStrPtr != 0) {
        uint64_t sKlass = 0;
        if (!FFProcReadU64Resilient(curStrPtr, &sKlass)) {
            return nil; // Transient non-resident string page: do not cache empty negative name
        }
    }
    NSString *nick = FFProcReadIL2CPPString(curStrPtr, 32);
    FFNickCacheEntry *slot = &sNickCache[sNickNext % 96];
    sNickNext++;
    slot->ptr = playerPtr;
    slot->strPtr = curStrPtr;
    if (nick.length > 0) {
        strlcpy(slot->name, nick.UTF8String ?: "", sizeof(slot->name));
        slot->hasName = YES;
    } else {
        slot->name[0] = '\0';
        slot->hasName = NO;
    }
    return nick;
}

static BOOL FFCheckAvatarLogicalVisible(uint64_t playerPtr, const FFGameOffsets *off, uint64_t *outAvatarMgr) {
    if (outAvatarMgr) *outAvatarMgr = 0;
    if (!FFIsUserPtr(playerPtr) || !off || !off->playerAvatarManagerOffset) return YES;
    uint64_t avatarMgr = FFProcReadU64(playerPtr + off->playerAvatarManagerOffset);
    if (!FFIsUserPtr(avatarMgr)) return YES;
    if (outAvatarMgr) *outAvatarMgr = avatarMgr;
    if (off->avatarMgrVisibleOffset && FFProcReadU8(avatarMgr + off->avatarMgrVisibleOffset) == 0) {
        return NO;
    }
    return YES;
}

static uint64_t FFGetActiveWeaponPtr(const FFTargetProcessInfo *procInfo, uint64_t playerPtr, const FFGameOffsets *off) {
    if (!FFIsUserPtr(playerPtr) || !off) return 0;

    static pid_t sWpnRootPID = -1;
    static uint32_t sWpnRootGen = 0;
    static uint64_t sCachedWeaponRootCls = 0;
    if (procInfo && (sWpnRootPID != procInfo->pid || sWpnRootGen != gSceneResetGen)) {
        sWpnRootPID = procInfo->pid;
        sWpnRootGen = gSceneResetGen;
        sCachedWeaponRootCls = 0;
    }
    uint64_t wpnRootCls = sCachedWeaponRootCls;
    if (!wpnRootCls && procInfo && procInfo->unityFrameworkBase && off->weaponTypeInfoRVA) {
        if (FFProcReadU64Resilient(procInfo->unityFrameworkBase + off->weaponTypeInfoRVA, &wpnRootCls) &&
            FFIsUserPtr(wpnRootCls)) {
            sCachedWeaponRootCls = wpnRootCls;
        } else {
            wpnRootCls = 0;
        }
    }

    typedef struct { uint64_t ptr; int baseWeight; } FFWpnCand;
    FFWpnCand cands[6] = {{0}};
    int nCand = 0;
    if (off->playerItemMgrOffset) {
        uint64_t itemMgr = 0;
        if (FFProcReadU64Resilient(playerPtr + off->playerItemMgrOffset, &itemMgr) && FFIsUserPtr(itemMgr)) {
            uint8_t useAlt = off->itemMgrUseAltFlagOffset ? (FFProcReadU8(itemMgr + off->itemMgrUseAltFlagOffset) & 1U) : 0;
            uint32_t priOff = useAlt ? (off->itemMgrAltItemOffset ?: 0x130) : (off->itemMgrMainItemOffset ?: 0xa0);
            uint32_t secOff = useAlt ? (off->itemMgrMainItemOffset ?: 0xa0) : (off->itemMgrAltItemOffset ?: 0x130);
            uint64_t w1 = 0, w2 = 0, w3 = 0;
            if (FFProcReadU64Resilient(itemMgr + priOff, &w1) && FFIsUserPtr(w1)) {
                cands[nCand++] = (FFWpnCand){w1, 10};
            }
            if (secOff != priOff && FFProcReadU64Resilient(itemMgr + secOff, &w2) && FFIsUserPtr(w2)) {
                cands[nCand++] = (FFWpnCand){w2, 4};
            }
            if (priOff != 0x130 && secOff != 0x130 &&
                FFProcReadU64Resilient(itemMgr + 0x130, &w3) && FFIsUserPtr(w3)) {
                cands[nCand++] = (FFWpnCand){w3, 3};
            }
        }
    }
    if (off->playerActiveWeaponOffset && nCand < 6) {
        uint64_t wa = 0;
        if (FFProcReadU64Resilient(playerPtr + off->playerActiveWeaponOffset, &wa) && FFIsUserPtr(wa)) {
            cands[nCand++] = (FFWpnCand){wa, 9};
        }
    }
    if (off->playerActiveUISightingWeaponOffset && nCand < 6) {
        uint64_t w0 = 0;
        if (FFProcReadU64Resilient(playerPtr + off->playerActiveUISightingWeaponOffset, &w0) && FFIsUserPtr(w0)) {
            cands[nCand++] = (FFWpnCand){w0, 8};
        }
    }

    uint64_t bestWpn = 0;
    int bestScore = -1;
    for (int i = 0; i < nCand; ++i) {
        uint64_t c = cands[i].ptr;
        BOOL dup = NO;
        for (int j = 0; j < i; ++j) {
            if (cands[j].ptr == c) { dup = YES; break; }
        }
        if (dup) continue;
        uint64_t klass = FFReadValidObjectKlass(c);
        if (!klass) continue;
        uint64_t gf = 0, sub = 0, mmek = 0;
        if (off->weaponGunFeelOffset) FFProcReadU64Resilient(c + off->weaponGunFeelOffset, &gf);
        if (off->weaponSubStatOffset) FFProcReadU64Resilient(c + off->weaponSubStatOffset, &sub);
        if (off->weaponMmekOffset) FFProcReadU64Resilient(c + off->weaponMmekOffset, &mmek);
        BOOL hasGf = FFIsUserPtr(gf) && FFReadValidObjectKlass(gf) != 0;
        BOOL hasSub = FFIsUserPtr(sub) && FFReadValidObjectKlass(sub) != 0;
        BOOL hasMmek = FFIsUserPtr(mmek) && FFReadValidObjectKlass(mmek) != 0;
        if (!FFIsUserPtr(wpnRootCls) && (hasGf || hasMmek)) {
            uint8_t tDepth = 0;
            uint64_t th = 0;
            if (FFProcMemRead(klass + 0x130, &tDepth, 1) && tDepth > 0 && tDepth <= 16 &&
                FFProcReadU64Resilient(klass + 0xc8, &th) && FFIsUserPtr(th)) {
                for (uint8_t d = 0; d < tDepth; ++d) {
                    uint64_t anc = 0, np = 0;
                    char nm[32] = {0};
                    if (!FFProcReadU64Resilient(th + (uint64_t)d * 8ULL, &anc) || !FFIsUserPtr(anc)) break;
                    if (FFProcReadU64Resilient(anc + off->il2cppClassNameOffset, &np) &&
                        FFIsCStringPtr(np) && FFProcReadCString(np, nm, sizeof(nm)) &&
                        strcmp(nm, "LLKBKJNHFAO") == 0) {
                        wpnRootCls = anc;
                        sCachedWeaponRootCls = anc;
                        break;
                    }
                }
            }
        }
        if (FFIsUserPtr(wpnRootCls)) {
            int subState = FFIsKlassSubclassOfState(klass, wpnRootCls);
            if (subState == 0) continue;
            if (subState != 1 && !hasGf && !hasMmek) continue;
        } else if (!hasGf && !hasMmek) {
            continue;
        }
        int32_t curAmmo = off->weaponCurAmmoOffset ? FFProcReadS32(c + off->weaponCurAmmoOffset) : 0;
        int score = cands[i].baseWeight;
        if (hasGf) score += 120;
        if (hasSub) score += 80;
        if (hasMmek) score += 25;
        if (curAmmo > 0 && curAmmo <= 500) score += 20;
        if (score > bestScore) {
            bestScore = score;
            bestWpn = c;
        }
    }
    return bestWpn;
}

static BOOL FFReadVirtualButtonState(const uint64_t *btnPtrs,
                                     uint32_t btnArrLen,
                                     uint32_t idx,
                                     const FFGameOffsets *off,
                                     int32_t *ioLastPressedFrame,
                                     BOOL *outPressedNow,
                                     BOOL *outRisingEdge) {
    if (outPressedNow) *outPressedNow = NO;
    if (outRisingEdge) *outRisingEdge = NO;
    if (!btnPtrs || idx >= btnArrLen) return NO;
    uint64_t vb = btnPtrs[idx];
    if (!FFIsUserPtr(vb)) return NO;

    uint32_t minOff = MIN(off->vbLastPressedFrameOffset, MIN(off->vbReleasedFrameOffset, off->vbPressedOffset));
    uint32_t maxEnd = MAX(off->vbLastPressedFrameOffset + 4U, MAX(off->vbReleasedFrameOffset + 4U, off->vbPressedOffset + 1U));
    uint32_t span = maxEnd - minOff;
    if (span == 0 || span > 64) return NO;

    uint8_t vbuf[64] = {0};
    if (!FFProcMemRead(vb + minOff, vbuf, span)) return NO;
    int32_t lpf = *(int32_t *)(vbuf + (off->vbLastPressedFrameOffset - minOff));
    int32_t rf = *(int32_t *)(vbuf + (off->vbReleasedFrameOffset - minOff));
    uint8_t pressed = vbuf[off->vbPressedOffset - minOff];

    if (outPressedNow) *outPressedNow = (pressed != 0);
    if (ioLastPressedFrame) {
        if (*ioLastPressedFrame == -2) {
            *ioLastPressedFrame = lpf;
        } else {
            if (lpf > *ioLastPressedFrame && lpf >= rf && lpf >= 0) {
                if (outRisingEdge) *outRisingEdge = YES;
            }
            *ioLastPressedFrame = lpf;
        }
    }
    return YES;
}

static void FFReadLocalPlayerAimTriggers(const FFTargetProcessInfo *procInfo,
                                         uint64_t localPlayer,
                                         const FFGameOffsets *off,
                                         uint64_t *outWeapon,
                                         BOOL *outFiring,
                                         BOOL *outSighting) {
    static uint32_t sTrigResetGen = 0;
    static pid_t sTrigPID = -1;
    static uint64_t sTrigPlayer = 0;
    static int32_t sPrevPressFrame18 = -2;
    static int32_t sPrevPressFrame36 = -2;
    static int32_t sPrevPressFrame44 = -2;
    static int32_t sPrevPressFrame31 = -2;
    static int32_t sPrevPressFrame45 = -2;

    if (sTrigResetGen != gSceneResetGen || sTrigPID != gSceneActivePID || sTrigPlayer != localPlayer) {
        sTrigResetGen = gSceneResetGen;
        sTrigPID = gSceneActivePID;
        sTrigPlayer = localPlayer;
        sPrevPressFrame18 = -2;
        sPrevPressFrame36 = -2;
        sPrevPressFrame44 = -2;
        sPrevPressFrame31 = -2;
        sPrevPressFrame45 = -2;
    }

    BOOL isFiring = NO;
    BOOL isSighting = NO;
    uint64_t weapon = FFGetActiveWeaponPtr(procInfo, localPlayer, off);
    if (outWeapon) *outWeapon = weapon;

    if (FFIsUserPtr(localPlayer)) {
        // 1. Zero-frame UserControlHandler virtual buttons & raw input array (+0x548)
        uint64_t uch = off->playerUserControlHandlerOffset
            ? FFProcReadU64(localPlayer + off->playerUserControlHandlerOffset) : 0;
        if (FFIsUserPtr(uch)) {
            uint64_t cachedBtnsArr = off->uchCachedButtonsOffset
                ? FFProcReadU64(uch + off->uchCachedButtonsOffset) : 0;
            if (FFIsUserPtr(cachedBtnsArr)) {
                uint32_t len = FFProcReadU32(cachedBtnsArr + 0x18);
                if (len > 45 && len <= 256) {
                    uint32_t readCnt = (len < 48U) ? len : 48U;
                    uint64_t ptrs[48] = {0};
                    if (FFProcMemRead(cachedBtnsArr + 0x20, ptrs, (size_t)readCnt * sizeof(uint64_t))) {
                        BOOL p18 = NO, e18 = NO, p36 = NO, e36 = NO, p44 = NO, e44 = NO;
                        FFReadVirtualButtonState(ptrs, readCnt, 18, off, &sPrevPressFrame18, &p18, &e18); // ACTION1
                        FFReadVirtualButtonState(ptrs, readCnt, 36, off, &sPrevPressFrame36, &p36, &e36); // ACTION_AUX_FIRE
                        FFReadVirtualButtonState(ptrs, readCnt, 44, off, &sPrevPressFrame44, &p44, &e44); // JOY_FIRE
                        if (p18 || e18 || p36 || e36 || p44 || e44) isFiring = YES;

                        BOOL p31 = NO, e31 = NO, p45 = NO, e45 = NO;
                        FFReadVirtualButtonState(ptrs, readCnt, 31, off, &sPrevPressFrame31, &p31, &e31); // ACTION14 Scope
                        FFReadVirtualButtonState(ptrs, readCnt, 45, off, &sPrevPressFrame45, &p45, &e45); // JOY_SIGN Scope
                        if (p31 || e31 || p45 || e45) isSighting = YES;
                    }
                }
            }
            if ((!isFiring || !isSighting) && off->uchRawDataCacheOffset) {
                uint64_t rawArr = FFProcReadU64(uch + off->uchRawDataCacheOffset);
                if (FFIsUserPtr(rawArr)) {
                    uint32_t rlen = FFProcReadU32(rawArr + 0x18);
                    if (rlen > 45 && rlen <= 256) {
                        uint32_t readCnt = (rlen < 48U) ? rlen : 48U;
                        float rbuf[48] = {0};
                        if (FFProcMemRead(rawArr + 0x20, rbuf, (size_t)readCnt * sizeof(float))) {
                            if (rbuf[18] > 0.5f || rbuf[36] > 0.5f || rbuf[44] > 0.5f) {
                                isFiring = YES;
                            }
                            if (rbuf[31] > 0.5f || rbuf[45] > 0.5f) {
                                isSighting = YES;
                            }
                        }
                    }
                }
            }
        }

        // 2. Authoritative live weapon state on weapon instance (0-RTT local firing & scope state)
    if (FFIsUserPtr(weapon)) {
        if (!isFiring && off->weaponStateObjOffset && off->weaponStateIsFiringOffset) {
            uint64_t stateObj = FFProcReadU64(weapon + off->weaponStateObjOffset);
            if (FFIsUserPtr(stateObj) && (FFProcReadU8(stateObj + off->weaponStateIsFiringOffset) & 1U) != 0) {
                isFiring = YES;
            }
        }
        if (!isFiring && off->weaponStateMgrOffset && off->weaponStateCurFiringOffset) {
            uint64_t stateMgr = FFProcReadU64(weapon + off->weaponStateMgrOffset);
            if (FFIsUserPtr(stateMgr) && FFProcReadU8(stateMgr + off->weaponStateCurFiringOffset) != 0) {
                isFiring = YES;
            }
        }
    }

        // 3. Network PRIData fallback whenever UCH/weapon did not already report sighting or firing
        if ((!isSighting || !isFiring) && off->playerPRIDataPoolOffset) {
            uint64_t localPriPool = FFProcReadU64(localPlayer + off->playerPRIDataPoolOffset);
            if (FFIsUserPtr(localPriPool)) {
                int32_t sightVal = 0;
                if (!isSighting && FFReadPRIDataInt32(localPriPool, 12, off, &sightVal) && sightVal != 0) {
                    isSighting = YES;
                }
                int32_t firePriVal = 0;
                if (!isFiring && FFReadPRIDataInt32(localPriPool, 21, off, &firePriVal) && firePriVal == 2) {
                    isFiring = YES;
                }
            }
        }
    }
    if (outFiring) *outFiring = isFiring;
    if (outSighting) *outSighting = isSighting;
}

static uint64_t FFReadValidObjectKlass(uint64_t obj) {
    uint64_t klass = 0;
    if (!FFProcReadU64Resilient(obj, &klass)) return 0;
    klass = FFStripTBI(klass);
    if (!FFIsKlassPtr(klass)) return 0;
    uint64_t namePtr = 0;
    if (!FFProcReadU64Resilient(klass + 0x10, &namePtr)) return 0;
    namePtr = FFStripTBI(namePtr);
    return FFIsCStringPtr(namePtr) ? klass : 0;
}

static uint64_t sCamBaseRootCls = 0;
static uint32_t sCamBaseCacheGen = 0;

static BOOL FFHasCamRecoilStructure(uint64_t obj, const FFGameOffsets *off) {
    if (!off || !FFReadValidObjectKlass(obj)) return NO;
    uint64_t springObj = 0, shakeObj = 0;
    if (off->camBaseSpringRecoilOffset &&
        FFProcReadU64Resilient(obj + off->camBaseSpringRecoilOffset, &springObj) &&
        FFReadValidObjectKlass(springObj)) {
        return YES;
    }
    if (off->camBaseShakeCtrlOffset &&
        FFProcReadU64Resilient(obj + off->camBaseShakeCtrlOffset, &shakeObj) &&
        FFReadValidObjectKlass(shakeObj)) {
        return YES;
    }
    return NO;
}

static BOOL FFIsCameraControllerObj(uint64_t obj, const FFGameOffsets *off) {
    if (!off) return NO;
    uint64_t klass = FFReadValidObjectKlass(obj);
    if (!klass) return NO;
    if (sCamBaseCacheGen != gSceneResetGen) {
        sCamBaseCacheGen = gSceneResetGen;
        sCamBaseRootCls = 0;
    }
    if (FFIsKlassPtr(sCamBaseRootCls) && FFIsKlassSubclassOfState(klass, sCamBaseRootCls) == 1) {
        return YES;
    }
    char cname[48] = {0};
    if (FFReadKlassNameCStr(klass, off, cname, sizeof(cname)) && strstr(cname, "Camera") != NULL) {
        return YES;
    }
    uint8_t depth = 0;
    if (FFProcMemRead(klass + 0x130, &depth, 1) && depth > 0 && depth <= 16) {
        uint64_t th = 0;
        if (FFProcReadU64Resilient(klass + 0xc8, &th) && FFIsKlassPtr(th)) {
            uint8_t lim = depth < 8 ? depth : 8;
            for (uint8_t d = 0; d < lim; ++d) {
                uint64_t anc = 0;
                if (!FFProcReadU64Resilient(th + (uint64_t)d * 8ULL, &anc) || !FFIsKlassPtr(anc)) break;
                char anm[48] = {0};
                if (FFReadKlassNameCStr(anc, off, anm, sizeof(anm)) &&
                    strstr(anm, "CameraControllerBase") != NULL) {
                    sCamBaseRootCls = anc;
                    return YES;
                }
            }
        }
    }
    return FFHasCamRecoilStructure(obj, off);
}

static int FFScoreCamBaseForTunings(uint64_t cand, const FFGameOffsets *off, int baseBonus) {
    if (!FFIsCameraControllerObj(cand, off)) return -1;
    int score = baseBonus;
    uint64_t springObj = 0, shakeObj = 0;
    if (off->camBaseSpringRecoilOffset &&
        FFProcReadU64Resilient(cand + off->camBaseSpringRecoilOffset, &springObj) &&
        FFReadValidObjectKlass(springObj)) {
        score += 200;
    }
    if (off->camBaseShakeCtrlOffset &&
        FFProcReadU64Resilient(cand + off->camBaseShakeCtrlOffset, &shakeObj) &&
        FFReadValidObjectKlass(shakeObj)) {
        score += 100;
    }
    uint64_t fk = FFReadValidObjectKlass(cand);
    char fname[32] = {0};
    if (fk && FFReadKlassNameCStr(fk, off, fname, sizeof(fname))) {
        if (strstr(fname, "FreeFollowCamera") != NULL) score += 40;
        else if (strstr(fname, "FollowCamera") != NULL) score += 20;
    }
    return score;
}

static uint64_t FFResolveActiveCamBase(uint64_t localPlayer, uint64_t matchGame, const FFGameOffsets *off) {
    if (!off) return 0;
    static uint32_t sCamCacheGen = 0;
    static uint64_t sCamCacheLP = 0;
    static uint64_t sCamCacheMG = 0;
    static uint64_t sCamCacheVal = 0;
    static double sCamCacheExp = 0.0;
    double now = FFNowSeconds();
    if (sCamCacheGen == gSceneResetGen && sCamCacheLP == localPlayer && sCamCacheMG == matchGame &&
        now < sCamCacheExp && FFReadValidObjectKlass(sCamCacheVal) && FFHasCamRecoilStructure(sCamCacheVal, off)) {
        return sCamCacheVal;
    }

    uint64_t bestCam = 0;
    int bestScore = -1;

    if (FFIsUserPtr(localPlayer) && off->playerFollowCamOffset) {
        uint64_t cand = 0;
        if (FFProcReadU64Resilient(localPlayer + off->playerFollowCamOffset, &cand)) {
            int sc = FFScoreCamBaseForTunings(cand, off, 30);
            if (sc > bestScore) { bestScore = sc; bestCam = cand; }
        }
    }
    if (!FFIsUserPtr(matchGame) || !off->matchGameCamControllerOffset) {
        if (bestCam) {
            sCamCacheGen = gSceneResetGen; sCamCacheLP = localPlayer; sCamCacheMG = matchGame;
            sCamCacheVal = bestCam; sCamCacheExp = now + 0.5;
        }
        return bestCam;
    }
    uint64_t camCtrl = 0;
    if (!FFProcReadU64Resilient(matchGame + off->matchGameCamControllerOffset, &camCtrl) ||
        !FFReadValidObjectKlass(camCtrl)) {
        return bestCam;
    }

    if (off->camControllerFollowCamOffset) {
        uint64_t fc = 0;
        if (FFProcReadU64Resilient(camCtrl + off->camControllerFollowCamOffset, &fc)) {
            int sc = FFScoreCamBaseForTunings(fc, off, 50);
            if (sc > bestScore) { bestScore = sc; bestCam = fc; }
        }
    }
    if (off->camControllerListOffset) {
        uint64_t arr = 0;
        if (FFProcReadU64Resilient(camCtrl + off->camControllerListOffset, &arr) && FFIsUserPtr(arr)) {
            uint32_t arrLen = FFProcReadU32(arr + 0x18);
            int32_t idx = off->camControllerTypeIndexOffset ? FFProcReadS32(camCtrl + off->camControllerTypeIndexOffset) : -1;
            if (idx >= 0 && (uint32_t)idx < arrLen && arrLen <= 64) {
                uint64_t cand = 0;
                if (FFProcReadU64Resilient(arr + 0x20 + (uint64_t)idx * 8ULL, &cand)) {
                    int sc = FFScoreCamBaseForTunings(cand, off, 60);
                    if (sc > bestScore) { bestScore = sc; bestCam = cand; }
                }
            }
            uint32_t lim = (arrLen <= 32) ? arrLen : 32;
            for (uint32_t i = 0; i < lim; ++i) {
                uint64_t cand = 0;
                if (!FFProcReadU64Resilient(arr + 0x20 + (uint64_t)i * 8ULL, &cand)) continue;
                int sc = FFScoreCamBaseForTunings(cand, off, 15);
                if (sc > bestScore) { bestScore = sc; bestCam = cand; }
            }
        }
    }
    if (bestScore < 200) {
        for (uint32_t probe = 0x20; probe <= 0x90; probe += 8) {
            uint64_t cand = 0;
            if (!FFProcReadU64Resilient(camCtrl + probe, &cand)) continue;
            int sc = FFScoreCamBaseForTunings(cand, off, 5);
            if (sc > bestScore) { bestScore = sc; bestCam = cand; }
        }
    }
    if (bestCam) {
        sCamCacheGen = gSceneResetGen; sCamCacheLP = localPlayer; sCamCacheMG = matchGame;
        sCamCacheVal = bestCam; sCamCacheExp = now + 0.5;
    }
    return bestCam;
}

static uint64_t FFResolveFollowCamera(uint64_t localPlayer, uint64_t matchGame, uint64_t camBaseHint, const FFGameOffsets *off) {
    if (!off) return 0;
    if (FFIsUserPtr(localPlayer) && off->playerFollowCamOffset) {
        uint64_t cand = 0;
        if (FFProcReadU64Resilient(localPlayer + off->playerFollowCamOffset, &cand) && FFReadValidObjectKlass(cand)) {
            return cand;
        }
    }
    if (FFIsUserPtr(matchGame) && off->matchGameCamControllerOffset) {
        uint64_t camCtrl = 0;
        if (FFProcReadU64Resilient(matchGame + off->matchGameCamControllerOffset, &camCtrl) && FFReadValidObjectKlass(camCtrl)) {
            if (off->camControllerFollowCamOffset) {
                uint64_t fc = 0;
                if (FFProcReadU64Resilient(camCtrl + off->camControllerFollowCamOffset, &fc) && FFReadValidObjectKlass(fc)) {
                    return fc;
                }
            }
            if (off->camControllerListOffset) {
                uint64_t arr = 0;
                if (FFProcReadU64Resilient(camCtrl + off->camControllerListOffset, &arr) && FFIsUserPtr(arr)) {
                    uint32_t arrLen = FFProcReadU32(arr + 0x18);
                    uint32_t lim = (arrLen <= 32) ? arrLen : 32;
                    for (uint32_t i = 0; i < lim; ++i) {
                        uint64_t cand = 0;
                        if (!FFProcReadU64Resilient(arr + 0x20 + (uint64_t)i * 8ULL, &cand)) continue;
                        uint64_t fk = FFReadValidObjectKlass(cand);
                        char fname[32] = {0};
                        if (fk && FFReadKlassNameCStr(fk, off, fname, sizeof(fname)) &&
                            strstr(fname, "FollowCamera") != NULL) {
                            return cand;
                        }
                    }
                }
            }
        }
    }
    return FFReadValidObjectKlass(camBaseHint) ? camBaseHint : 0;
}

typedef struct {
    uint64_t objPtr;
    uint32_t fieldOff;
    float origVal;
    float lastApplied;
} FFTuningBackupEntry;

static pid_t gTuningPID = -1;
static uint32_t gTuningResetGen = 0;
#define FF_MAX_TUNING_BACKUPS 1024
static FFTuningBackupEntry gTuningBackups[FF_MAX_TUNING_BACKUPS];
static int gTuningBackupCount = 0;
static int gTuningBackupCursor = 0;

#define FF_MAX_U8_BACKUPS 32
typedef struct {
    uint64_t objPtr;
    uint32_t fieldOff;
    uint8_t origVal;
    uint8_t lastApplied;
} FFU8BackupEntry;

static FFU8BackupEntry gU8Backups[FF_MAX_U8_BACKUPS];
static int gU8BackupCount = 0;
static int gU8BackupCursor = 0;

static void FFResetTuningBackupsIfNeeded(pid_t pid) {
    if (gTuningPID != pid || gTuningResetGen != gSceneResetGen) {
        gTuningPID = pid;
        gTuningResetGen = gSceneResetGen;
        memset(gTuningBackups, 0, sizeof(gTuningBackups));
        gTuningBackupCount = 0;
        memset(gU8Backups, 0, sizeof(gU8Backups));
        gU8BackupCount = 0;
    }
}

static BOOL FFTuningWriteOrRestoreU8(uint64_t objPtr,
                                     uint32_t off,
                                     BOOL enable,
                                     uint8_t targetVal) {
    if (!FFIsUserPtr(objPtr) || off < 0x10) return NO;
    uint8_t cur = 0;
    if (!FFProcMemRead(objPtr + off, &cur, sizeof(cur))) return NO;

    FFU8BackupEntry *slot = NULL;
    for (int i = 0; i < gU8BackupCount; ++i) {
        if (gU8Backups[i].objPtr == objPtr && gU8Backups[i].fieldOff == off) {
            slot = &gU8Backups[i];
            break;
        }
    }
    if (!slot) {
        if (!enable) return NO;
        if (cur != 0 && cur != 1) return NO;
        if (gU8BackupCount < FF_MAX_U8_BACKUPS) {
            slot = &gU8Backups[gU8BackupCount++];
        } else {
            slot = &gU8Backups[(gU8BackupCursor++) % FF_MAX_U8_BACKUPS];
        }
        slot->objPtr = objPtr;
        slot->fieldOff = off;
        slot->origVal = cur;
        slot->lastApplied = cur;
    }

    if (enable) {
        if (cur != targetVal) {
            if (!FFProcMemWriteNoReadback(objPtr + off, &targetVal, sizeof(targetVal))) {
                return NO;
            }
            slot->lastApplied = targetVal;
        }
        return YES;
    } else if (cur != slot->origVal) {
        uint8_t orig = slot->origVal;
        if (FFProcMemWriteNoReadback(objPtr + off, &orig, sizeof(orig))) {
            slot->lastApplied = orig;
        }
    }
    return NO;
}

static BOOL FFTuningWriteOrRestoreFloat(uint64_t objPtr,
                                        uint32_t off,
                                        BOOL enable,
                                        float factor,
                                        float minOrig,
                                        float maxOrig) {
    if (!FFIsUserPtr(objPtr) || off < 0x10) return NO;
    FFTuningBackupEntry *slot = NULL;
    for (int i = 0; i < gTuningBackupCount; ++i) {
        if (gTuningBackups[i].objPtr == objPtr && gTuningBackups[i].fieldOff == off) {
            slot = &gTuningBackups[i];
            break;
        }
    }
    float cur = FFProcReadF32(objPtr + off);
    if (!isfinite(cur)) return NO;

    if (!slot) {
        if (!enable) return NO;
        if (cur < minOrig || cur > maxOrig) return NO;
        if (gTuningBackupCount < FF_MAX_TUNING_BACKUPS) {
            slot = &gTuningBackups[gTuningBackupCount++];
        } else {
            slot = &gTuningBackups[(gTuningBackupCursor++) % FF_MAX_TUNING_BACKUPS];
        }
        slot->objPtr = objPtr;
        slot->fieldOff = off;
        slot->origVal = cur;
        slot->lastApplied = cur;
    }

    if (enable) {
        float target = slot->origVal * factor;
        if (fabsf(cur - target) > 0.0005f) {
            if (!FFProcMemWriteNoReadback(objPtr + off, &target, sizeof(target))) {
                return NO;
            }
            slot->lastApplied = target;
        }
        return YES;
    } else if (fabsf(cur - slot->origVal) > 0.0005f) {
        float orig = slot->origVal;
        if (FFProcMemWriteNoReadback(objPtr + off, &orig, sizeof(orig))) {
            slot->lastApplied = orig;
        }
    }
    return NO;
}

typedef struct {
    uint64_t klass;
    uint32_t voff;
    uint64_t origFn;
    uint64_t gadgetFn;
} FFVtablePatchSlot;

static struct {
    BOOL active;
    pid_t activePID;
    uint32_t resetGen;
    FFVtablePatchSlot slots[6];
    int slotCount;
} gNoSpreadPatch;

static void FFClearNoSpreadPatch(pid_t pid) {
    if (gNoSpreadPatch.active) {
        pid_t attachedPID = FFProcMemCurrentPID();
        pid_t cmpPID = (pid > 1) ? pid : gNoSpreadPatch.activePID;
        BOOL canWrite = (gNoSpreadPatch.activePID > 1 && cmpPID == gNoSpreadPatch.activePID && attachedPID == gNoSpreadPatch.activePID);
        if (canWrite) {
            for (int i = gNoSpreadPatch.slotCount - 1; i >= 0; --i) {
                const FFVtablePatchSlot *s = &gNoSpreadPatch.slots[i];
                if (FFIsUserPtr(s->klass) && s->voff >= 0x138U && s->origFn) {
                    uint64_t curFn = 0;
                    if (FFProcReadU64Resilient(s->klass + s->voff, &curFn) && curFn == s->gadgetFn) {
                        uint64_t orig = s->origFn;
                        FFProcMemWrite(s->klass + s->voff, &orig, sizeof(orig));
                    }
                }
            }
        }
        memset(&gNoSpreadPatch, 0, sizeof(gNoSpreadPatch));
    }
}

static void FFApplyWeaponTunings(pid_t pid,
                                 uint64_t ufBase,
                                 uint64_t localPlayer,
                                 uint64_t localWeapon,
                                 uint64_t camBase,
                                 uint64_t followCamFallback,
                                 const FFHUDSettings *settings,
                                 const FFGameOffsets *off,
                                 char *outLog,
                                 size_t outLogSize) {
    FFResetTuningBackupsIfNeeded(pid);
    if (!off || !FFIsUserPtr(localPlayer)) return;

    BOOL frlOn = settings && settings->fastReloadEnabled;
    BOOL nrlOn = settings && settings->noReloadEnabled;
    if (!frlOn && !nrlOn &&
        !gNoSpreadPatch.active && gTuningBackupCount == 0 && gU8BackupCount == 0) {
        return;
    }

    if (gNoSpreadPatch.active) {
        FFClearNoSpreadPatch(pid);
    }

    uint64_t attrs = 0;
    if (off->playerAttributesOffset && FFReadValidObjectKlass(localPlayer)) {
        FFProcReadU64Resilient(localPlayer + off->playerAttributesOffset, &attrs);
    }
    if (FFIsUserPtr(attrs) && !FFReadValidObjectKlass(attrs)) attrs = 0;

    int frlAttrHits = 0;
    int nrlAttrHits = 0;

    // Only write NAPO-matched safe Reload features:
    //  - No Reload: 1-byte ShootNoReload (+0x111)
    //  - Fast Reload: BuffWeaponReloadScale (+0x17c = 0.1f, or 10.0f if fdiv)
    // Never write No Recoil, No Spread, Speed Fire, IsAmmoFree, or ReloadNoConsumeAmmoclip.
    if (attrs) {
        if (off->attrIsAmmoFreeOffset) {
            FFTuningWriteOrRestoreU8(attrs, off->attrIsAmmoFreeOffset, NO, 1);
        }
        if (off->attrReloadNoConsumeOffset) {
            FFTuningWriteOrRestoreU8(attrs, off->attrReloadNoConsumeOffset, NO, 1);
        }
        if (off->attrShootNoReloadOffset &&
            FFTuningWriteOrRestoreU8(attrs, off->attrShootNoReloadOffset, nrlOn, 1)) {
            nrlAttrHits++;
        }
        uint32_t relOff = off->attrReloadScaleOffset ?: 0x17cU;
        uint8_t relMode = (off->reloadScaleIsFdiv == 1 || off->reloadScaleIsFdiv == 2) ? off->reloadScaleIsFdiv : 2;
        float relFactor = (relMode == 1) ? 10.0f : 0.1f;
        if (FFTuningWriteOrRestoreFloat(attrs, relOff, frlOn, relFactor, 0.05f, 10.0f)) {
            frlAttrHits++;
        }
    }

    if (outLog && outLogSize > 0) {
        uint8_t relModeLog = (off->reloadScaleIsFdiv == 1 || off->reloadScaleIsFdiv == 2) ? off->reloadScaleIsFdiv : 2;
        snprintf(outLog, outLogSize,
                 "FRL(a=%d,m=%u) NRL(a=%d)",
                 frlAttrHits, (unsigned)relModeLog, nrlAttrHits);
    }
}

static uint32_t gEAimResetGen = 0;
static BOOL gEAimAssistOverridden = NO;
static uint64_t gEAimAssistPlayer = 0;
static int32_t gEAimAssistOrig = 0;

static void FFClearAimFocusTarget(uint64_t localPlayer, const FFGameOffsets *off) {
    if (gEAimResetGen != gSceneResetGen) {
        gEAimResetGen = gSceneResetGen;
        gEAimAssistOverridden = NO;
        gEAimAssistPlayer = 0;
    }
    if (gEAimAssistOverridden && FFIsUserPtr(gEAimAssistPlayer) && off && off->playerEAimAssistOffset) {
        FFProcMemWriteNoReadback(gEAimAssistPlayer + off->playerEAimAssistOffset,
                                 &gEAimAssistOrig, sizeof(gEAimAssistOrig));
        gEAimAssistOverridden = NO;
        gEAimAssistPlayer = 0;
    }
    if (!gAimTargetActive) return;
    if (FFIsUserPtr(localPlayer) && off && off->playerSightCameraRotOffset && off->gblbSightFlagOffset) {
        uint64_t gblb = FFProcReadU64(localPlayer + off->playerSightCameraRotOffset);
        if (FFIsUserPtr(gblb)) {
            if (off->gblbHipFlagOffset == off->gblbSightFlagOffset + 1U) {
                uint16_t zeroFlags = 0;
                FFProcMemWriteNoReadback(gblb + off->gblbSightFlagOffset, &zeroFlags, sizeof(zeroFlags));
            } else {
                uint8_t zero = 0;
                FFProcMemWriteNoReadback(gblb + off->gblbSightFlagOffset, &zero, sizeof(zero));
                if (off->gblbHipFlagOffset) {
                    FFProcMemWriteNoReadback(gblb + off->gblbHipFlagOffset, &zero, sizeof(zero));
                }
            }
        }
    }
    gAimTargetActive = NO;
}

/// Steers camera aiming through `Player + 0x6f0` (`GBLBPEIBBFE` camera-assist focus vector)
/// while temporarily setting `EAimAssist = 2` so `Player::BJBCOCDJBON` enters `NPADLBLHPNF`/`KFDAIBDKABI`
/// directly in both hipfire and scope without touching guarded `+0x68c`.
static BOOL FFWriteAimFocusTarget(uint64_t localPlayer,
                                  const FFGameOffsets *off,
                                  FFVec3 targetWorld,
                                  float durationSec) {
    if (!FFIsUserPtr(localPlayer) || !off || !off->playerSightCameraRotOffset) return NO;
    if (!isfinite(targetWorld.x) || !isfinite(targetWorld.y) || !isfinite(targetWorld.z)) return NO;

    if (off->playerEnableUserControlOffset) {
        uint8_t uctl = 1;
        if (FFProcMemRead(localPlayer + off->playerEnableUserControlOffset, &uctl, 1) && uctl == 0) {
            FFClearAimFocusTarget(localPlayer, off);
            return NO;
        }
    }

    uint64_t gblb = FFStripTBI(FFProcReadU64(localPlayer + off->playerSightCameraRotOffset));
    if (!FFIsUserPtr(gblb)) return NO;

    BOOL wroteEAim = NO;
    if (off->playerEAimAssistOffset) {
        int32_t curMode = FFProcReadS32(localPlayer + off->playerEAimAssistOffset);
        if (!gEAimAssistOverridden || gEAimAssistPlayer != localPlayer) {
            if (curMode >= 0 && curMode <= 2) {
                gEAimAssistOrig = curMode;
                gEAimAssistPlayer = localPlayer;
                gEAimAssistOverridden = YES;
            }
        }
        if (curMode != 2) {
            int32_t unlockMode = 2; // Both NPADLBLHPNF (sight) & KFDAIBDKABI (hip) branch cleanly when EAimAssist == 2
            wroteEAim = FFProcMemWrite(localPlayer + off->playerEAimAssistOffset, &unlockMode, sizeof(unlockMode));
        }
    }

    if (durationSec < 0.12f) durationSec = 0.12f;
    if (durationSec > 0.30f) durationSec = 0.30f;

    // Write duration + elapsed FIRST so Unity never observes sightActive=1 with an expired timer.
    if (off->gblbDurationOffset) {
        if (off->gblbElapsedOffset == off->gblbDurationOffset + 4U) {
            float timing[2] = {durationSec, 0.0f};
            FFProcMemWriteNoReadback(gblb + off->gblbDurationOffset, timing, sizeof(timing));
        } else {
            float elapsed = 0.0f;
            FFProcMemWriteNoReadback(gblb + off->gblbDurationOffset, &durationSec, sizeof(durationSec));
            if (off->gblbElapsedOffset) {
                FFProcMemWriteNoReadback(gblb + off->gblbElapsedOffset, &elapsed, sizeof(elapsed));
            }
        }
    }

    BOOL ok = NO;
    if (off->gblbTargetPosOffset) {
        ok = FFProcMemWriteNoReadback(gblb + off->gblbTargetPosOffset, &targetWorld, sizeof(targetWorld));
    }
    if (ok && off->gblbSightFlagOffset) {
        if (off->gblbHipFlagOffset == off->gblbSightFlagOffset + 1U) {
            uint16_t flags = 0x0101;
            ok = FFProcMemWriteNoReadback(gblb + off->gblbSightFlagOffset, &flags, sizeof(flags));
        } else {
            uint8_t one = 1;
            ok = FFProcMemWriteNoReadback(gblb + off->gblbSightFlagOffset, &one, sizeof(one));
            if (ok && off->gblbHipFlagOffset) {
                ok = FFProcMemWriteNoReadback(gblb + off->gblbHipFlagOffset, &one, sizeof(one));
            }
        }
    }
    if (ok) {
        gAimTargetActive = YES;
    } else if (wroteEAim) {
        FFClearAimFocusTarget(localPlayer, off);
    }
    return ok;
}

static BOOL gSilentTargetActive = NO;
static double gSilentHoldUntilSec = 0.0;
static struct {
    BOOL active;
    pid_t activePID;
    uint32_t resetGen;
    uint64_t weaponPtr;
    uint64_t patchedKlass;
    uint32_t patchedVoff;
    uint64_t origVtableFn;
    uint64_t silentGadgetFn;
    uint64_t storageAddr;
    FFQuat lastQuat;
    BOOL hasLastQuat;
    uint8_t origStorage[16];
    BOOL hasSavedStorage;
} gSilentPatch;
static pthread_mutex_t gSilentPatchLock = PTHREAD_MUTEX_INITIALIZER;
static atomic_bool gSilentPatchActiveAtomic = false;
static atomic_uint_least64_t gSilentWorkerFireUntilMs = 0;
static char gSilentPatchLastDiag[96] = "idle";

typedef struct {
    BOOL active;
    BOOL workerEngaged;
    BOOL triggerSatisfied;
    BOOL canVtableGadget;
    pid_t activePID;
    uint32_t resetGen;
    int32_t aimTrigger;
    uint64_t ufBase;
    uint64_t localPlayer;
    uint64_t targetPlayer;
    uint64_t targetBoneNode;
    uint64_t targetBoneTfAccess;
    int32_t targetBoneTfIdx;
    uint64_t neckTfAccess;
    int32_t neckTfIdx;
    BOOL hasNeckBlend;
    uint64_t weaponPtr;
    uint8_t silentGadgetMode;
    uint64_t silentGadgetFn;
    uint32_t silentGadgetPtrOff;
    uint32_t silentGadgetVecOff;
    uint64_t silentGadgetStaticTiRVA;
    uint32_t staticFieldsOff;
    uint32_t weaponAimVtableOffset;
    uint64_t weaponOrigAimFn;
    uint64_t aimObj0;
    uint64_t aimObj1;
    uint64_t aimObj2;
    uint64_t fireVbPtrs[3];
    uint64_t scopeVbPtrs[2];
    uint32_t vbPressedOff;
    uint32_t lastAimOff;
    uint32_t auxAimOff;
    uint32_t pointOff;
    uint32_t weaponMmekOff;
    uint32_t mmekAimOff;
    uint32_t stateObjOff;
    uint32_t stateFiringOff;
    uint32_t stateMgrOff;
    uint32_t stateCurFiringOff;
    float boneYBias;
    FFVec3 camPos;
    FFVec3 velLead;
    FFVec3 targetWorld;
    double expiresAt;
} FFSilentBulletTrackState;

static FFSilentBulletTrackState gSilentBT;
static pthread_mutex_t gSilentBTLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gSilentBTCond = PTHREAD_COND_INITIALIZER;
static BOOL gSilentBTWorkerStarted = NO;
static atomic_bool gSilentBTActiveAtomic = false;

static void FFResolveSilentWeaponMmekAim(uint64_t weaponPtr,
                                         uint32_t weaponMmekOff,
                                         uint32_t mmekAimOff,
                                         uint64_t avoid0,
                                         uint64_t avoid1,
                                         uint64_t *outMmekAim) {
    if (outMmekAim) *outMmekAim = 0;
    if (!outMmekAim || !FFIsUserPtr(weaponPtr) || !weaponMmekOff || !mmekAimOff) return;
    uint64_t mmek = FFStripTBI(FFProcReadU64(weaponPtr + weaponMmekOff));
    if (!FFIsUserPtr(mmek)) return;
    uint64_t aimObj = FFStripTBI(FFProcReadU64(mmek + mmekAimOff));
    if (!FFIsUserPtr(aimObj) || aimObj == avoid0 || aimObj == avoid1) return;
    if (!FFReadValidObjectKlass(aimObj)) return;
    *outMmekAim = aimObj;
}

static BOOL FFReadTransformHierarchyUncached(uint64_t tfAccess, int32_t index, FFVec3 *outPos) {
    if (!FFIsUserPtr(tfAccess) || index < 0 || index > 65536 || !outPos) return NO;
    struct {
        uint64_t matrixArray;
        uint64_t parentArray;
    } pair = {0, 0};
    if (!FFProcMemRead(tfAccess + 0x18, &pair, sizeof(pair))) return NO;
    if (!FFIsUserPtr(pair.matrixArray) || !FFIsUserPtr(pair.parentArray)) return NO;

    FFTransformNode node = {0};
    int32_t parentIdx = -1;
    if (!FFProcMemRead(pair.matrixArray + (uint64_t)index * sizeof(FFTransformNode), &node, sizeof(node)) ||
        !FFProcMemRead(pair.parentArray + (uint64_t)index * 4ULL, &parentIdx, sizeof(parentIdx))) {
        return NO;
    }
    if (!isfinite(node.pos.x) || !isfinite(node.pos.y) || !isfinite(node.pos.z)) return NO;
    FFVec3 pos = {node.pos.x, node.pos.y, node.pos.z};

    for (int depth = 0; depth < 24 && parentIdx >= 0 && parentIdx < 65536; ++depth) {
        FFTransformNode pnode = {0};
        int32_t nextParent = -1;
        if (!FFProcMemRead(pair.matrixArray + (uint64_t)parentIdx * sizeof(FFTransformNode), &pnode, sizeof(pnode)) ||
            !FFProcMemRead(pair.parentArray + (uint64_t)parentIdx * 4ULL, &nextParent, sizeof(nextParent))) {
            return NO;
        }
        FFVec3 scaled = {pos.x * pnode.scale.x, pos.y * pnode.scale.y, pos.z * pnode.scale.z};
        FFVec3 rotated = FFRotateByQuat(pnode.rot, scaled);
        pos.x = rotated.x + pnode.pos.x;
        pos.y = rotated.y + pnode.pos.y;
        pos.z = rotated.z + pnode.pos.z;
        parentIdx = nextParent;
    }
    if (!isfinite(pos.x) || !isfinite(pos.y) || !isfinite(pos.z)) return NO;
    *outPos = pos;
    return YES;
}

static BOOL FFValidateAimPointSlot(uint64_t obj, uint32_t pointOff) {
    if (!FFIsUserPtr(obj) || !pointOff) return NO;
    if (!FFReadValidObjectKlass(obj)) return NO;
    FFVec3 curPt = {0};
    if (!FFProcMemRead(obj + pointOff, &curPt, sizeof(curPt))) return NO;
    if (!isfinite(curPt.x) || !isfinite(curPt.y) || !isfinite(curPt.z)) return NO;
    if (FFV3LenSq(curPt) <= 0.25f) return NO;
    return YES;
}

static BOOL FFApplyBulletTrackPoint(uint64_t localPlayer,
                                    uint64_t weaponPtr,
                                    uint32_t lastAimOff,
                                    uint32_t auxAimOff,
                                    uint32_t weaponMmekOff,
                                    uint32_t mmekAimOff,
                                    uint32_t pointOff,
                                    FFVec3 camPos,
                                    FFVec3 targetWorld,
                                    BOOL writeNow,
                                    uint64_t *outPtr0,
                                    uint64_t *outPtr1,
                                    uint64_t *outPtr2) {
    if (outPtr0) *outPtr0 = 0;
    if (outPtr1) *outPtr1 = 0;
    if (outPtr2) *outPtr2 = 0;
    if (!FFIsUserPtr(localPlayer) || !pointOff || (!lastAimOff && !auxAimOff)) return NO;
    if (!isfinite(targetWorld.x) || !isfinite(targetWorld.y) || !isfinite(targetWorld.z)) return NO;
    if (FFV3LenSq(targetWorld) <= 0.25f) return NO;
    float targetDist = FFV3Dist(camPos, targetWorld);
    if (!isfinite(targetDist) || targetDist < 0.20f || targetDist > 350.0f) return NO;

    uint64_t ptrs[3] = {0, 0, 0};
    if (lastAimOff) {
        uint64_t p0 = FFStripTBI(FFProcReadU64(localPlayer + lastAimOff));
        if (FFValidateAimPointSlot(p0, pointOff)) ptrs[0] = p0;
    }
    if (auxAimOff) {
        uint64_t p1 = FFStripTBI(FFProcReadU64(localPlayer + auxAimOff));
        if (p1 != ptrs[0] && FFValidateAimPointSlot(p1, pointOff)) ptrs[1] = p1;
    }
    if (FFIsUserPtr(weaponPtr) && weaponMmekOff && mmekAimOff) {
        uint64_t p2 = 0;
        FFResolveSilentWeaponMmekAim(weaponPtr, weaponMmekOff, mmekAimOff, ptrs[0], ptrs[1], &p2);
        if (p2 && FFValidateAimPointSlot(p2, pointOff)) ptrs[2] = p2;
    }
    if (outPtr0) *outPtr0 = ptrs[0];
    if (outPtr1) *outPtr1 = ptrs[1];
    if (outPtr2) *outPtr2 = ptrs[2];

    if (!writeNow) {
        return (ptrs[0] != 0 || ptrs[1] != 0 || ptrs[2] != 0);
    }

    BOOL syncedAny = NO;
    for (int i = 0; i < 3; ++i) {
        uint64_t obj = ptrs[i];
        if (!obj) continue;
        // Unconditional 12-byte point write (QBL WriteVec3): never skip when curPt looks close so burst transitions stay locked.
        if (FFProcMemWriteNoReadback(obj + pointOff, &targetWorld, sizeof(targetWorld))) {
            syncedAny = YES;
        }
    }
    return syncedAny;
}

static void FFWorkerPollLiveTriggers(const FFSilentBulletTrackState *snap,
                                     BOOL *outFiring,
                                     BOOL *outSighting) {
    BOOL firing = NO;
    BOOL sighting = NO;
    if (snap->weaponPtr) {
        if (snap->stateObjOff && snap->stateFiringOff) {
            uint64_t stateObj = FFStripTBI(FFProcReadU64(snap->weaponPtr + snap->stateObjOff));
            if (FFIsUserPtr(stateObj) && (FFProcReadU8(stateObj + snap->stateFiringOff) & 1U) != 0) {
                firing = YES;
            }
        }
        if (!firing && snap->stateMgrOff && snap->stateCurFiringOff) {
            uint64_t stateMgr = FFStripTBI(FFProcReadU64(snap->weaponPtr + snap->stateMgrOff));
            if (FFIsUserPtr(stateMgr) && FFProcReadU8(stateMgr + snap->stateCurFiringOff) != 0) {
                firing = YES;
            }
        }
    }
    if (!firing && snap->vbPressedOff) {
        for (int i = 0; i < 3; ++i) {
            uint64_t vb = snap->fireVbPtrs[i];
            if (FFIsUserPtr(vb) && FFProcReadU8(vb + snap->vbPressedOff) != 0) {
                firing = YES;
                break;
            }
        }
    }
    if (snap->vbPressedOff && (snap->aimTrigger == 2 || snap->aimTrigger >= 3)) {
        for (int i = 0; i < 2; ++i) {
            uint64_t vb = snap->scopeVbPtrs[i];
            if (FFIsUserPtr(vb) && FFProcReadU8(vb + snap->vbPressedOff) != 0) {
                sighting = YES;
                break;
            }
        }
    }
    if (outFiring) *outFiring = firing;
    if (outSighting) *outSighting = sighting;
}

static void FFClearSilentVtablePatchLocked(pid_t pid) {
    if (gSilentPatch.active) {
        pid_t attachedPID = FFProcMemCurrentPID();
        pid_t cmpPID = (pid > 1) ? pid : gSilentPatch.activePID;
        BOOL canWrite = (gSilentPatch.activePID > 1 && cmpPID == gSilentPatch.activePID && attachedPID == gSilentPatch.activePID);
        if (canWrite) {
            if (FFIsUserPtr(gSilentPatch.patchedKlass) && gSilentPatch.patchedVoff >= 0x138U && gSilentPatch.origVtableFn) {
                uint64_t curFn = 0;
                if (FFProcReadU64Resilient(gSilentPatch.patchedKlass + gSilentPatch.patchedVoff, &curFn) &&
                    FFStripTBI(curFn) == gSilentPatch.silentGadgetFn) {
                    FFProcMemWrite(gSilentPatch.patchedKlass + gSilentPatch.patchedVoff,
                                   &gSilentPatch.origVtableFn, sizeof(gSilentPatch.origVtableFn));
                }
            }
            if (gSilentPatch.hasSavedStorage && FFIsUserPtr(gSilentPatch.storageAddr)) {
                FFProcMemWrite(gSilentPatch.storageAddr, gSilentPatch.origStorage, sizeof(gSilentPatch.origStorage));
            }
        }
        memset(&gSilentPatch, 0, sizeof(gSilentPatch));
    }
    atomic_store(&gSilentPatchActiveAtomic, false);
}

static void FFClearSilentVtablePatchOnly(pid_t pid) {
    pthread_mutex_lock(&gSilentPatchLock);
    FFClearSilentVtablePatchLocked(pid);
    pthread_mutex_unlock(&gSilentPatchLock);
}

static BOOL FFApplySilentVtableQuatPatch(pid_t pid,
                                         uint64_t ufBase,
                                         uint32_t resetGen,
                                         uint64_t localWeapon,
                                         uint8_t silentGadgetMode,
                                         uint64_t silentGadgetFn,
                                         uint32_t silentGadgetPtrOff,
                                         uint32_t silentGadgetVecOff,
                                         uint64_t silentGadgetStaticTiRVA,
                                         uint32_t staticFieldsOff,
                                         uint32_t weaponAimVtableOffset,
                                         uint64_t weaponOrigAimFn,
                                         FFVec3 aimDelta,
                                         BOOL forceSlotVerify) {
    if (pid <= 1 || !FFIsUserPtr(localWeapon) || silentGadgetFn == 0 ||
        silentGadgetMode < 1 || silentGadgetMode > 3 || weaponAimVtableOffset < 0x138U) {
        return NO;
    }
    FFQuat targetQ = FFLookRotationQuat(aimDelta);
    if (!isfinite(targetQ.x) || !isfinite(targetQ.y) || !isfinite(targetQ.z) || !isfinite(targetQ.w)) {
        return NO;
    }

    BOOL vtableOK = NO;
    pthread_mutex_lock(&gSilentPatchLock);
    if (gSilentPatch.active && (gSilentPatch.activePID != pid || gSilentPatch.resetGen != resetGen)) {
        FFClearSilentVtablePatchLocked(pid);
    }

    BOOL fastReuse = (!forceSlotVerify && gSilentPatch.active &&
                      gSilentPatch.activePID == pid &&
                      gSilentPatch.resetGen == resetGen &&
                      gSilentPatch.weaponPtr == localWeapon &&
                      gSilentPatch.patchedVoff == weaponAimVtableOffset &&
                      gSilentPatch.silentGadgetFn == silentGadgetFn &&
                      FFIsUserPtr(gSilentPatch.storageAddr));
    if (fastReuse) {
        BOOL needWriteQ = (!gSilentPatch.hasLastQuat ||
                           fabsf(gSilentPatch.lastQuat.x - targetQ.x) > 1e-5f ||
                           fabsf(gSilentPatch.lastQuat.y - targetQ.y) > 1e-5f ||
                           fabsf(gSilentPatch.lastQuat.z - targetQ.z) > 1e-5f ||
                           fabsf(gSilentPatch.lastQuat.w - targetQ.w) > 1e-5f);
        if (!needWriteQ || FFProcMemWriteNoReadback(gSilentPatch.storageAddr, &targetQ, sizeof(targetQ))) {
            if (needWriteQ) {
                gSilentPatch.lastQuat = targetQ;
                gSilentPatch.hasLastQuat = YES;
            }
            vtableOK = YES;
        } else {
            FFClearSilentVtablePatchLocked(pid);
        }
        pthread_mutex_unlock(&gSilentPatchLock);
        return vtableOK;
    }

    uint64_t storageAddr = 0;
    if (silentGadgetMode == 1) {
        if (silentGadgetVecOff >= 0x10U &&
            !(silentGadgetVecOff >= 0x568U && silentGadgetVecOff < 0x5a8U)) {
            storageAddr = localWeapon + silentGadgetVecOff;
        }
    } else if (silentGadgetMode == 2) {
        if (silentGadgetPtrOff >= 0x10U && silentGadgetVecOff >= 0x10U) {
            uint64_t subObj = 0;
            if (FFProcReadU64Resilient(localWeapon + silentGadgetPtrOff, &subObj) &&
                FFReadValidObjectKlass(subObj)) {
                storageAddr = FFStripTBI(subObj) + silentGadgetVecOff;
            }
        }
    } else if (silentGadgetMode == 3 && silentGadgetStaticTiRVA != 0 && ufBase != 0) {
        uint64_t clsPtr = 0;
        uint32_t cctor = 0;
        uint64_t sf = 0;
        if (FFProcReadU64Resilient(ufBase + silentGadgetStaticTiRVA, &clsPtr)) {
            clsPtr = FFStripTBI(clsPtr);
            if (FFIsUserPtr(clsPtr)) {
                BOOL cctorOK = FFProcMemRead(clsPtr + 0xe0U, &cctor, sizeof(cctor));
                if (!cctorOK) {
                    FFProcMemFlushTLB();
                    cctorOK = FFProcMemRead(clsPtr + 0xe0U, &cctor, sizeof(cctor));
                }
                if (cctorOK && cctor != 0 &&
                    FFProcReadU64Resilient(clsPtr + (staticFieldsOff ?: 0xb8U), &sf)) {
                    sf = FFStripTBI(sf);
                    if (FFIsUserPtr(sf)) {
                        storageAddr = sf + silentGadgetVecOff;
                    }
                }
            }
        }
    }

    uint64_t weaponKlass = FFReadValidObjectKlass(localWeapon);
    if (!weaponKlass) {
        snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "badWpnCls");
    } else if (!FFIsUserPtr(storageAddr)) {
        snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "noStorage(m=%u)", (unsigned)silentGadgetMode);
    }
    if (weaponKlass && FFIsUserPtr(storageAddr)) {
        if (gSilentPatch.active && (gSilentPatch.patchedKlass != weaponKlass || gSilentPatch.storageAddr != storageAddr)) {
            FFClearSilentVtablePatchLocked(pid);
        }
        uint64_t slotPair[2] = {0, 0};
        BOOL slotReadOK = FFProcMemRead(weaponKlass + weaponAimVtableOffset, slotPair, sizeof(slotPair));
        if (!slotReadOK) {
            FFProcMemFlushTLB();
            slotReadOK = FFProcMemRead(weaponKlass + weaponAimVtableOffset, slotPair, sizeof(slotPair));
        }
        if (!slotReadOK) {
            snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "slotReadFail");
        } else {
            uint64_t curSlotFn = FFStripTBI(slotPair[0]);
            uint64_t curMethodInfo = FFStripTBI(slotPair[1]);
            uint64_t recoveredOrigFn = 0;
            if (weaponOrigAimFn != 0 && curSlotFn == weaponOrigAimFn) {
                recoveredOrigFn = curSlotFn;
            } else if (curSlotFn == silentGadgetFn) {
                if (gSilentPatch.active && gSilentPatch.patchedKlass == weaponKlass && gSilentPatch.origVtableFn != 0) {
                    recoveredOrigFn = gSilentPatch.origVtableFn;
                } else if (FFIsUserPtr(curMethodInfo)) {
                    uint64_t miFn = 0;
                    if (FFProcReadU64Resilient(curMethodInfo, &miFn)) {
                        miFn = FFStripTBI(miFn);
                        if (weaponOrigAimFn != 0 && miFn == weaponOrigAimFn) {
                            recoveredOrigFn = weaponOrigAimFn;
                        } else if (ufBase != 0 && miFn >= ufBase && miFn < ufBase + 0x20000000ULL &&
                                   miFn != silentGadgetFn) {
                            recoveredOrigFn = miFn;
                        }
                    }
                }
            } else if (ufBase != 0 && curSlotFn >= ufBase && curSlotFn < ufBase + 0x20000000ULL &&
                       FFIsUserPtr(curMethodInfo)) {
                uint64_t miFn = 0;
                if (FFProcReadU64Resilient(curMethodInfo, &miFn)) {
                    miFn = FFStripTBI(miFn);
                    if (miFn == curSlotFn || (miFn >= ufBase && miFn < ufBase + 0x20000000ULL)) {
                        recoveredOrigFn = curSlotFn;
                    }
                }
            }
            if (!recoveredOrigFn) {
                snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "slotMismatch(%#llx)",
                         (unsigned long long)curSlotFn);
            } else {
                if (!gSilentPatch.active) {
                    uint64_t curWords[2] = {0, 0};
                    BOOL curReadOK = FFProcMemRead(storageAddr, curWords, sizeof(curWords));
                    if (!curReadOK) {
                        FFProcMemFlushTLB();
                        curReadOK = FFProcMemRead(storageAddr, curWords, sizeof(curWords));
                    }
                    if (curReadOK &&
                        FFReadValidObjectKlass(curWords[0]) == 0 && FFReadValidObjectKlass(curWords[1]) == 0) {
                        gSilentPatch.active = YES;
                        gSilentPatch.activePID = pid;
                        gSilentPatch.resetGen = resetGen;
                        gSilentPatch.weaponPtr = localWeapon;
                        gSilentPatch.patchedKlass = weaponKlass;
                        gSilentPatch.patchedVoff = weaponAimVtableOffset;
                        gSilentPatch.origVtableFn = recoveredOrigFn;
                        gSilentPatch.silentGadgetFn = silentGadgetFn;
                        gSilentPatch.storageAddr = storageAddr;
                        gSilentPatch.hasLastQuat = NO;
                        memcpy(gSilentPatch.origStorage, curWords, sizeof(gSilentPatch.origStorage));
                        gSilentPatch.hasSavedStorage = YES;
                        atomic_store(&gSilentPatchActiveAtomic, true);
                    } else {
                        snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), curReadOK ? "storObjPtr" : "storReadFail");
                    }
                }
                if (gSilentPatch.active) {
                    gSilentPatch.weaponPtr = localWeapon;
                    BOOL needWriteQ = (!gSilentPatch.hasLastQuat ||
                                       fabsf(gSilentPatch.lastQuat.x - targetQ.x) > 1e-5f ||
                                       fabsf(gSilentPatch.lastQuat.y - targetQ.y) > 1e-5f ||
                                       fabsf(gSilentPatch.lastQuat.z - targetQ.z) > 1e-5f ||
                                       fabsf(gSilentPatch.lastQuat.w - targetQ.w) > 1e-5f);
                    BOOL qWriteOK = YES;
                    if (needWriteQ) {
                        qWriteOK = FFProcMemWriteNoReadback(gSilentPatch.storageAddr, &targetQ, sizeof(targetQ));
                        if (qWriteOK) {
                            gSilentPatch.lastQuat = targetQ;
                            gSilentPatch.hasLastQuat = YES;
                        } else {
                            snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "qWriteFail");
                            FFClearSilentVtablePatchLocked(pid);
                        }
                    }
                    if (qWriteOK) {
                        if (curSlotFn != silentGadgetFn) {
                            uint64_t gadgetFn = silentGadgetFn;
                            if (FFProcMemWrite(weaponKlass + weaponAimVtableOffset, &gadgetFn, sizeof(gadgetFn))) {
                                vtableOK = YES;
                                snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "ok(m=%u,cls=%#llx,st=%#llx)",
                                         (unsigned)silentGadgetMode,
                                         (unsigned long long)weaponKlass,
                                         (unsigned long long)storageAddr);
                            } else {
                                snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "vtWriteFail");
                                FFClearSilentVtablePatchLocked(pid);
                            }
                        } else {
                            vtableOK = YES;
                            snprintf(gSilentPatchLastDiag, sizeof(gSilentPatchLastDiag), "ok(m=%u,cls=%#llx,st=%#llx)",
                                     (unsigned)silentGadgetMode,
                                     (unsigned long long)weaponKlass,
                                     (unsigned long long)storageAddr);
                        }
                    }
                }
            }
        }
    }
    pthread_mutex_unlock(&gSilentPatchLock);
    return vtableOK;
}

static void *FFSilentBTWorkerMain(void *unused) {
    (void)unused;
    for (;;) {
        FFSilentBulletTrackState snap;
        pthread_mutex_lock(&gSilentBTLock);
        while (!gSilentBT.active || !gSilentBT.workerEngaged || !FFIsUserPtr(gSilentBT.localPlayer)) {
            pthread_cond_wait(&gSilentBTCond, &gSilentBTLock);
        }
        snap = gSilentBT;
        pthread_mutex_unlock(&gSilentBTLock);

        double lastBoneRefreshSec = 0.0;
        double lastWriteSec = 0.0;
        double lastSlotVerifySec = 0.0;
        double fireHoldUntilSec = snap.triggerSatisfied ? (FFNowSeconds() + 0.06) : 0.0;
        uint64_t ptr0 = snap.aimObj0;
        uint64_t ptr1 = snap.aimObj1;
        uint64_t ptr2 = snap.aimObj2;
        uint64_t lastWPtr0 = 0, lastWPtr1 = 0, lastWPtr2 = 0;
        FFVec3 lastWrittenTarget = {0, 0, 0};
        BOOL wasWriting = NO;
        BOOL liveFiring = NO;
        BOOL liveSighting = NO;

        for (uint32_t iter = 0; ; ++iter) {
            if ((iter & 7U) == 0U && iter > 0U) {
                pthread_mutex_lock(&gSilentBTLock);
                BOOL keepRunning = (gSilentBT.active && gSilentBT.workerEngaged &&
                                    gSilentBT.resetGen == snap.resetGen &&
                                    FFIsUserPtr(gSilentBT.localPlayer));
                if (keepRunning) {
                    snap = gSilentBT;
                    if (snap.aimObj0) ptr0 = snap.aimObj0;
                    if (snap.aimObj1) ptr1 = snap.aimObj1;
                    if (snap.aimObj2) ptr2 = snap.aimObj2;
                }
                pthread_mutex_unlock(&gSilentBTLock);
                if (!keepRunning) break;
            }

            double now = FFNowSeconds();
            if (now > snap.expiresAt || FFProcMemCurrentPID() != snap.activePID) {
                FFClearSilentVtablePatchOnly(snap.activePID);
                pthread_mutex_lock(&gSilentBTLock);
                if (gSilentBT.resetGen == snap.resetGen && now > gSilentBT.expiresAt) {
                    gSilentBT.active = NO;
                    gSilentBT.workerEngaged = NO;
                    atomic_store(&gSilentBTActiveAtomic, false);
                }
                pthread_mutex_unlock(&gSilentBTLock);
                break;
            }

            BOOL didRefreshPtrs = ((iter & 15U) == 0U || (!ptr0 && !ptr1));
            if (didRefreshPtrs) {
                FFWorkerPollLiveTriggers(&snap, &liveFiring, &liveSighting);
                if (liveFiring) {
                    fireHoldUntilSec = now + 0.220;
                    atomic_store(&gSilentWorkerFireUntilMs, (uint64_t)(now * 1000.0) + 240ULL);
                } else if (liveSighting && (snap.aimTrigger == 2 || snap.aimTrigger >= 3)) {
                    atomic_store(&gSilentWorkerFireUntilMs, (uint64_t)(now * 1000.0) + 120ULL);
                }
                uint64_t p0 = snap.lastAimOff ? FFStripTBI(FFProcReadU64(snap.localPlayer + snap.lastAimOff)) : 0;
                uint64_t p1 = snap.auxAimOff ? FFStripTBI(FFProcReadU64(snap.localPlayer + snap.auxAimOff)) : 0;
                if (FFValidateAimPointSlot(p0, snap.pointOff)) ptr0 = p0; else ptr0 = 0;
                if (p1 != ptr0 && FFValidateAimPointSlot(p1, snap.pointOff)) ptr1 = p1; else ptr1 = 0;
                uint64_t p2 = 0;
                if (FFIsUserPtr(snap.weaponPtr) && snap.weaponMmekOff && snap.mmekAimOff) {
                    FFResolveSilentWeaponMmekAim(snap.weaponPtr, snap.weaponMmekOff, snap.mmekAimOff, ptr0, ptr1, &p2);
                    if (p2 && !FFValidateAimPointSlot(p2, snap.pointOff)) p2 = 0;
                }
                ptr2 = p2;
            } else if ((iter & 1U) == 0U && !liveFiring && snap.aimTrigger != 0) {
                FFWorkerPollLiveTriggers(&snap, &liveFiring, &liveSighting);
                if (liveFiring) {
                    fireHoldUntilSec = now + 0.220;
                    atomic_store(&gSilentWorkerFireUntilMs, (uint64_t)(now * 1000.0) + 240ULL);
                } else if (liveSighting && (snap.aimTrigger == 2 || snap.aimTrigger >= 3)) {
                    atomic_store(&gSilentWorkerFireUntilMs, (uint64_t)(now * 1000.0) + 120ULL);
                }
            }

            if ((now - lastBoneRefreshSec) >= 0.0020 &&
                snap.targetBoneTfAccess && snap.targetBoneTfIdx >= 0) {
                FFVec3 liveBone = {0};
                if (FFReadTransformHierarchyUncached(snap.targetBoneTfAccess, snap.targetBoneTfIdx, &liveBone) &&
                    isfinite(liveBone.x) && FFV3LenSq(liveBone) > 0.25f &&
                    FFV3Dist(liveBone, snap.targetWorld) < 2.5f) {
                    FFVec3 skullPos = {liveBone.x, liveBone.y + snap.boneYBias, liveBone.z};
                    if (snap.hasNeckBlend && snap.neckTfAccess && snap.neckTfIdx >= 0) {
                        FFVec3 liveNeck = {0};
                        if (FFReadTransformHierarchyUncached(snap.neckTfAccess, snap.neckTfIdx, &liveNeck) &&
                            isfinite(liveNeck.x)) {
                            FFVec3 neckToHead = FFV3Sub(liveBone, liveNeck);
                            float hnDist = FFV3Len(neckToHead);
                            if (isfinite(hnDist) && hnDist >= 0.04f && hnDist <= 0.35f) {
                                float upShift = fminf(0.026f, fmaxf(0.014f, hnDist * 0.14f));
                                float s = upShift / hnDist;
                                skullPos = (FFVec3){
                                    liveBone.x + neckToHead.x * s,
                                    liveBone.y + neckToHead.y * s,
                                    liveBone.z + neckToHead.z * s
                                };
                            }
                        }
                    }
                    snap.targetWorld = FFV3Add(skullPos, snap.velLead);
                }
                lastBoneRefreshSec = now;
            }

            BOOL fireActive = (liveFiring || now < fireHoldUntilSec);
            BOOL shouldWrite = snap.triggerSatisfied;
            if (!shouldWrite) {
                switch (snap.aimTrigger) {
                    case 0: shouldWrite = YES; break;
                    case 1: shouldWrite = fireActive; break;
                    case 2: shouldWrite = liveSighting; break;
                    default: shouldWrite = (fireActive || liveSighting); break;
                }
            }

            if (!shouldWrite) {
                if (wasWriting) {
                    FFClearSilentVtablePatchOnly(snap.activePID);
                    wasWriting = NO;
                }
                // Armed inside FOV waiting for finger-down: ~500us poll catches Bullet #1 without choking KRWAPILock
                usleep(500);
                continue;
            }

            double minWriteGapSec = fireActive ? 0.0012 : 0.0040;
            BOOL needWrite = (!wasWriting ||
                              ptr0 != lastWPtr0 || ptr1 != lastWPtr1 || ptr2 != lastWPtr2 ||
                              FFV3Dist(lastWrittenTarget, snap.targetWorld) > 0.002f ||
                              (now - lastWriteSec) >= minWriteGapSec);
            if (needWrite) {
                float distToTarget = FFV3Dist(snap.camPos, snap.targetWorld);
                if (isfinite(distToTarget) && distToTarget >= 0.20f && distToTarget <= 350.0f &&
                    FFV3LenSq(snap.targetWorld) > 0.25f) {
                    if (ptr0) FFProcMemWriteNoReadback(ptr0 + snap.pointOff, &snap.targetWorld, sizeof(snap.targetWorld));
                    if (ptr1) FFProcMemWriteNoReadback(ptr1 + snap.pointOff, &snap.targetWorld, sizeof(snap.targetWorld));
                    if (ptr2) FFProcMemWriteNoReadback(ptr2 + snap.pointOff, &snap.targetWorld, sizeof(snap.targetWorld));
                    if (snap.canVtableGadget && FFIsUserPtr(snap.weaponPtr)) {
                        BOOL forceSlot = (!wasWriting || (now - lastSlotVerifySec) >= 0.045);
                        FFVec3 delta = FFV3Sub(snap.targetWorld, snap.camPos);
                        FFApplySilentVtableQuatPatch(snap.activePID,
                                                     snap.ufBase,
                                                     snap.resetGen,
                                                     snap.weaponPtr,
                                                     snap.silentGadgetMode,
                                                     snap.silentGadgetFn,
                                                     snap.silentGadgetPtrOff,
                                                     snap.silentGadgetVecOff,
                                                     snap.silentGadgetStaticTiRVA,
                                                     snap.staticFieldsOff,
                                                     snap.weaponAimVtableOffset,
                                                     snap.weaponOrigAimFn,
                                                     delta,
                                                     forceSlot);
                        if (forceSlot) lastSlotVerifySec = now;
                    }
                    lastWrittenTarget = snap.targetWorld;
                    lastWriteSec = now;
                    lastWPtr0 = ptr0;
                    lastWPtr1 = ptr1;
                    lastWPtr2 = ptr2;
                    wasWriting = YES;
                }
            }

            // Pace KRWAPILock access so main ESP/camera matrix reads never starve while holding fire
            usleep(fireActive ? 350 : 900);
        }
    }
    return NULL;
}

static void FFClearSilentAimTarget(pid_t pid, uint64_t localPlayer, uint64_t followCam, const FFGameOffsets *off) {
    (void)localPlayer;
    (void)followCam;
    (void)off;
    FFClearSilentVtablePatchOnly(pid);
    atomic_store(&gSilentWorkerFireUntilMs, 0ULL);
    pthread_mutex_lock(&gSilentBTLock);
    memset(&gSilentBT, 0, sizeof(gSilentBT));
    atomic_store(&gSilentBTActiveAtomic, false);
    pthread_mutex_unlock(&gSilentBTLock);
    gSilentHoldUntilSec = 0.0;
    gSilentTargetActive = NO;
}

/// True Camera-Decoupled Silent Aim:
/// 1) Redirects `LLKBKJNHFAO::AMLKJPOJPCL` (`weaponKlass + weaponAimVtableOffset`) to a verified 4-float getter
///    gadget (Mode 1/2/3) so `LGBKKKEAOEF` bends the actual hitscan damage ray directly onto the target skull.
/// 2) Continuously writes `JNHPMNJDKEN.point` (+0x28) on `LastAimingInfoFromWeapon` (+0xf18), `BDIDJEBPDHD` (+0xf20),
///    and `MMEKAHLMNPB->+0x28` in parallel so client bullet tracers & sparks lock onto the same target bone.
/// Never touches +0x18/+0x20/+0x58/+0xf30 or FollowCamera.
static BOOL FFWriteSilentAimTarget(pid_t pid,
                                    uint64_t ufBase,
                                    uint64_t localPlayer,
                                    uint64_t localWeapon,
                                    uint64_t followCam,
                                    uint64_t targetPlayer,
                                    uint64_t targetBoneNode,
                                    uint64_t neckBoneNode,
                                    BOOL hasNeckBlend,
                                    float boneYBias,
                                    FFVec3 rayOrigin,
                                    FFVec3 targetWorld,
                                    FFVec3 velLead,
                                    int32_t aimTrigger,
                                    BOOL isFiring,
                                    BOOL isSighting,
                                    const FFGameOffsets *off) {
    if (!FFIsUserPtr(localPlayer) || !FFIsUserPtr(targetPlayer) || !off) {
        FFClearSilentAimTarget(pid, localPlayer, followCam, off);
        return NO;
    }

    BOOL canBulletTrack = (off->playerLastAimInfoOffset != 0 && off->aimInfoPointOffset != 0);
    BOOL canVtableGadget = (FFIsUserPtr(localWeapon) && off->silentGadgetFn != 0 &&
                            (off->silentGadgetMode >= 1 && off->silentGadgetMode <= 3) &&
                            off->weaponAimVtableOffset != 0);
    if (!canBulletTrack && !canVtableGadget) {
        FFClearSilentAimTarget(pid, localPlayer, followCam, off);
        return NO;
    }

    double nowSec = FFNowSeconds();
    uint64_t nowMs = (uint64_t)(nowSec * 1000.0);
    BOOL btCurrentlyActive = atomic_load(&gSilentBTActiveAtomic);
    BOOL vtablePatchActive = atomic_load(&gSilentPatchActiveAtomic);
    BOOL workerTrigActive = (nowMs < atomic_load(&gSilentWorkerFireUntilMs));
    BOOL triggerActive = NO;
    switch (aimTrigger) {
        case 0: triggerActive = YES; break;
        case 1: triggerActive = (isFiring || workerTrigActive); break;
        case 2: triggerActive = (isSighting || workerTrigActive); break;
        default: triggerActive = (isFiring || isSighting || workerTrigActive); break;
    }
    if ((aimTrigger == 1 || aimTrigger >= 3) && isFiring) {
        gSilentHoldUntilSec = nowSec + 0.25;
    } else if ((aimTrigger == 1 || aimTrigger >= 3) && !triggerActive && nowSec < gSilentHoldUntilSec &&
               (btCurrentlyActive || vtablePatchActive)) {
        triggerActive = YES;
    }

    // Keep worker armed while enemy is inside FOV so Bullet #1 bends on contact without waiting for HUD tick.
    if (!triggerActive && !canBulletTrack && !canVtableGadget) {
        FFClearSilentAimTarget(pid, localPlayer, followCam, off);
        return NO;
    }

    FFVec3 delta = FFV3Sub(targetWorld, rayOrigin);
    float dlen = FFV3Len(delta);
    if (!isfinite(dlen) || dlen < 0.20f || dlen > 350.0f) {
        FFClearSilentAimTarget(pid, localPlayer, followCam, off);
        return NO;
    }

    // 1. Primary QBL Bullet Track (+0xf18 & +0xf20 & MMEK->+0x28 -> +0x28 point, 12 bytes) + wake continuous worker
    BOOL btOK = NO;
    {
        uint64_t obj0 = 0, obj1 = 0, obj2 = 0;
        if (canBulletTrack) {
            btOK = FFApplyBulletTrackPoint(localPlayer, localWeapon,
                                           off->playerLastAimInfoOffset, off->playerAuxAimInfoOffset,
                                           off->weaponMmekOffset, off->mmekAimInfoOffset,
                                           off->aimInfoPointOffset, rayOrigin, targetWorld,
                                           triggerActive, &obj0, &obj1, &obj2);
        }
        uint64_t boneTfAccess = 0, neckTfAccess = 0;
        int32_t boneTfIdx = -1, neckTfIdx = -1;
        if (targetBoneNode) {
            FFReadTransformHierarchyRef(targetBoneNode, off, &boneTfAccess, &boneTfIdx);
        }
        if (hasNeckBlend && neckBoneNode) {
            FFReadTransformHierarchyRef(neckBoneNode, off, &neckTfAccess, &neckTfIdx);
        }

        // Cache UCH virtual fire/scope button pointers per localPlayer so worker can poll fire at ~35us latency.
        static uint64_t sCachedVbPlayer = 0;
        static uint32_t sCachedVbGen = 0;
        static uint64_t sFireVbs[3] = {0, 0, 0};
        static uint64_t sScopeVbs[2] = {0, 0};
        if (sCachedVbGen != gSceneResetGen || sCachedVbPlayer != localPlayer ||
            (!sFireVbs[0] && !sFireVbs[1] && !sFireVbs[2])) {
            sCachedVbGen = gSceneResetGen;
            sCachedVbPlayer = localPlayer;
            memset(sFireVbs, 0, sizeof(sFireVbs));
            memset(sScopeVbs, 0, sizeof(sScopeVbs));
            uint64_t uch = off->playerUserControlHandlerOffset
                ? FFProcReadU64(localPlayer + off->playerUserControlHandlerOffset) : 0;
            uint64_t arr = (FFIsUserPtr(uch) && off->uchCachedButtonsOffset)
                ? FFProcReadU64(uch + off->uchCachedButtonsOffset) : 0;
            if (FFIsUserPtr(arr)) {
                uint32_t len = FFProcReadU32(arr + 0x18);
                if (len > 45 && len <= 256) {
                    uint64_t ptrs[48] = {0};
                    if (FFProcMemRead(arr + 0x20, ptrs, 48U * sizeof(uint64_t))) {
                        sFireVbs[0] = FFIsUserPtr(ptrs[18]) ? ptrs[18] : 0;
                        sFireVbs[1] = FFIsUserPtr(ptrs[36]) ? ptrs[36] : 0;
                        sFireVbs[2] = FFIsUserPtr(ptrs[44]) ? ptrs[44] : 0;
                        sScopeVbs[0] = FFIsUserPtr(ptrs[31]) ? ptrs[31] : 0;
                        sScopeVbs[1] = FFIsUserPtr(ptrs[45]) ? ptrs[45] : 0;
                    }
                }
            }
        }

        pthread_mutex_lock(&gSilentBTLock);
        if (!gSilentBTWorkerStarted) {
            pthread_t th;
            if (pthread_create(&th, NULL, FFSilentBTWorkerMain, NULL) == 0) {
                pthread_detach(th);
                gSilentBTWorkerStarted = YES;
            }
        }
        gSilentBT.active = YES;
        gSilentBT.workerEngaged = YES;
        gSilentBT.triggerSatisfied = triggerActive;
        gSilentBT.canVtableGadget = canVtableGadget;
        gSilentBT.activePID = pid;
        gSilentBT.resetGen = gSceneResetGen;
        gSilentBT.aimTrigger = aimTrigger;
        gSilentBT.ufBase = ufBase;
        gSilentBT.localPlayer = localPlayer;
        gSilentBT.targetPlayer = targetPlayer;
        gSilentBT.targetBoneNode = targetBoneNode;
        gSilentBT.targetBoneTfAccess = boneTfAccess;
        gSilentBT.targetBoneTfIdx = boneTfIdx;
        gSilentBT.neckTfAccess = neckTfAccess;
        gSilentBT.neckTfIdx = neckTfIdx;
        gSilentBT.hasNeckBlend = hasNeckBlend;
        gSilentBT.weaponPtr = FFIsUserPtr(localWeapon) ? localWeapon : 0;
        gSilentBT.silentGadgetMode = off->silentGadgetMode;
        gSilentBT.silentGadgetFn = off->silentGadgetFn;
        gSilentBT.silentGadgetPtrOff = off->silentGadgetPtrOff;
        gSilentBT.silentGadgetVecOff = off->silentGadgetVecOff;
        gSilentBT.silentGadgetStaticTiRVA = off->silentGadgetStaticTiRVA;
        gSilentBT.staticFieldsOff = off->il2cppClassStaticFieldsOffset;
        gSilentBT.weaponAimVtableOffset = off->weaponAimVtableOffset;
        gSilentBT.weaponOrigAimFn = off->weaponOrigAimFn;
        gSilentBT.aimObj0 = obj0;
        gSilentBT.aimObj1 = obj1;
        gSilentBT.aimObj2 = obj2;
        memcpy(gSilentBT.fireVbPtrs, sFireVbs, sizeof(sFireVbs));
        memcpy(gSilentBT.scopeVbPtrs, sScopeVbs, sizeof(sScopeVbs));
        gSilentBT.vbPressedOff = off->vbPressedOffset;
        gSilentBT.lastAimOff = off->playerLastAimInfoOffset;
        gSilentBT.auxAimOff = off->playerAuxAimInfoOffset;
        gSilentBT.pointOff = off->aimInfoPointOffset;
        gSilentBT.weaponMmekOff = off->weaponMmekOffset;
        gSilentBT.mmekAimOff = off->mmekAimInfoOffset;
        gSilentBT.stateObjOff = off->weaponStateObjOffset;
        gSilentBT.stateFiringOff = off->weaponStateIsFiringOffset;
        gSilentBT.stateMgrOff = off->weaponStateMgrOffset;
        gSilentBT.stateCurFiringOff = off->weaponStateCurFiringOffset;
        gSilentBT.boneYBias = boneYBias;
        gSilentBT.camPos = rayOrigin;
        gSilentBT.velLead = velLead;
        gSilentBT.targetWorld = targetWorld;
        gSilentBT.expiresAt = nowSec + 0.30;
        atomic_store(&gSilentBTActiveAtomic, triggerActive ? true : false);
        pthread_cond_signal(&gSilentBTCond);
        pthread_mutex_unlock(&gSilentBTLock);
    }

    if (!triggerActive) {
        if (atomic_load(&gSilentPatchActiveAtomic)) FFClearSilentVtablePatchOnly(pid);
        gSilentTargetActive = NO;
        return NO;
    }

    // 2. Steer `LLKBKJNHFAO::AMLKJPOJPCL` vtable (`mode 1/2/3`) in parallel with Bullet Track
    BOOL vtableOK = NO;
    if (canVtableGadget) {
        vtableOK = FFApplySilentVtableQuatPatch(pid,
                                                ufBase,
                                                gSceneResetGen,
                                                localWeapon,
                                                off->silentGadgetMode,
                                                off->silentGadgetFn,
                                                off->silentGadgetPtrOff,
                                                off->silentGadgetVecOff,
                                                off->silentGadgetStaticTiRVA,
                                                off->il2cppClassStaticFieldsOffset,
                                                off->weaponAimVtableOffset,
                                                off->weaponOrigAimFn,
                                                delta,
                                                YES);
    } else if (atomic_load(&gSilentPatchActiveAtomic)) {
        FFClearSilentVtablePatchOnly(pid);
    }

    gSilentTargetActive = (btOK || vtableOK);
    return gSilentTargetActive;
}

void FFSilentAimPostRenderPulse(const FFGameOffsets *off, BOOL silentEnabled, BOOL aimEnabled) {
    if (!silentEnabled || aimEnabled || !off) return;
    pthread_mutex_lock(&gSilentBTLock);
    if (!gSilentBT.active || !gSilentBT.workerEngaged || !gSilentBT.triggerSatisfied ||
        gSilentBT.resetGen != gSceneResetGen || !FFIsUserPtr(gSilentBT.localPlayer)) {
        if (!gSilentBT.active || gSilentBT.resetGen != gSceneResetGen) {
            gSilentBT.active = NO;
            gSilentBT.workerEngaged = NO;
            atomic_store(&gSilentBTActiveAtomic, false);
        }
        pthread_mutex_unlock(&gSilentBTLock);
        return;
    }
    FFSilentBulletTrackState snap = gSilentBT;
    pthread_mutex_unlock(&gSilentBTLock);

    double now = FFNowSeconds();
    if (now > snap.expiresAt) {
        FFClearSilentVtablePatchOnly(snap.activePID);
        pthread_mutex_lock(&gSilentBTLock);
        gSilentBT.active = NO;
        gSilentBT.workerEngaged = NO;
        atomic_store(&gSilentBTActiveAtomic, false);
        pthread_mutex_unlock(&gSilentBTLock);
        return;
    }
    FFVec3 targetPos = snap.targetWorld;
    if (snap.targetBoneNode) {
        FFVec3 liveBone = {0};
        if (FFReadTransformWorldPos(snap.targetBoneNode, off, &liveBone) &&
            isfinite(liveBone.x) && FFV3Dist(liveBone, targetPos) < 2.0f) {
            FFVec3 skullPos = {liveBone.x, liveBone.y + snap.boneYBias, liveBone.z};
            if (snap.hasNeckBlend && snap.neckTfAccess && snap.neckTfIdx >= 0) {
                FFVec3 liveNeck = {0};
                if (FFReadTransformHierarchyUncached(snap.neckTfAccess, snap.neckTfIdx, &liveNeck) &&
                    isfinite(liveNeck.x)) {
                    FFVec3 neckToHead = FFV3Sub(liveBone, liveNeck);
                    float hnDist = FFV3Len(neckToHead);
                    if (isfinite(hnDist) && hnDist >= 0.04f && hnDist <= 0.35f) {
                        float upShift = fminf(0.026f, fmaxf(0.014f, hnDist * 0.14f));
                        float s = upShift / hnDist;
                        skullPos = (FFVec3){
                            liveBone.x + neckToHead.x * s,
                            liveBone.y + neckToHead.y * s,
                            liveBone.z + neckToHead.z * s
                        };
                    }
                }
            }
            targetPos = FFV3Add(skullPos, snap.velLead);
        }
    }
    FFApplyBulletTrackPoint(snap.localPlayer, snap.weaponPtr, snap.lastAimOff, snap.auxAimOff,
                            snap.weaponMmekOff, snap.mmekAimOff, snap.pointOff,
                            snap.camPos, targetPos, YES, NULL, NULL, NULL);
    if (snap.canVtableGadget && FFIsUserPtr(snap.weaponPtr)) {
        FFVec3 delta = FFV3Sub(targetPos, snap.camPos);
        FFApplySilentVtableQuatPatch(snap.activePID,
                                     snap.ufBase,
                                     snap.resetGen,
                                     snap.weaponPtr,
                                     snap.silentGadgetMode,
                                     snap.silentGadgetFn,
                                     snap.silentGadgetPtrOff,
                                     snap.silentGadgetVecOff,
                                     snap.silentGadgetStaticTiRVA,
                                     snap.staticFieldsOff,
                                     snap.weaponAimVtableOffset,
                                     snap.weaponOrigAimFn,
                                     delta,
                                     NO);
    }
}

BOOL FFGetSilentVtableStatus(char *outReason, size_t outReasonSize) {
    BOOL act = atomic_load(&gSilentPatchActiveAtomic);
    if (outReason && outReasonSize > 0) {
        pthread_mutex_lock(&gSilentPatchLock);
        strlcpy(outReason, gSilentPatchLastDiag, outReasonSize);
        pthread_mutex_unlock(&gSilentPatchLock);
    }
    return act;
}

static BOOL FFIsBotPlayerKlass(uint64_t klass, pid_t gamePID, const FFGameOffsets *off) {
    if (!FFIsUserPtr(klass) || !off) return NO;
    static uint32_t sBotResetGen = 0;
    static pid_t sBotPID = -1;
    static uint64_t sBotKlasses[16] = {0};
    static uint64_t sHumanKlasses[16] = {0};
    static int sBotNext = 0;
    static int sHumanNext = 0;

    if (sBotResetGen != gSceneResetGen || sBotPID != gamePID) {
        sBotResetGen = gSceneResetGen;
        sBotPID = gamePID;
        memset(sBotKlasses, 0, sizeof(sBotKlasses));
        memset(sHumanKlasses, 0, sizeof(sHumanKlasses));
        sBotNext = 0;
        sHumanNext = 0;
    }
    for (int i = 0; i < 16; ++i) {
        if (sBotKlasses[i] == klass) return YES;
        if (sHumanKlasses[i] == klass) return NO;
    }
    char cname[48] = {0};
    if (!FFReadKlassNameCStr(klass, off, cname, sizeof(cname))) {
        return NO;
    }
    BOOL isBotCls = (strstr(cname, "Bot") != NULL || strstr(cname, "HumanTarget") != NULL);
    if (isBotCls) {
        sBotKlasses[sBotNext & 15] = klass;
        sBotNext++;
    } else {
        sHumanKlasses[sHumanNext & 15] = klass;
        sHumanNext++;
    }
    return isBotCls;
}

static BOOL FFIsPlayerKnockedDown(uint64_t p, uint64_t priPool, const FFGameOffsets *off) {
    int32_t knockVal = 0;
    if (FFIsUserPtr(priPool) && FFReadPRIDataInt32(priPool, 0x109, off, &knockVal) && knockVal != 0) {
        return YES;
    }
    if (off->playerKnockDownBleedGSOffset >= 0x1000) {
        uint8_t kdBytes[2] = {0, 0};
        if (FFProcMemRead(p + off->playerKnockDownBleedGSOffset - 1U, kdBytes, sizeof(kdBytes)) &&
            (kdBytes[0] != 0 || kdBytes[1] != 0)) {
            return YES;
        }
    } else if (off->playerKnockDownBleedGSOffset && FFProcReadU8(p + off->playerKnockDownBleedGSOffset) != 0) {
        return YES;
    }
    if (off->playerFrozenKnockDownOffset && FFProcReadU8(p + off->playerFrozenKnockDownOffset) != 0) {
        return YES;
    }
    if (off->playerPhsxDataOffset) {
        uint64_t phsx = FFProcReadU64(p + off->playerPhsxDataOffset);
        uint64_t poseHolder = FFIsUserPtr(phsx) ? FFProcReadU64(phsx + 0x20) : 0;
        if (FFIsUserPtr(poseHolder) && FFProcReadS32(poseHolder + 0x10) == 8) {
            return YES;
        }
    }
    return NO;
}

static void FFApplyBoneDictName(const char *name,
                                  uint64_t nodePtr,
                                  uint64_t outNodes[FFBoneCount],
                                  uint32_t *ioPriMask) {
    if (!name || !name[0] || !FFIsUserPtr(nodePtr)) return;

    // Exact priority mapping (higher pri prevents lower fallback e.g. Spine1 overwriting Spine or Clavicle)
    static const struct {
        const char *key;
        FFBoneSlot slot;
        uint8_t pri; // 3 = exact, 2 = alt, 1 = coarse fallback
    } kExactMap[] = {
        {"bone_Head",           FFBoneHead,          3},
        {"bone_Neck",           FFBoneNeck,          3},
        {"bone_Spine",          FFBoneSpine,         3},
        {"bone_Spine1",         FFBoneSpine,         1},
        {"bone_Spine2",         FFBoneSpine,         1},
        {"bone_Chest",          FFBoneSpine,         2},
        {"bone_Hips",           FFBoneHips,          3},
        {"bone_LeftClavicle",   FFBoneLeftShoulder,  3},
        {"bone_LeftShoulder",   FFBoneLeftShoulder,  3},
        {"bone_RightClavicle",  FFBoneRightShoulder, 3},
        {"bone_RightShoulder",  FFBoneRightShoulder, 3},
        {"bone_LeftArm",        FFBoneLeftUpperArm,  3},
        {"bone_LeftUpperArm",   FFBoneLeftUpperArm,  3},
        {"bone_RightArm",       FFBoneRightUpperArm, 3},
        {"bone_RightUpperArm",  FFBoneRightUpperArm, 3},
        {"bone_LeftForeArm",    FFBoneLeftForeArm,   3},
        {"bone_LeftLowerArm",   FFBoneLeftForeArm,   3},
        {"bone_RightForeArm",   FFBoneRightForeArm,  3},
        {"bone_RightLowerArm",  FFBoneRightForeArm,  3},
        {"bone_LeftHand",       FFBoneLeftHand,      3},
        {"bone_RightHand",      FFBoneRightHand,     3},
        {"bone_LeftLegUpper",   FFBoneLeftThigh,     3},
        {"bone_LeftThigh",      FFBoneLeftThigh,     3},
        {"bone_LeftUpperLeg",   FFBoneLeftThigh,     3},
        {"bone_RightLegUpper",  FFBoneRightThigh,    3},
        {"bone_RightThigh",     FFBoneRightThigh,    3},
        {"bone_RightUpperLeg",  FFBoneRightThigh,    3},
        {"bone_LeftLegLower",   FFBoneLeftKnee,      3},
        {"bone_LeftKnee",       FFBoneLeftKnee,      3},
        {"bone_LeftCalf",       FFBoneLeftKnee,      3},
        {"bone_LeftShin",       FFBoneLeftKnee,      3},
        {"bone_RightLegLower",  FFBoneRightKnee,     3},
        {"bone_RightKnee",      FFBoneRightKnee,     3},
        {"bone_RightCalf",      FFBoneRightKnee,     3},
        {"bone_RightShin",      FFBoneRightKnee,     3},
        {"bone_LeftAnkle",      FFBoneLeftFoot,      3},
        {"bone_LeftFoot",       FFBoneLeftFoot,      2},
        {"bone_LeftToe",        FFBoneLeftFoot,      1},
        {"bone_RightAnkle",     FFBoneRightFoot,     3},
        {"bone_RightFoot",      FFBoneRightFoot,     2},
        {"bone_RightToe",       FFBoneRightFoot,     1},
        {"bone_Root",           FFBoneRoot,          3},
        {"Root",                FFBoneRoot,          2},
    };

    for (size_t i = 0; i < sizeof(kExactMap) / sizeof(kExactMap[0]); ++i) {
        if (strcmp(name, kExactMap[i].key) == 0) {
            FFBoneSlot sl = kExactMap[i].slot;
            if (kExactMap[i].pri >= ioPriMask[sl]) {
                outNodes[sl] = nodePtr;
                ioPriMask[sl] = kExactMap[i].pri;
            }
            return;
        }
    }

    // Fallback for Bip01-named rigs or variant avatar prefabs
    if (strstr(name, "Bip01") != NULL) {
        static const struct { const char *sub; FFBoneSlot slot; } kBipMap[] = {
            {"Head",       FFBoneHead},
            {"Neck",       FFBoneNeck},
            {"Spine1",     FFBoneSpine},
            {"Spine",      FFBoneSpine},
            {"Pelvis",     FFBoneHips},
            {"L Clavicle", FFBoneLeftShoulder},
            {"R Clavicle", FFBoneRightShoulder},
            {"L UpperArm", FFBoneLeftUpperArm},
            {"R UpperArm", FFBoneRightUpperArm},
            {"L Forearm",  FFBoneLeftForeArm},
            {"R Forearm",  FFBoneRightForeArm},
            {"L Hand",     FFBoneLeftHand},
            {"R Hand",     FFBoneRightHand},
            {"L Thigh",    FFBoneLeftThigh},
            {"R Thigh",    FFBoneRightThigh},
            {"L Calf",     FFBoneLeftKnee},
            {"R Calf",     FFBoneRightKnee},
            {"L Foot",     FFBoneLeftFoot},
            {"R Foot",     FFBoneRightFoot},
        };
        for (size_t i = 0; i < sizeof(kBipMap) / sizeof(kBipMap[0]); ++i) {
            if (strstr(name, kBipMap[i].sub) != NULL) {
                FFBoneSlot sl = kBipMap[i].slot;
                uint8_t pri = (strcmp(kBipMap[i].sub, "Spine1") == 0) ? 1 : 2;
                if (pri > ioPriMask[sl]) {
                    outNodes[sl] = nodePtr;
                    ioPriMask[sl] = pri;
                }
                return;
            }
        }
    }
}

static void FFScanBoneNodeDict(uint64_t dictPtr,
                               uint64_t outNodes[FFBoneCount],
                               uint32_t ioPriMask[FFBoneCount],
                               uint64_t *outEntriesPtr,
                               int32_t *outDictCount) {
    if (outEntriesPtr) *outEntriesPtr = 0;
    if (outDictCount) *outDictCount = 0;
    if (!FFIsUserPtr(dictPtr)) return;

    uint64_t entries = FFProcReadU64(dictPtr + 0x18);
    int32_t count = FFProcReadS32(dictPtr + 0x20);
    if (!FFIsUserPtr(entries) || count <= 0 || count > 256) return;
    if (outEntriesPtr) *outEntriesPtr = entries;
    if (outDictCount) *outDictCount = count;

    uint32_t arrLen = FFProcReadU32(entries + 0x18);
    int32_t scanCount = ((uint32_t)count > arrLen) ? (int32_t)arrLen : count;
    if (scanCount <= 0) return;
    if (scanCount > 128) scanCount = 128;

    uint8_t entryBuf[128 * 24] = {0};
    if (!FFProcMemRead(entries + 0x20, entryBuf, (size_t)scanCount * 24ULL)) return;

    for (int32_t i = 0; i < scanCount; ++i) {
        const uint8_t *e = entryBuf + (size_t)i * 24ULL;
        int32_t hashCode = *(const int32_t *)e;
        if (hashCode < 0) continue;
        uint64_t keyStr = *(const uint64_t *)(e + 0x08);
        uint64_t nodeVal = *(const uint64_t *)(e + 0x10);
        if (!FFIsUserPtr(keyStr) || !FFIsUserPtr(nodeVal)) continue;

        struct {
            int32_t len;
            uint16_t ch[40];
        } strHdr = {0};
        if (!FFProcMemRead(keyStr + 0x10, &strHdr, sizeof(strHdr))) continue;
        if (strHdr.len <= 0 || strHdr.len >= 40) continue;

        char ascii[40];
        int32_t n = strHdr.len;
        for (int32_t c = 0; c < n; ++c) {
            uint16_t u = strHdr.ch[c];
            ascii[c] = (u < 0x80) ? (char)u : '?';
        }
        ascii[n] = '\0';
        FFApplyBoneDictName(ascii, nodeVal, outNodes, ioPriMask);
    }
}

static void FFGetPlayerBoneDictNodes(uint64_t playerPtr,
                                     pid_t gamePID,
                                     const FFGameOffsets *off,
                                     uint64_t outNodes[FFBoneCount]) {
    memset(outNodes, 0, sizeof(uint64_t) * FFBoneCount);
    if (!FFIsUserPtr(playerPtr) || !off) return;

    uint64_t entDict = off->entityCachedTransformDictOffset
        ? FFProcReadU64(playerPtr + off->entityCachedTransformDictOffset) : 0;
    uint64_t entEntries = FFIsUserPtr(entDict) ? FFProcReadU64(entDict + 0x18) : 0;
    int32_t entCount = FFIsUserPtr(entDict) ? FFProcReadS32(entDict + 0x20) : 0;

    uint64_t resDict = 0;
    if (off->playerBoneResolverOffset && off->boneResolverDictOffset) {
        uint64_t resolver = FFProcReadU64(playerPtr + off->playerBoneResolverOffset);
        if (FFIsUserPtr(resolver)) {
            resDict = FFProcReadU64(resolver + off->boneResolverDictOffset);
        }
    }
    uint64_t resEntries = FFIsUserPtr(resDict) ? FFProcReadU64(resDict + 0x18) : 0;
    int32_t resCount = FFIsUserPtr(resDict) ? FFProcReadS32(resDict + 0x20) : 0;

    if (!FFIsUserPtr(entEntries) && !FFIsUserPtr(resEntries)) return;

    typedef struct {
        uint64_t playerPtr;
        uint64_t entEntries;
        uint64_t resEntries;
        int32_t entCount;
        int32_t resCount;
        uint64_t nodes[FFBoneCount];
    } FFBoneDictCacheEntry;
    static uint32_t sBoneCacheResetGen = 0;
    static pid_t sBoneCachePID = -1;
    static FFBoneDictCacheEntry sBoneCache[64];
    static int sBoneCacheNext = 0;

    if (sBoneCacheResetGen != gSceneResetGen || sBoneCachePID != gamePID) {
        sBoneCacheResetGen = gSceneResetGen;
        sBoneCachePID = gamePID;
        memset(sBoneCache, 0, sizeof(sBoneCache));
        sBoneCacheNext = 0;
    }

    for (int i = 0; i < 64; ++i) {
        if (sBoneCache[i].playerPtr == playerPtr &&
            sBoneCache[i].entEntries == entEntries &&
            sBoneCache[i].resEntries == resEntries &&
            sBoneCache[i].entCount == entCount &&
            sBoneCache[i].resCount == resCount) {
            memcpy(outNodes, sBoneCache[i].nodes, sizeof(uint64_t) * FFBoneCount);
            return;
        }
    }

    uint32_t priMask[FFBoneCount] = {0};
    FFScanBoneNodeDict(entDict, outNodes, priMask, NULL, NULL);
    FFScanBoneNodeDict(resDict, outNodes, priMask, NULL, NULL);

    FFBoneDictCacheEntry *slot = NULL;
    for (int i = 0; i < 64; ++i) {
        if (sBoneCache[i].playerPtr == playerPtr) { slot = &sBoneCache[i]; break; }
    }
    if (!slot) slot = &sBoneCache[(sBoneCacheNext++) & 63];
    slot->playerPtr = playerPtr;
    slot->entEntries = entEntries;
    slot->resEntries = resEntries;
    slot->entCount = entCount;
    slot->resCount = resCount;
    memcpy(slot->nodes, outNodes, sizeof(uint64_t) * FFBoneCount);
}

static BOOL FFReadPlayerBonePosAndNode(uint64_t playerPtr,
                                       const FFGameOffsets *off,
                                       const uint64_t *dictNodes,
                                       FFBoneSlot slot,
                                       FFVec3 *outPos,
                                       uint64_t *outNodePtr) {
    if (!FFIsUserPtr(playerPtr) || !off || slot >= FFBoneCount) return NO;
    uint32_t boff = off->boneOffsets[slot];
    if (boff) {
        uint64_t node = FFProcReadU64(playerPtr + boff);
        if (FFReadTransformWorldPos(node, off, outPos)) {
            if (outNodePtr) *outNodePtr = node;
            return YES;
        }
    }
    uint32_t eoff = off->eagerBoneOffsets[slot];
    if (eoff && eoff != boff) {
        uint64_t enode = FFProcReadU64(playerPtr + eoff);
        if (FFReadTransformWorldPos(enode, off, outPos)) {
            if (outNodePtr) *outNodePtr = enode;
            return YES;
        }
    }
    if (dictNodes && FFIsUserPtr(dictNodes[slot])) {
        if (FFReadTransformWorldPos(dictNodes[slot], off, outPos)) {
            if (outNodePtr) *outNodePtr = dictNodes[slot];
            return YES;
        }
    }
    if (slot == FFBoneSpine && off->spineChestOffset) {
        uint64_t snode = FFProcReadU64(playerPtr + off->spineChestOffset);
        if (FFReadTransformWorldPos(snode, off, outPos)) {
            if (outNodePtr) *outNodePtr = snode;
            return YES;
        }
    }
    return NO;
}

static BOOL FFReadPlayerBonePos(uint64_t playerPtr,
                                const FFGameOffsets *off,
                                const uint64_t *dictNodes,
                                FFBoneSlot slot,
                                FFVec3 *outPos) {
    return FFReadPlayerBonePosAndNode(playerPtr, off, dictNodes, slot, outPos, NULL);
}

static void FFRecoverLegChain(uint64_t tfAccess,
                              uint64_t matrixArray,
                              uint64_t parentArray,
                              int32_t hipsIdx,
                              FFVec3 hipsPos,
                              int32_t footIdx,
                              FFVec3 footPos,
                              FFVec3 *ioThighPos,
                              BOOL *ioThighValid,
                              uint64_t *ioThighTfAccess,
                              int32_t *ioThighTfIdx,
                              FFVec3 *ioKneePos,
                              BOOL *ioKneeValid,
                              uint64_t *ioKneeTfAccess,
                              int32_t *ioKneeTfIdx) {
    if ((*ioThighValid && *ioKneeValid) || hipsIdx < 0 || footIdx < 0) return;
    int32_t rawChain[10];
    int rawLen = 0;
    FFTransformNode tmp = {0};
    int32_t cur = -1;
    if (!FFTfReadCachedNode(tfAccess, matrixArray, parentArray, footIdx, &tmp, &cur)) return;
    for (int step = 0; step < 10 && cur >= 0 && cur < 65536; ++step) {
        if (cur == hipsIdx) break;
        rawChain[rawLen++] = cur;
        int32_t nextP = -1;
        if (!FFTfReadCachedNode(tfAccess, matrixArray, parentArray, cur, &tmp, &nextP)) break;
        cur = nextP;
    }
    if (cur != hipsIdx || rawLen == 0) return;

    // Collect spatially distinct intermediate joints from bottom (near Foot) to top (near Hips)
    FFVec3 joints[10];
    int32_t jIdx[10] = {0};
    int jCount = 0;
    FFVec3 prevPos = footPos;
    for (int k = 0; k < rawLen; ++k) {
        FFVec3 p = {0};
        if (!FFReadHierarchyIndexWorldPos(tfAccess, rawChain[k], &p)) continue;
        if (FFV3Dist(p, prevPos) < 0.03f) continue;
        if (FFV3Dist(p, hipsPos) < 0.03f) continue;
        joints[jCount] = p;
        jIdx[jCount] = rawChain[k];
        jCount++;
        prevPos = p;
    }
    if (jCount >= 2) {
        if (!*ioKneeValid) {
            *ioKneePos = joints[0];
            *ioKneeValid = YES;
            if (ioKneeTfAccess) *ioKneeTfAccess = tfAccess;
            if (ioKneeTfIdx) *ioKneeTfIdx = jIdx[0];
        }
        if (!*ioThighValid) {
            *ioThighPos = joints[jCount - 1];
            *ioThighValid = YES;
            if (ioThighTfAccess) *ioThighTfAccess = tfAccess;
            if (ioThighTfIdx) *ioThighTfIdx = jIdx[jCount - 1];
        }
    } else if (jCount == 1) {
        float dHip = FFV3Dist(joints[0], hipsPos);
        float dFoot = FFV3Dist(joints[0], footPos);
        if (dHip < dFoot && !*ioThighValid) {
            *ioThighPos = joints[0];
            *ioThighValid = YES;
            if (ioThighTfAccess) *ioThighTfAccess = tfAccess;
            if (ioThighTfIdx) *ioThighTfIdx = jIdx[0];
        } else if (!*ioKneeValid) {
            *ioKneePos = joints[0];
            *ioKneeValid = YES;
            if (ioKneeTfAccess) *ioKneeTfAccess = tfAccess;
            if (ioKneeTfIdx) *ioKneeTfIdx = jIdx[0];
        }
    }
}

static void FFRecoverSkeletonFromHierarchy(const FFGameOffsets *off,
                                         const uint64_t nodePtrs[FFBoneCount],
                                         FFVec3 ioPos[FFBoneCount],
                                         BOOL ioValid[FFBoneCount],
                                         uint64_t ioTfAccess[FFBoneCount],
                                         int32_t ioTfIdx[FFBoneCount]) {
    BOOL needSpine = !ioValid[FFBoneSpine];
    BOOL needLeftLeg = (!ioValid[FFBoneLeftThigh] || !ioValid[FFBoneLeftKnee]);
    BOOL needRightLeg = (!ioValid[FFBoneRightThigh] || !ioValid[FFBoneRightKnee]);
    BOOL needShoulders = (!ioValid[FFBoneLeftShoulder] && !ioValid[FFBoneRightShoulder]);
    if (!needSpine && !needLeftLeg && !needRightLeg && !needShoulders) return;
    if (!ioValid[FFBoneHips] || !FFIsUserPtr(nodePtrs[FFBoneHips])) return;

    uint64_t hipsTf = 0;
    int32_t hipsIdx = -1;
    if (!FFReadTransformHierarchyRef(nodePtrs[FFBoneHips], off, &hipsTf, &hipsIdx)) return;

    uint64_t matrixArray = 0, parentArray = 0;
    if (!FFTfLookupArrays(hipsTf, &matrixArray, &parentArray)) return;

    if (needLeftLeg && ioValid[FFBoneLeftFoot] && FFIsUserPtr(nodePtrs[FFBoneLeftFoot])) {
        uint64_t fTf = 0;
        int32_t fIdx = -1;
        if (FFReadTransformHierarchyRef(nodePtrs[FFBoneLeftFoot], off, &fTf, &fIdx) && fTf == hipsTf) {
            FFRecoverLegChain(hipsTf, matrixArray, parentArray,
                              hipsIdx, ioPos[FFBoneHips],
                              fIdx, ioPos[FFBoneLeftFoot],
                              &ioPos[FFBoneLeftThigh], &ioValid[FFBoneLeftThigh],
                              &ioTfAccess[FFBoneLeftThigh], &ioTfIdx[FFBoneLeftThigh],
                              &ioPos[FFBoneLeftKnee], &ioValid[FFBoneLeftKnee],
                              &ioTfAccess[FFBoneLeftKnee], &ioTfIdx[FFBoneLeftKnee]);
        }
    }

    if (needRightLeg && ioValid[FFBoneRightFoot] && FFIsUserPtr(nodePtrs[FFBoneRightFoot])) {
        uint64_t fTf = 0;
        int32_t fIdx = -1;
        if (FFReadTransformHierarchyRef(nodePtrs[FFBoneRightFoot], off, &fTf, &fIdx) && fTf == hipsTf) {
            FFRecoverLegChain(hipsTf, matrixArray, parentArray,
                              hipsIdx, ioPos[FFBoneHips],
                              fIdx, ioPos[FFBoneRightFoot],
                              &ioPos[FFBoneRightThigh], &ioValid[FFBoneRightThigh],
                              &ioTfAccess[FFBoneRightThigh], &ioTfIdx[FFBoneRightThigh],
                              &ioPos[FFBoneRightKnee], &ioValid[FFBoneRightKnee],
                              &ioTfAccess[FFBoneRightKnee], &ioTfIdx[FFBoneRightKnee]);
        }
    }

    if (needSpine && ioValid[FFBoneNeck] && FFIsUserPtr(nodePtrs[FFBoneNeck])) {
        uint64_t nTf = 0;
        int32_t nIdx = -1;
        if (FFReadTransformHierarchyRef(nodePtrs[FFBoneNeck], off, &nTf, &nIdx) && nTf == hipsTf) {
            int32_t rawChain[8];
            int rawLen = 0;
            FFTransformNode tmp = {0};
            int32_t cur = -1;
            if (FFTfReadCachedNode(hipsTf, matrixArray, parentArray, nIdx, &tmp, &cur)) {
                for (int step = 0; step < 8 && cur >= 0 && cur < 65536; ++step) {
                    if (cur == hipsIdx) break;
                    rawChain[rawLen++] = cur;
                    int32_t nextP = -1;
                    if (!FFTfReadCachedNode(hipsTf, matrixArray, parentArray, cur, &tmp, &nextP)) break;
                    cur = nextP;
                }
            }
            if (cur == hipsIdx && rawLen > 0) {
                FFVec3 sPos[8];
                int32_t sIdx[8] = {0};
                int sCount = 0;
                for (int k = 0; k < rawLen; ++k) {
                    FFVec3 p = {0};
                    if (!FFReadHierarchyIndexWorldPos(hipsTf, rawChain[k], &p)) continue;
                    if (FFV3Dist(p, ioPos[FFBoneNeck]) < 0.04f || FFV3Dist(p, ioPos[FFBoneHips]) < 0.04f) continue;
                    sPos[sCount] = p;
                    sIdx[sCount] = rawChain[k];
                    sCount++;
                }
                if (sCount > 0) {
                    int mid = sCount / 2;
                    ioPos[FFBoneSpine] = sPos[mid];
                    ioValid[FFBoneSpine] = YES;
                    ioTfAccess[FFBoneSpine] = hipsTf;
                    ioTfIdx[FFBoneSpine] = sIdx[mid];
                }
            }
        }
    }

    if (needShoulders && ioValid[FFBoneLeftUpperArm] && ioValid[FFBoneRightUpperArm] &&
        FFIsUserPtr(nodePtrs[FFBoneLeftUpperArm]) && FFIsUserPtr(nodePtrs[FFBoneRightUpperArm])) {
        uint64_t lTf = 0, rTf = 0;
        int32_t lIdx = -1, rIdx = -1;
        if (FFReadTransformHierarchyRef(nodePtrs[FFBoneLeftUpperArm], off, &lTf, &lIdx) && lTf == hipsTf &&
            FFReadTransformHierarchyRef(nodePtrs[FFBoneRightUpperArm], off, &rTf, &rIdx) && rTf == hipsTf) {
            FFTransformNode tmp = {0};
            int32_t lParent = -1, rParent = -1;
            if (FFTfReadCachedNode(hipsTf, matrixArray, parentArray, lIdx, &tmp, &lParent) &&
                FFTfReadCachedNode(hipsTf, matrixArray, parentArray, rIdx, &tmp, &rParent) &&
                lParent >= 0 && rParent >= 0 && lParent != rParent &&
                lParent != hipsIdx && rParent != hipsIdx) {
                FFVec3 lPos = {0}, rPos = {0};
                if (FFReadHierarchyIndexWorldPos(hipsTf, lParent, &lPos) &&
                    FFReadHierarchyIndexWorldPos(hipsTf, rParent, &rPos) &&
                    (!ioValid[FFBoneNeck] ||
                     (FFV3Dist(lPos, ioPos[FFBoneNeck]) > 0.03f && FFV3Dist(rPos, ioPos[FFBoneNeck]) > 0.03f))) {
                    ioPos[FFBoneLeftShoulder] = lPos;
                    ioValid[FFBoneLeftShoulder] = YES;
                    ioTfAccess[FFBoneLeftShoulder] = hipsTf;
                    ioTfIdx[FFBoneLeftShoulder] = lParent;
                    ioPos[FFBoneRightShoulder] = rPos;
                    ioValid[FFBoneRightShoulder] = YES;
                    ioTfAccess[FFBoneRightShoulder] = hipsTf;
                    ioTfIdx[FFBoneRightShoulder] = rParent;
                }
            }
        }
    }
}

#pragma mark - Live PhysX Crosshair Wall/Container Occlusion

// Wall-patch PhysX heuristics removed: QBL-style ESP keeps open-sight skeletons white
// and relies exclusively on verified active IceWalls (`FFCollectIceWalls`) so bots/players
// near waist-high cover or crosshairs never falsely turn red or get skipped by Silent Aim.

#pragma mark - Main Frame Reader

BOOL FFSceneReadFrame(const FFTargetProcessInfo *procInfo,
                      const FFGameOffsets *off,
                      const FFHUDSettings *settings,
                      CGSize screenPts,
                      FFSceneSnapshot *outScene) {
    if (!outScene) return NO;
    memset(outScene, 0, sizeof(*outScene));
    if (!procInfo || !procInfo->unityFrameworkBase || !off || !off->valid) return NO;

    FFTfBeginFrameCache();

    double frameNowSec = FFNowSeconds();

    outScene->attached = YES;
    outScene->gamePID = procInfo->pid;

    // 1. Read GameFacade static_fields -> CurrentMatchGame (+0x8) or CurrentGame (+0x0, only if MatchGame subclass)
    static pid_t sRootCachePID = -1;
    static uint32_t sRootCacheGen = 0;
    static uint64_t sCachedFacadeClass = 0;
    static uint64_t sCachedFacadeSF = 0;
    static uint64_t sCachedMatchGameCls = 0;
    static uint64_t sCachedPlayerRootCls = 0;
    static uint64_t sCachedBaseGameCls = 0;
    static uint64_t sCachedBaseGameSF = 0;
    static uint64_t sCachedBaseGameAllEnts = 0;

    static pid_t sLastGoodPID = -1;
    static uint64_t sLastGoodMatchGame = 0;
    static uint64_t sLastGoodMatchObj = 0;
    static uint64_t sLastGoodLocalPlayer = 0;
    static uint64_t sLastGoodNativeCam = 0;
    static FFMat4 sLastGoodW2C = {{0}};
    static FFMat4 sLastGoodProj = {{0}};
    static double sLastGoodUntilSec = 0.0;

    if (sRootCachePID != procInfo->pid || sRootCacheGen != gSceneResetGen) {
        sRootCachePID = procInfo->pid;
        sRootCacheGen = gSceneResetGen;
        sCachedFacadeClass = 0;
        sCachedFacadeSF = 0;
        sCachedMatchGameCls = 0;
        sCachedPlayerRootCls = 0;
        sCachedBaseGameCls = 0;
        sCachedBaseGameSF = 0;
        sCachedBaseGameAllEnts = 0;
    }

    uint64_t facadeVA = procInfo->unityFrameworkBase + off->gameFacadeTypeInfoRVA;
    uint64_t facadeClass = 0;
    FFMemReadStatus facadeSt = FFMemReadOK;
    uint64_t facadePte = 0;
    BOOL facadeReadOK = FFProcMemReadU64Status(facadeVA, &facadeClass, &facadeSt, &facadePte);
    if (!facadeReadOK || !FFIsUserPtr(facadeClass)) {
        FFProcMemFlushTLB();
        facadeReadOK = FFProcMemReadU64Status(facadeVA, &facadeClass, &facadeSt, &facadePte);
    }
    if (facadeReadOK && FFIsUserPtr(facadeClass)) {
        sCachedFacadeClass = facadeClass;
    } else if (!facadeReadOK && FFIsUserPtr(sCachedFacadeClass)) {
        facadeClass = sCachedFacadeClass;
        facadeReadOK = YES;
    }
    if (!facadeReadOK) {
        if (facadeSt == FFMemReadErrPTENotResident && (facadePte & (UINT64_C(1) << 62))) {
            snprintf(outScene->debugReason, sizeof(outScene->debugReason), "facade_comp");
        } else {
            snprintf(outScene->debugReason, sizeof(outScene->debugReason), "facade_nr(s=%d)", (int)facadeSt);
        }
        return NO;
    }
    if (!FFIsUserPtr(facadeClass)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "facade=0(%llx)", (unsigned long long)facadeClass);
        return NO;
    }
    uint64_t sfVA = facadeClass + off->il2cppClassStaticFieldsOffset;
    uint64_t staticFields = 0;
    FFMemReadStatus sfSt = FFMemReadOK;
    uint64_t sfPte = 0;
    BOOL sfReadOK = FFProcMemReadU64Status(sfVA, &staticFields, &sfSt, &sfPte);
    if (!sfReadOK || !FFIsUserPtr(staticFields)) {
        FFProcMemFlushTLB();
        sfReadOK = FFProcMemReadU64Status(sfVA, &staticFields, &sfSt, &sfPte);
    }
    if (sfReadOK && FFIsUserPtr(staticFields)) {
        sCachedFacadeSF = staticFields;
    } else if (!sfReadOK && FFIsUserPtr(sCachedFacadeSF)) {
        staticFields = sCachedFacadeSF;
        sfReadOK = YES;
    }
    if (!sfReadOK) {
        if (sfSt == FFMemReadErrPTENotResident && (sfPte & (UINT64_C(1) << 62))) {
            snprintf(outScene->debugReason, sizeof(outScene->debugReason), "sf_comp");
        } else {
            snprintf(outScene->debugReason, sizeof(outScene->debugReason), "sf_nr(s=%d)", (int)sfSt);
        }
        return NO;
    }
    if (!FFIsUserPtr(staticFields)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "sf=0(%llx)", (unsigned long long)staticFields);
        return NO;
    }
    uint64_t matchGameCls = 0;
    if (off->matchGameTypeInfoRVA) {
        if (FFProcReadU64Resilient(procInfo->unityFrameworkBase + off->matchGameTypeInfoRVA, &matchGameCls) &&
            FFIsUserPtr(matchGameCls)) {
            sCachedMatchGameCls = matchGameCls;
        } else {
            matchGameCls = sCachedMatchGameCls;
        }
    }
    uint64_t curMatchGame = 0, curGame = 0;
    BOOL mgReadOK = FFProcReadU64Resilient(staticFields + off->gameFacadeCurrentMatchGameOffset, &curMatchGame);
    BOOL gReadOK = FFProcReadU64Resilient(staticFields, &curGame);

    uint64_t matchGame = 0;
    uint64_t matchObj = 0;
    BOOL matchPtrReadFailed = (!mgReadOK || !gReadOK);
    int mgClassState = FFClassifyMatchGameObject(curMatchGame, matchGameCls, off);
    int gClassState = FFClassifyMatchGameObject(curGame, matchGameCls, off);
    if (mgClassState == 1) {
        matchGame = curMatchGame;
        if (!FFProcReadU64Resilient(matchGame + off->matchGameMatchOffset, &matchObj)) {
            matchPtrReadFailed = YES;
        }
    }
    if (!FFIsUserPtr(matchObj) && gClassState == 1) {
        matchGame = curGame;
        if (!FFProcReadU64Resilient(matchGame + off->matchGameMatchOffset, &matchObj)) {
            matchPtrReadFailed = YES;
        }
    }
    BOOL explicitFrontEnd = (curMatchGame == 0 && gClassState == 0);
    BOOL transientUnreadable = (matchPtrReadFailed || mgClassState == -1 || gClassState == -1 ||
                                (curMatchGame == 0 && curGame == 0));
    if (!FFIsUserPtr(matchGame) || !FFIsUserPtr(matchObj)) {
        if (!explicitFrontEnd && transientUnreadable && sLastGoodPID == procInfo->pid &&
            frameNowSec < sLastGoodUntilSec &&
            FFIsUserPtr(sLastGoodMatchGame) && FFIsUserPtr(sLastGoodMatchObj)) {
            matchGame = sLastGoodMatchGame;
            matchObj = sLastGoodMatchObj;
        } else {
            sLastGoodUntilSec = 0.0;
            gFOVModified = NO;
            gOriginalFOV = 60.0f;
            gAimTargetActive = NO;
            FFClearAimFocusTarget(0, off);
            FFClearSilentAimTarget(procInfo->pid, 0, 0, off);
            FFClearNoSpreadPatch(procInfo->pid);
            snprintf(outScene->debugReason, sizeof(outScene->debugReason),
                     FFIsUserPtr(matchGame) ? "match=0" : "mg=0");
            return NO;
        }
    }

    if (gSceneActivePID != procInfo->pid) {
        gSceneActivePID = procInfo->pid;
        gSceneResetGen++;
        gFOVModified = NO;
        gOriginalFOV = 60.0f;
        gAimTargetActive = NO;
        sLastGoodUntilSec = 0.0;
    }
    outScene->inMatch = YES;

    // 2. Collect Player instances BEFORE reading triggers/tunings so `localPlayer` fallback is always valid
    uint64_t playerRootCls = 0;
    if (off->playerTypeInfoRVA) {
        if (FFProcReadU64Resilient(procInfo->unityFrameworkBase + off->playerTypeInfoRVA, &playerRootCls) &&
            FFIsUserPtr(playerRootCls)) {
            sCachedPlayerRootCls = playerRootCls;
        } else {
            playerRootCls = sCachedPlayerRootCls;
        }
    }
    uint64_t rawPlayers[FF_MAX_PLAYERS] = {0};
    int rawCount = 0;
    for (uint32_t i = 0; i < off->matchPlayerDictCount; ++i) {
        uint64_t dictObj = 0;
        if (FFProcReadU64Resilient(matchObj + off->matchPlayerDictOffsets[i], &dictObj)) {
            FFCollectPlayersFromDict(dictObj,
                                     off->matchPlayerDictEntryStrides[i],
                                     off->matchPlayerDictValueOffsets[i],
                                     256,
                                     playerRootCls, procInfo->pid, off,
                                     rawPlayers, &rawCount, FF_MAX_PLAYERS);
        }
    }
    for (uint32_t i = 0; i < off->matchPlayerListCount; ++i) {
        uint64_t listObj = 0;
        if (FFProcReadU64Resilient(matchObj + off->matchPlayerListOffsets[i], &listObj)) {
            FFCollectPlayersFromList(listObj, playerRootCls, procInfo->pid, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);
        }
    }
    if (off->matchPlayerHashSetCount > 0) {
        for (uint32_t i = 0; i < off->matchPlayerHashSetCount && i < FF_MAX_MATCH_PLAYER_HASHSETS; ++i) {
            uint64_t hashPlayersObj = 0;
            if (FFProcReadU64Resilient(matchObj + off->matchPlayerHashSetOffsets[i], &hashPlayersObj)) {
                FFCollectPlayersFromHashSet(hashPlayersObj, playerRootCls, procInfo->pid, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);
            }
        }
    } else {
        uint64_t hashPlayersObj = 0;
        if (FFProcReadU64Resilient(matchObj + 0x668, &hashPlayersObj)) {
            FFCollectPlayersFromHashSet(hashPlayersObj, playerRootCls, procInfo->pid, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);
        }
    }

    static uint32_t sSlowScanTick = 0;
    static uint32_t sSlowScanGen = 0;
    static uint64_t sSlowScanMatchGame = 0;
    static uint64_t sLastRepEntries = 0;
    static int32_t sLastRepCount = -1;
    static uint64_t sLastAllEntries = 0;
    static int32_t sLastAllCount = -1;
    static uint64_t sExtraSlowPlayers[FF_MAX_PLAYERS] = {0};
    static int sExtraSlowCount = 0;
    if (sSlowScanGen != gSceneResetGen || sSlowScanMatchGame != matchGame) {
        sSlowScanGen = gSceneResetGen;
        sSlowScanMatchGame = matchGame;
        sSlowScanTick = 0;
        sLastRepEntries = 0;
        sLastRepCount = -1;
        sLastAllEntries = 0;
        sLastAllCount = -1;
        sExtraSlowCount = 0;
    }
    BOOL doSlowEntityScan = (rawCount == 0) || ((sSlowScanTick % 180U) == 0U);
    sSlowScanTick++;

    if (doSlowEntityScan) {
        uint64_t repEntDict = 0;
        FFProcReadU64Resilient(matchGame + off->matchGameReplicationEntitiesOffset, &repEntDict);
        uint64_t repEntries = FFIsUserPtr(repEntDict) ? FFProcReadU64(repEntDict + 0x18) : 0;
        int32_t repCount = FFIsUserPtr(repEntDict) ? FFProcReadS32(repEntDict + 0x20) : 0;

        uint64_t sAllEnts = 0;
        if (off->baseGameTypeInfoRVA) {
            uint64_t bgCls = 0;
            if (FFProcReadU64Resilient(procInfo->unityFrameworkBase + off->baseGameTypeInfoRVA, &bgCls) && FFIsUserPtr(bgCls)) {
                sCachedBaseGameCls = bgCls;
            } else {
                bgCls = sCachedBaseGameCls;
            }
            uint64_t bgSF = 0;
            if (FFIsUserPtr(bgCls)) {
                if (FFProcReadU64Resilient(bgCls + off->il2cppClassStaticFieldsOffset, &bgSF) && FFIsUserPtr(bgSF)) {
                    sCachedBaseGameSF = bgSF;
                } else {
                    bgSF = sCachedBaseGameSF;
                }
            }
            if (FFIsUserPtr(bgSF)) {
                if (FFProcReadU64Resilient(bgSF + 8, &sAllEnts) && FFIsUserPtr(sAllEnts)) {
                    sCachedBaseGameAllEnts = sAllEnts;
                } else {
                    sAllEnts = sCachedBaseGameAllEnts;
                }
            }
        }
        uint64_t allEntries = FFIsUserPtr(sAllEnts) ? FFProcReadU64(sAllEnts + 0x18) : 0;
        int32_t allCount = FFIsUserPtr(sAllEnts) ? FFProcReadS32(sAllEnts + 0x20) : 0;

        BOOL dictsUnchanged = (rawCount > 0 && sLastRepCount >= 0 &&
                               repEntries == sLastRepEntries && repCount == sLastRepCount &&
                               allEntries == sLastAllEntries && allCount == sLastAllCount);
        if (dictsUnchanged) {
            for (int ei = 0; ei < sExtraSlowCount && rawCount < FF_MAX_PLAYERS; ++ei) {
                uint64_t ep = sExtraSlowPlayers[ei];
                if (!FFIsUserPtr(ep) || !FFReadValidObjectKlass(ep)) continue;
                BOOL dup = NO;
                for (int ri = 0; ri < rawCount; ++ri) {
                    if (rawPlayers[ri] == ep) { dup = YES; break; }
                }
                if (!dup) rawPlayers[rawCount++] = ep;
            }
        } else {
            sLastRepEntries = repEntries;
            sLastRepCount = repCount;
            sLastAllEntries = allEntries;
            sLastAllCount = allCount;

            uint64_t slowBuf[FF_MAX_PLAYERS] = {0};
            int slowCount = 0;
            for (int ri = 0; ri < rawCount && ri < FF_MAX_PLAYERS; ++ri) {
                slowBuf[slowCount++] = rawPlayers[ri];
            }
            int baseRaw = rawCount;
            uint32_t slowCap = (baseRaw == 0) ? 4096U : 2048U;
            if (FFIsUserPtr(repEntDict)) {
                FFCollectPlayersFromDict(repEntDict, 0x28, 0x20, slowCap, playerRootCls, procInfo->pid, off, slowBuf, &slowCount, FF_MAX_PLAYERS);
            }
            if (FFIsUserPtr(sAllEnts)) {
                FFCollectPlayersFromDict(sAllEnts, 0x18, 0x10, slowCap, playerRootCls, procInfo->pid, off, slowBuf, &slowCount, FF_MAX_PLAYERS);
            }
            sExtraSlowCount = 0;
            for (int si = baseRaw; si < slowCount && rawCount < FF_MAX_PLAYERS; ++si) {
                uint64_t ep = slowBuf[si];
                rawPlayers[rawCount++] = ep;
                if (sExtraSlowCount < FF_MAX_PLAYERS) {
                    sExtraSlowPlayers[sExtraSlowCount++] = ep;
                }
            }
        }
    } else if (sExtraSlowCount > 0) {
        for (int ei = 0; ei < sExtraSlowCount && rawCount < FF_MAX_PLAYERS; ++ei) {
            uint64_t ep = sExtraSlowPlayers[ei];
            if (!FFIsUserPtr(ep) || !FFReadValidObjectKlass(ep)) continue;
            BOOL dup = NO;
            for (int ri = 0; ri < rawCount; ++ri) {
                if (rawPlayers[ri] == ep) { dup = YES; break; }
            }
            if (!dup) rawPlayers[rawCount++] = ep;
        }
    }

    uint64_t localPlayer = 0;
    FFProcReadU64Resilient(matchObj + off->matchLocalPlayerOffset, &localPlayer);
    if (FFIsUserPtr(localPlayer) && !FFReadValidObjectKlass(localPlayer)) {
        localPlayer = 0;
    }
    if (!FFIsUserPtr(localPlayer) && off->playerIsLocalFlagOffset) {
        for (int i = 0; i < rawCount; ++i) {
            if (FFIsUserPtr(rawPlayers[i]) && FFProcReadU8(rawPlayers[i] + off->playerIsLocalFlagOffset)) {
                localPlayer = rawPlayers[i];
                break;
            }
        }
    }
    if (!FFIsUserPtr(localPlayer) && sLastGoodPID == procInfo->pid &&
        frameNowSec < sLastGoodUntilSec && FFIsUserPtr(sLastGoodLocalPlayer) &&
        FFReadValidObjectKlass(sLastGoodLocalPlayer)) {
        localPlayer = sLastGoodLocalPlayer;
    }

    uint64_t camBase = FFResolveActiveCamBase(localPlayer, matchGame, off);
    uint64_t followCam = FFResolveFollowCamera(localPlayer, matchGame, camBase, off);

    static uint64_t sCachedCamMatchGame = 0;
    static uint64_t sCachedNativeCam = 0;
    static uint32_t sCamResetGen = 0;
    if (sCamResetGen != gSceneResetGen || sCachedCamMatchGame != matchGame) {
        sCamResetGen = gSceneResetGen;
        sCachedCamMatchGame = matchGame;
        sCachedNativeCam = 0;
    }
    uint64_t nativeCam = 0;
    uint64_t ctrlLiveCam = 0;
    uint64_t camCtrl = (FFIsUserPtr(matchGame) && off->matchGameCamControllerOffset)
        ? FFProcReadU64(matchGame + off->matchGameCamControllerOffset) : 0;
    if (FFIsUserPtr(camCtrl) && off->camControllerGameCameraOffset) {
        uint64_t mgd1 = FFProcReadU64(camCtrl + off->camControllerGameCameraOffset);
        if (FFIsUserPtr(mgd1)) {
            uint64_t candCtrl = FFProcReadU64(mgd1 + 0x10);
            if (FFIsUserPtr(candCtrl) && FFScoreNativeCamera(candCtrl, off, YES) >= 1200) {
                ctrlLiveCam = candCtrl;
            }
        }
    }
    if (ctrlLiveCam) {
        nativeCam = ctrlLiveCam;
        sCachedNativeCam = ctrlLiveCam;
    } else if (FFIsUserPtr(sCachedNativeCam) && FFScoreNativeCamera(sCachedNativeCam, off, YES) >= 1200) {
        nativeCam = sCachedNativeCam;
    } else {
        nativeCam = FFFindActiveNativeCamera(procInfo, off, matchGame, curGame);
        if (FFIsUserPtr(nativeCam)) sCachedNativeCam = nativeCam;
    }
    if (!FFIsUserPtr(nativeCam) && sLastGoodPID == procInfo->pid &&
        frameNowSec < sLastGoodUntilSec && FFIsUserPtr(sLastGoodNativeCam)) {
        nativeCam = sLastGoodNativeCam;
    }
    if (!FFIsUserPtr(nativeCam)) {
        FFClearAimFocusTarget(localPlayer, off);
        FFClearSilentAimTarget(procInfo->pid, localPlayer, followCam, off);
        FFClearNoSpreadPatch(procInfo->pid);
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "nocam");
        return YES;
    }

    uint64_t localWeapon = 0;
    BOOL isFiring = NO;
    BOOL isSighting = NO;
    if (FFIsUserPtr(localPlayer)) {
        FFReadLocalPlayerAimTriggers(procInfo, localPlayer, off, &localWeapon, &isFiring, &isSighting);
        outScene->localFiring = isFiring;
        FFApplyWeaponTunings(procInfo->pid, procInfo->unityFrameworkBase, localPlayer, localWeapon, camBase, followCam,
                             settings, off, outScene->featureLog, sizeof(outScene->featureLog));
    }

    float liveFOV = FFProcReadF32(nativeCam + off->cameraFieldOfViewOffset);
    outScene->currentFOV = liveFOV;
    if (settings && settings->wideCamEnabled) {
        if (!gFOVModified && !isSighting && liveFOV >= 35.0f && liveFOV <= 90.0f) {
            gOriginalFOV = liveFOV;
            gFOVModified = YES;
        } else if (!gFOVModified) {
            gOriginalFOV = 60.0f;
            gFOVModified = YES;
        }
        float baseFOV = (gOriginalFOV >= 35.0f && gOriginalFOV <= 90.0f) ? gOriginalFOV : 60.0f;
        float targetFOV = settings->wideCamFOV;
        if (targetFOV < 40.0f) targetFOV = 40.0f;
        if (targetFOV > 125.0f) targetFOV = 125.0f;

        float desiredDelta = targetFOV - baseFOV;
        FFApplyFollowCameraFOV(followCam, liveFOV, targetFOV, desiredDelta, off, !isSighting);
        outScene->currentFOV = isSighting ? liveFOV : targetFOV;
    } else if (gFOVModified) {
        FFApplyFollowCameraFOV(followCam, liveFOV, gOriginalFOV, 0.0f, off, YES);
        gFOVModified = NO;
    }

    FFMat4 worldToCam = {0}, projMat = {0};
    BOOL w2cOK = FFProcMemRead(nativeCam + off->cameraWorldToCamOffset, &worldToCam, sizeof(worldToCam));
    BOOL projOK = FFProcMemRead(nativeCam + off->cameraProjectionOffset, &projMat, sizeof(projMat));
    if (!w2cOK || !projOK) {
        FFProcMemFlushTLB();
        if (!w2cOK) w2cOK = FFProcMemRead(nativeCam + off->cameraWorldToCamOffset, &worldToCam, sizeof(worldToCam));
        if (!projOK) projOK = FFProcMemRead(nativeCam + off->cameraProjectionOffset, &projMat, sizeof(projMat));
    }
    if (!w2cOK || !projOK) {
        if (sLastGoodPID == procInfo->pid && frameNowSec < sLastGoodUntilSec) {
            worldToCam = sLastGoodW2C;
            projMat = sLastGoodProj;
        } else {
            FFClearAimFocusTarget(localPlayer, off);
            FFClearSilentAimTarget(procInfo->pid, localPlayer, followCam, off);
            FFClearNoSpreadPatch(procInfo->pid);
            snprintf(outScene->debugReason, sizeof(outScene->debugReason), "nomat");
            return YES;
        }
    } else {
        sLastGoodPID = procInfo->pid;
        sLastGoodMatchGame = matchGame;
        sLastGoodMatchObj = matchObj;
        if (FFIsUserPtr(localPlayer)) sLastGoodLocalPlayer = localPlayer;
        sLastGoodNativeCam = nativeCam;
        sLastGoodW2C = worldToCam;
        sLastGoodProj = projMat;
        sLastGoodUntilSec = frameNowSec + 0.08;
    }
    FFMat4 viewProj = FFMat4Mul(&projMat, &worldToCam);

    // Derive camera world position from WorldToCamera
    FFVec3 camPos = {
        -(worldToCam.m[0] * worldToCam.m[12] + worldToCam.m[1] * worldToCam.m[13] + worldToCam.m[2] * worldToCam.m[14]),
        -(worldToCam.m[4] * worldToCam.m[12] + worldToCam.m[5] * worldToCam.m[13] + worldToCam.m[6] * worldToCam.m[14]),
        -(worldToCam.m[8] * worldToCam.m[12] + worldToCam.m[9] * worldToCam.m[13] + worldToCam.m[10] * worldToCam.m[14]),
    };
    outScene->cameraPos = camPos;

    int32_t localTeam = FFIsUserPtr(localPlayer) ? FFProcReadS32(localPlayer + off->playerTeamIndexOffset) : -1;
    uint8_t localTeamByte = (FFIsUserPtr(localPlayer) && off->playerTeamByteOffset)
        ? FFProcReadU8(localPlayer + off->playerTeamByteOffset) : 0;
    uint64_t localUserID = (FFIsUserPtr(localPlayer) && off->playerUserIDOffset)
        ? FFProcReadU64(localPlayer + off->playerUserIDOffset) : 0;
    int32_t localFaction = -1;
    if (FFIsUserPtr(localPlayer)) {
        uint64_t localPriPool = FFProcReadU64(localPlayer + off->playerPRIDataPoolOffset);
        int32_t lf = 0;
        // Player::get_FactionId() reads PRIData key 0x22 (34) — exact key compared by GameFacade::IsTeammate.
        if (FFIsUserPtr(localPriPool) && FFReadPRIDataInt32(localPriPool, 0x22, off, &lf) && lf >= 1) {
            localFaction = lf;
        }
    }
    float espMaxDist = (settings && settings->espMaxDistance >= 50.0f && settings->espMaxDistance <= 500.0f)
        ? settings->espMaxDistance : 300.0f;
    outScene->rawPlayerCount = rawCount;

    // 4. Collect active Gloo Walls (IceWalls) ONLY when Aimbot/SilentAim needs occlusion checks
    FFIceWallOBB iceWalls[FF_MAX_ICEWALLS];
    int iceWallCount = 0;
    if (settings && (settings->aimEnabled || settings->silentAimEnabled)) {
        iceWallCount = FFCollectIceWalls(matchGame, off, iceWalls, FF_MAX_ICEWALLS);
    }

    // Match the exact origin used by FollowCamera AimAssist (`CachedCameraTransfrom` -> fallback `camPos`)
    FFVec3 rayOrigin = camPos;
    if (FFIsUserPtr(followCam) && off->camControllerCachedTransformOffset) {
        FFVec3 followCamPos = {0};
        uint64_t followCamTf = FFProcReadU64(followCam + off->camControllerCachedTransformOffset);
        if (FFReadTransformWorldPos(followCamTf, off, &followCamPos) && FFV3Dist(followCamPos, camPos) < 2.5f) {
            rayOrigin = followCamPos;
        }
    }

    double nowSec = FFNowSeconds();

    // 5. Build pending 3D enemy snapshots (re-projected after entity reads for zero-trailing camera sync)
    typedef struct {
        uint64_t playerPtr;
        int32_t hp;
        int32_t maxHp;
        float distanceMeters;
        BOOL isTeammate;
        BOOL engineVisible;
        FFVec3 headWorld;
        FFVec3 rootWorld;
        uint64_t headNodePtr;
        uint64_t rootNodePtr;
        uint64_t headTfAccess;
        uint64_t rootTfAccess;
        int32_t headTfIdx;
        int32_t rootTfIdx;
        BOOL hasRealHead;
        FFVec3 bonesWorld[FFBoneCount];
        uint64_t poseTfAccess[FFBoneCount];
        int32_t poseTfIdx[FFBoneCount];
        BOOL boneValid[FFBoneCount];
        BOOL boneOccluded[FFBoneCount];
        BOOL bonesFreshFromStep5;
        char name[64];
    } FFPendingPlayer3D;

    typedef struct {
        uint64_t playerPtr;
        double lastSec;
        FFVec3 lastHead;
        FFVec3 vel;
        uint32_t sampleCount;
    } FFTargetVelEntry;

    typedef struct {
        uint64_t playerPtr;
        double expiresAt;
        double tfRefExpiresAt;
        FFVec3 headWorld;
        FFVec3 rootWorld;
        uint64_t rootNodePtr;
        uint64_t headNodePtr;
        uint64_t rootTfAccess;
        uint64_t headTfAccess;
        int32_t rootTfIdx;
        int32_t headTfIdx;
        BOOL hasRealHead;
        FFVec3 posePos[FFBoneCount];
        uint64_t poseNodePtrs[FFBoneCount];
        uint64_t poseTfAccess[FFBoneCount];
        int32_t poseTfIdx[FFBoneCount];
        BOOL poseValid[FFBoneCount];
    } FFLastGoodPoseEntry;
    static pid_t sPoseCachePID = -1;
    static uint32_t sPoseCacheGen = 0;
    static FFLastGoodPoseEntry sPoseCache[FF_MAX_PLAYERS];
    static FFTargetVelEntry sVelEst[FF_MAX_PLAYERS];
    if (sPoseCachePID != procInfo->pid || sPoseCacheGen != gSceneResetGen) {
        sPoseCachePID = procInfo->pid;
        sPoseCacheGen = gSceneResetGen;
        memset(sPoseCache, 0, sizeof(sPoseCache));
        memset(sVelEst, 0, sizeof(sVelEst));
    }

    FFPendingPlayer3D pending[FF_MAX_PLAYERS];
    int pendingCount = 0;
    int totalEnemies = 0;
    BOOL useAimbot = (settings && settings->aimEnabled && !settings->silentAimEnabled);
    BOOL useSilent = (settings && settings->silentAimEnabled && !settings->aimEnabled);
    BOOL hasAimCandidate = NO;
    float baseFovRadius = (settings && settings->aimFovRadius >= 40.0f) ? settings->aimFovRadius : 110.0f;
    float bestAimScore = 1e9f;
    FFVec3 bestAimWorld = {0};
    FFVec3 bestAimHeadWorld = {0};
    FFVec3 bestAimNeckWorld = {0};
    FFVec3 bestAimChestWorld = {0};
    FFVec3 bestAimVelLead = {0};
    uint64_t bestAimHeadNode = 0;
    uint64_t bestAimNeckNode = 0;
    uint64_t bestAimChestNode = 0;
    uint64_t bestAimPlayer = 0;
    CGPoint screenCenter = CGPointMake(screenPts.width * 0.5, screenPts.height * 0.5);
    int32_t aimBoneMode = (settings && !settings->randomBoneEnabled) ? settings->aimBone : 0;

    for (int i = 0; i < rawCount; ++i) {
        uint64_t p = rawPlayers[i];
        if (!FFIsUserPtr(p) || p == localPlayer) continue;
        if (off->playerIsLocalFlagOffset && FFProcReadU8(p + off->playerIsLocalFlagOffset)) continue;
        if (localUserID != 0 && off->playerUserIDOffset && FFProcReadU64(p + off->playerUserIDOffset) == localUserID) {
            continue;
        }

        uint8_t isDead = FFProcReadU8(p + off->attackableIsDeadOffset);
        if (isDead) continue;

        uint64_t priPool = FFProcReadU64(p + off->playerPRIDataPoolOffset);

        // Filter teammates via PRIData key 0x22 (`get_FactionId`), `TeamIndex`, and `MatchGame::IsSameTeam` byte (+0x488)
        int32_t pFaction = -1;
        BOOL hasPFaction = (FFIsUserPtr(priPool) && FFReadPRIDataInt32(priPool, 0x22, off, &pFaction));
        int32_t team = FFProcReadS32(p + off->playerTeamIndexOffset);
        uint8_t teamByte = off->playerTeamByteOffset ? FFProcReadU8(p + off->playerTeamByteOffset) : 0;
        BOOL sameTeam = (localFaction >= 1 && hasPFaction && pFaction == localFaction) ||
                        (localTeam > 0 && team == localTeam) ||
                        (localTeamByte > 0 && teamByte == localTeamByte);
        if (sameTeam) continue;

        // Filter knocked / downed players via PRIData 0x109, bleed bools (+0x13c8/+0x13c9/+0xe8), and IsDieing pose == 8
        if (FFIsPlayerKnockedDown(p, priPool, off)) continue;

        // Engine & instance/room visibility (Training Ground phased rooms + HumanTarget pool mannequins):
        // When false, skip ESP, `totalEnemies`, and Aimbot completely so other-dimension actors never appear.
        BOOL engineVisible = YES;
        uint64_t visObj = FFProcReadU64(p + off->playerIsVisibleFlagOffset);
        if (FFIsUserPtr(visObj)) {
            uint32_t visMask = FFProcReadU32(visObj + 0x10);
            uint32_t visMode = FFProcReadU32(visObj + 0x18);
            engineVisible = (visMode == 1) ? (visMask != 0) : (visMask == 0xffffffffU);
        }
        uint64_t avatarMgr = 0;
        BOOL avatarLogicalVisible = FFCheckAvatarLogicalVisible(p, off, &avatarMgr);
        if (!engineVisible || !avatarLogicalVisible) continue;

        int32_t curHP = 200, maxHP = 200;
        if (FFReadPRIDataInt32(priPool, 0, off, &curHP)) {
            if (curHP <= 0) continue;
            if (!FFReadPRIDataInt32(priPool, 1, off, &maxHP) || maxHP <= 0) maxHP = 200;
            if (curHP > maxHP && maxHP < 500) maxHP = curHP;
        }

        // Read root & head world positions (`bone_Head` +0xa98 / eager +0x720) with cached TransformAccess refs
        FFLastGoodPoseEntry *poseSlot = NULL;
        int emptyPoseSlot = -1;
        for (int ps = 0; ps < FF_MAX_PLAYERS; ++ps) {
            if (sPoseCache[ps].playerPtr == p) { poseSlot = &sPoseCache[ps]; break; }
            if (emptyPoseSlot < 0 && (sPoseCache[ps].playerPtr == 0 || sPoseCache[ps].expiresAt <= frameNowSec)) {
                emptyPoseSlot = ps;
            }
        }
        BOOL tfCacheHot = (poseSlot && poseSlot->playerPtr == p && frameNowSec < poseSlot->tfRefExpiresAt);
        FFVec3 rootWorld = {0}, headWorld = {0};
        uint64_t rootNodePtr = 0, headNodePtr = 0;
        uint64_t rootTfAccess = 0, headTfAccess = 0;
        int32_t rootTfIdx = -1, headTfIdx = -1;
        BOOL hasRoot = NO, hasHead = NO;
        if (tfCacheHot && poseSlot->rootTfAccess && poseSlot->rootTfIdx >= 0 &&
            FFReadHierarchyIndexWorldPos(poseSlot->rootTfAccess, poseSlot->rootTfIdx, &rootWorld)) {
            hasRoot = YES;
            rootNodePtr = poseSlot->rootNodePtr;
            rootTfAccess = poseSlot->rootTfAccess;
            rootTfIdx = poseSlot->rootTfIdx;
        } else {
            hasRoot = FFReadPlayerBonePosAndNode(p, off, NULL, FFBoneRoot, &rootWorld, &rootNodePtr);
            if (hasRoot && rootNodePtr) FFReadTransformHierarchyRef(rootNodePtr, off, &rootTfAccess, &rootTfIdx);
        }
        if (tfCacheHot && poseSlot->headTfAccess && poseSlot->headTfIdx >= 0 &&
            FFReadHierarchyIndexWorldPos(poseSlot->headTfAccess, poseSlot->headTfIdx, &headWorld)) {
            hasHead = YES;
            headNodePtr = poseSlot->headNodePtr;
            headTfAccess = poseSlot->headTfAccess;
            headTfIdx = poseSlot->headTfIdx;
        } else {
            hasHead = FFReadPlayerBonePosAndNode(p, off, NULL, FFBoneHead, &headWorld, &headNodePtr);
            if (!hasHead && off->playerHeadTFOffset) {
                uint64_t htf = FFProcReadU64(p + off->playerHeadTFOffset);
                if (FFReadTransformWorldPos(htf, off, &headWorld)) {
                    headNodePtr = htf;
                    hasHead = YES;
                }
            }
            if (hasHead && headNodePtr) FFReadTransformHierarchyRef(headNodePtr, off, &headTfAccess, &headTfIdx);
        }
        if (!hasRoot && !hasHead) {
            hasRoot = FFReadComponentWorldPos(p, off, &rootWorld);
        }
        BOOL hasRealHead = hasHead;
        BOOL usedStaleRoot = NO;
        if (!hasRoot && !hasHead) {
            if (poseSlot && poseSlot->expiresAt > frameNowSec) {
                rootWorld = poseSlot->rootWorld;
                headWorld = poseSlot->headWorld;
                hasRoot = YES;
                hasHead = poseSlot->hasRealHead;
                hasRealHead = poseSlot->hasRealHead;
                usedStaleRoot = YES;
            } else {
                continue;
            }
        }
        if (!hasRoot) rootWorld = (FFVec3){headWorld.x, headWorld.y - 1.65f, headWorld.z};
        if (!hasHead) headWorld = (FFVec3){rootWorld.x, rootWorld.y + 1.65f, rootWorld.z};
        if (tfCacheHot && poseSlot && !usedStaleRoot && FFV3Dist(rootWorld, poseSlot->rootWorld) > 2.5f) {
            tfCacheHot = NO;
        }

        float dist = FFV3Dist(camPos, rootWorld);
        if (dist > espMaxDist) continue;

        CGPoint quickHead = CGPointZero, quickRoot = CGPointZero;
        float quickHW = 0.0f, quickRW = 0.0f;
        BOOL projHead = FFProjectWorldToScreen(&viewProj, headWorld, screenPts, &quickHead, &quickHW);
        BOOL projRoot = FFProjectWorldToScreen(&viewProj, rootWorld, screenPts, &quickRoot, &quickRW);
        BOOL enemyNearScreen = (dist <= 15.0f);
        if (!enemyNearScreen && (projHead || projRoot)) {
            CGFloat m = fmax(420.0, (CGFloat)baseFovRadius + 240.0);
            BOOL headOn = (projHead && quickHW > 0.20f &&
                           quickHead.x >= -m && quickHead.x <= screenPts.width + m &&
                           quickHead.y >= -m && quickHead.y <= screenPts.height + m);
            BOOL rootOn = (projRoot && quickRW > 0.20f &&
                           quickRoot.x >= -m && quickRoot.x <= screenPts.width + m &&
                           quickRoot.y >= -m && quickRoot.y <= screenPts.height + m);
            enemyNearScreen = (headOn || rootOn);
        }

        uint64_t dictNodes[FFBoneCount] = {0};
        FFVec3 posePos[FFBoneCount] = {{0}};
        uint64_t poseNodePtrs[FFBoneCount] = {0};
        uint64_t poseTfAccess[FFBoneCount] = {0};
        int32_t poseTfIdx[FFBoneCount];
        for (NSUInteger b = 0; b < FFBoneCount; ++b) poseTfIdx[b] = -1;
        BOOL poseValid[FFBoneCount] = {NO};
        BOOL poseFresh[FFBoneCount] = {NO};
        BOOL wantAimOrSilent = (useAimbot || useSilent);
        BOOL needDictBones = (enemyNearScreen && settings &&
                              (settings->showSkeleton || wantAimOrSilent));
        BOOL usedDictSkeletonStep5 = NO;
        if (needDictBones) {
            BOOL usedCachedRefs = NO;
            if (tfCacheHot) {
                int validCachedBones = 0;
                for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                    if (poseSlot->poseValid[b] && poseSlot->poseTfAccess[b] && poseSlot->poseTfIdx[b] >= 0) {
                        poseValid[b] = YES;
                        poseFresh[b] = YES;
                        posePos[b] = poseSlot->posePos[b];
                        poseNodePtrs[b] = poseSlot->poseNodePtrs[b];
                        poseTfAccess[b] = poseSlot->poseTfAccess[b];
                        poseTfIdx[b] = poseSlot->poseTfIdx[b];
                        validCachedBones++;
                    }
                }
                if (validCachedBones >= 6) {
                    usedCachedRefs = YES;
                    // Step 7 reads all 15 skeleton bones once right beside freshW2C/Proj; here read only bones Aim/Silent need.
                    if (hasRealHead && poseValid[FFBoneHead]) {
                        posePos[FFBoneHead] = headWorld;
                    } else if (wantAimOrSilent && poseValid[FFBoneHead]) {
                        FFReadHierarchyIndexWorldPos(poseTfAccess[FFBoneHead], poseTfIdx[FFBoneHead], &posePos[FFBoneHead]);
                    }
                    if (wantAimOrSilent && poseValid[FFBoneNeck]) {
                        FFReadHierarchyIndexWorldPos(poseTfAccess[FFBoneNeck], poseTfIdx[FFBoneNeck], &posePos[FFBoneNeck]);
                    }
                    if (wantAimOrSilent && (aimBoneMode == 2 || settings->randomBoneEnabled)) {
                        if (poseValid[FFBoneSpine]) {
                            FFReadHierarchyIndexWorldPos(poseTfAccess[FFBoneSpine], poseTfIdx[FFBoneSpine], &posePos[FFBoneSpine]);
                        }
                        if (poseValid[FFBoneHips]) {
                            FFReadHierarchyIndexWorldPos(poseTfAccess[FFBoneHips], poseTfIdx[FFBoneHips], &posePos[FFBoneHips]);
                        }
                    }
                    if (!poseValid[FFBoneSpine] || !poseValid[FFBoneLeftThigh] || !poseValid[FFBoneLeftKnee] ||
                        !poseValid[FFBoneRightThigh] || !poseValid[FFBoneRightKnee] ||
                        (!poseValid[FFBoneLeftShoulder] && !poseValid[FFBoneRightShoulder])) {
                        FFRecoverSkeletonFromHierarchy(off, poseNodePtrs, posePos, poseValid, poseTfAccess, poseTfIdx);
                        for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                            if (poseValid[b] && poseTfAccess[b] && poseTfIdx[b] >= 0) {
                                poseFresh[b] = YES;
                            } else if (!poseFresh[b]) {
                                poseValid[b] = NO;
                            }
                        }
                    }
                } else {
                    memset(poseValid, 0, sizeof(poseValid));
                    memset(poseFresh, 0, sizeof(poseFresh));
                    memset(poseTfAccess, 0, sizeof(poseTfAccess));
                    for (NSUInteger b = 0; b < FFBoneCount; ++b) poseTfIdx[b] = -1;
                }
            }
            if (!usedCachedRefs) {
                usedDictSkeletonStep5 = YES;
                FFGetPlayerBoneDictNodes(p, procInfo->pid, off, dictNodes);
                for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                    poseValid[b] = FFReadPlayerBonePosAndNode(p, off, dictNodes, (FFBoneSlot)b,
                                                              &posePos[b], &poseNodePtrs[b]);
                    if (poseValid[b]) {
                        poseFresh[b] = YES;
                        if (poseNodePtrs[b]) {
                            FFReadTransformHierarchyRef(poseNodePtrs[b], off, &poseTfAccess[b], &poseTfIdx[b]);
                        }
                    }
                }
                if (!poseValid[FFBoneHead] && hasRealHead) {
                    posePos[FFBoneHead] = headWorld;
                    poseValid[FFBoneHead] = YES;
                    poseFresh[FFBoneHead] = YES;
                    poseNodePtrs[FFBoneHead] = headNodePtr;
                    poseTfAccess[FFBoneHead] = headTfAccess;
                    poseTfIdx[FFBoneHead] = headTfIdx;
                }
                FFRecoverSkeletonFromHierarchy(off, poseNodePtrs, posePos, poseValid, poseTfAccess, poseTfIdx);
                for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                    if (poseValid[b]) poseFresh[b] = YES;
                }
                // Never copy stale poseSlot->posePos into moving bots: stale world coords create trailing ghost lines.
                FFSanitizePoseBones(rootWorld, posePos, poseValid);
            }
        }
        if (!poseSlot && emptyPoseSlot >= 0) {
            poseSlot = &sPoseCache[emptyPoseSlot];
        }
        if (poseSlot) {
            BOOL freshSlot = (poseSlot->playerPtr != p || poseSlot->expiresAt <= frameNowSec);
            if (freshSlot) {
                memset(poseSlot, 0, sizeof(*poseSlot));
                poseSlot->rootTfIdx = -1;
                poseSlot->headTfIdx = -1;
                for (NSUInteger b = 0; b < FFBoneCount; ++b) poseSlot->poseTfIdx[b] = -1;
            }
            poseSlot->playerPtr = p;
            if (!usedStaleRoot) {
                poseSlot->expiresAt = frameNowSec + 0.08;
                poseSlot->headWorld = headWorld;
                poseSlot->rootWorld = rootWorld;
                poseSlot->hasRealHead = hasRealHead;
            }
            if (!tfCacheHot || freshSlot) {
                poseSlot->tfRefExpiresAt = frameNowSec + 3.50;
            }
            if (rootNodePtr) poseSlot->rootNodePtr = rootNodePtr;
            if (headNodePtr) poseSlot->headNodePtr = headNodePtr;
            if (rootTfAccess && rootTfIdx >= 0) { poseSlot->rootTfAccess = rootTfAccess; poseSlot->rootTfIdx = rootTfIdx; }
            if (headTfAccess && headTfIdx >= 0) { poseSlot->headTfAccess = headTfAccess; poseSlot->headTfIdx = headTfIdx; }
            if (needDictBones) {
                for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                    if (poseFresh[b] && poseValid[b]) {
                        poseSlot->posePos[b] = posePos[b];
                        poseSlot->poseValid[b] = YES;
                        if (poseNodePtrs[b]) poseSlot->poseNodePtrs[b] = poseNodePtrs[b];
                        if (poseTfAccess[b] && poseTfIdx[b] >= 0) {
                            poseSlot->poseTfAccess[b] = poseTfAccess[b];
                            poseSlot->poseTfIdx[b] = poseTfIdx[b];
                        }
                    } else {
                        poseSlot->poseValid[b] = NO;
                    }
                }
            }
        }

        // Bot identification via Player +0x518 (IsClientBot), +0x519 (IsSamoAI), +0xb9a (IsHangUpBotAgent), & NPC subclasses
        uint64_t pKlass = 0;
        FFProcReadU64Resilient(p, &pKlass);
        BOOL isBot = NO;
        if ((off->playerIsClientBotOffset && FFProcReadU8(p + off->playerIsClientBotOffset) != 0) ||
            (off->playerIsSamoAIOffset && FFProcReadU8(p + off->playerIsSamoAIOffset) != 0) ||
            (off->playerIsHangUpBotOffset && FFProcReadU8(p + off->playerIsHangUpBotOffset) != 0) ||
            FFIsBotPlayerKlass(pKlass, procInfo->pid, off)) {
            isBot = YES;
        }
        NSString *nick = FFReadCachedPlayerNick(p, procInfo->pid, off);
        uint64_t pUid = 0;
        BOOL uidReadOK = (off->playerUserIDOffset && FFProcReadU64Resilient(p + off->playerUserIDOffset, &pUid));
        if (!isBot && nick.length == 0 && uidReadOK && pUid == 0) {
            isBot = YES;
        }

        BOOL showInESP = (!isBot || (settings && settings->showBots));
        if (showInESP) totalEnemies++;

        // AvatarMgr already validated room visibility above; skip 500-1500 dead Avatar renderer reads/frame
        BOOL rendererVisible = enemyNearScreen;
        (void)avatarMgr;

        // Evaluate Aimbot / Silent Aim candidate inside FOV circle (upper-skull center + 3D strafe/jump velocity lead)
        if (wantAimOrSilent && enemyNearScreen && !(settings->aimIgnoreBots && isBot)) {
            FFVec3 baseHead = poseValid[FFBoneHead] ? posePos[FFBoneHead] : headWorld;

            FFVec3 velLead = {0, 0, 0};
            if (!usedStaleRoot) {
                FFTargetVelEntry *ve = NULL;
                int emptyVe = -1;
                int oldestVe = 0;
                double oldestSec = 1e30;
                for (int vi = 0; vi < FF_MAX_PLAYERS; ++vi) {
                    if (sVelEst[vi].playerPtr == p) { ve = &sVelEst[vi]; break; }
                    if (emptyVe < 0 && sVelEst[vi].playerPtr == 0) emptyVe = vi;
                    if (sVelEst[vi].lastSec < oldestSec) {
                        oldestSec = sVelEst[vi].lastSec;
                        oldestVe = vi;
                    }
                }
                if (!ve) {
                    ve = &sVelEst[(emptyVe >= 0) ? emptyVe : oldestVe];
                    memset(ve, 0, sizeof(*ve));
                    ve->playerPtr = p;
                }
                double dt = frameNowSec - ve->lastSec;
                if (ve->lastSec > 0.0 && dt >= 0.004 && dt <= 0.150) {
                    float stepDist = FFV3Dist(baseHead, ve->lastHead);
                    if (isfinite(stepDist) && stepDist <= 2.5f) {
                        FFVec3 instV = {
                            (baseHead.x - ve->lastHead.x) / (float)dt,
                            (baseHead.y - ve->lastHead.y) / (float)dt,
                            (baseHead.z - ve->lastHead.z) / (float)dt
                        };
                        if (FFV3LenSq(instV) <= 256.0f) {
                            float alpha = (ve->sampleCount < 2U) ? 0.65f : 0.48f;
                            ve->vel.x += (instV.x - ve->vel.x) * alpha;
                            ve->vel.y += (instV.y - ve->vel.y) * alpha;
                            ve->vel.z += (instV.z - ve->vel.z) * alpha;
                            if (ve->sampleCount < 1000U) ve->sampleCount++;
                        } else {
                            ve->vel = (FFVec3){0, 0, 0};
                            ve->sampleCount = 1U;
                        }
                    } else {
                        ve->vel = (FFVec3){0, 0, 0};
                        ve->sampleCount = 1U;
                    }
                } else if (ve->lastSec <= 0.0 || dt > 0.150) {
                    ve->vel = (FFVec3){0, 0, 0};
                    ve->sampleCount = 1U;
                }
                ve->lastHead = baseHead;
                ve->lastSec = frameNowSec;

                if (ve->sampleCount >= 2U) {
                    float leadXZ = useSilent ? fminf(0.026f, 0.018f + dist * 0.00025f)
                                             : fminf(0.052f, 0.034f + dist * 0.00050f);
                    float leadY = 0.0f;
                    if (fabsf(ve->vel.y) >= 0.35f) {
                        leadY = useSilent ? 0.022f : 0.036f;
                    }
                    FFVec3 rawLead = {ve->vel.x * leadXZ, ve->vel.y * leadY, ve->vel.z * leadXZ};
                    float xzLen = sqrtf(rawLead.x * rawLead.x + rawLead.z * rawLead.z);
                    float maxXZ = useSilent ? 0.22f : 0.42f;
                    if (xzLen > maxXZ && xzLen > 1e-4f) {
                        float ks = maxXZ / xzLen;
                        rawLead.x *= ks;
                        rawLead.z *= ks;
                    }
                    float maxY = useSilent ? 0.16f : 0.24f;
                    if (rawLead.y > maxY) rawLead.y = maxY;
                    else if (rawLead.y < -maxY) rawLead.y = -maxY;
                    velLead = rawLead;
                }
            }

            FFVec3 headAimPos = (!hasRealHead && !poseValid[FFBoneHead])
                ? (FFVec3){baseHead.x, baseHead.y - 0.030f, baseHead.z}
                : (FFVec3){baseHead.x, baseHead.y + 0.020f, baseHead.z};
            if (poseValid[FFBoneNeck]) {
                FFVec3 neckToHead = FFV3Sub(baseHead, posePos[FFBoneNeck]);
                float hnDist = FFV3Len(neckToHead);
                if (isfinite(hnDist) && hnDist >= 0.04f && hnDist <= 0.35f) {
                    float upShift = fminf(0.026f, fmaxf(0.014f, hnDist * 0.14f));
                    float s = upShift / hnDist;
                    headAimPos = (FFVec3){
                        baseHead.x + neckToHead.x * s,
                        baseHead.y + neckToHead.y * s,
                        baseHead.z + neckToHead.z * s
                    };
                }
            }
            FFVec3 neckAimPos = poseValid[FFBoneNeck]
                ? posePos[FFBoneNeck]
                : (FFVec3){headAimPos.x, headAimPos.y - 0.14f, headAimPos.z};
            FFVec3 chestAimPos = poseValid[FFBoneSpine]
                ? posePos[FFBoneSpine]
                : (poseValid[FFBoneHips]
                    ? (FFVec3){
                        0.55f * neckAimPos.x + 0.45f * posePos[FFBoneHips].x,
                        0.55f * neckAimPos.y + 0.45f * posePos[FFBoneHips].y,
                        0.55f * neckAimPos.z + 0.45f * posePos[FFBoneHips].z
                    }
                    : (FFVec3){
                        rootWorld.x,
                        rootWorld.y + 0.62f * fmaxf(0.45f, headAimPos.y - rootWorld.y),
                        rootWorld.z
                    });

            headAimPos = FFV3Add(headAimPos, velLead);
            neckAimPos = FFV3Add(neckAimPos, velLead);
            chestAimPos = FFV3Add(chestAimPos, velLead);

            FFVec3 aimPos = headAimPos;
            if (!settings->randomBoneEnabled) {
                if (aimBoneMode == 1) aimPos = neckAimPos;
                else if (aimBoneMode == 2) aimPos = chestAimPos;
            }

            BOOL wallBlocked = NO;
            for (int w = 0; w < iceWallCount; ++w) {
                if (FFSegmentIntersectsOBB(rayOrigin, aimPos, &iceWalls[w])) {
                    wallBlocked = YES;
                    break;
                }
            }

            CGPoint aimScreen = CGPointZero;
            float aimW = 0;
            if (!wallBlocked && FFProjectWorldToScreen(&viewProj, aimPos, screenPts, &aimScreen, &aimW)) {
                float dx = (float)(aimScreen.x - screenCenter.x);
                float dy = (float)(aimScreen.y - screenCenter.y);
                float d2d = sqrtf(dx * dx + dy * dy);
                float fovFrac = d2d / fmaxf(baseFovRadius, 1.0f);
                float score = dist + fovFrac * 3.0f;
                if (d2d <= baseFovRadius && score < bestAimScore) {
                    bestAimScore = score;
                    bestAimWorld = aimPos;
                    bestAimHeadWorld = headAimPos;
                    bestAimNeckWorld = neckAimPos;
                    bestAimChestWorld = chestAimPos;
                    bestAimVelLead = velLead;
                    bestAimHeadNode = poseNodePtrs[FFBoneHead] ?: headNodePtr;
                    bestAimNeckNode = poseNodePtrs[FFBoneNeck];
                    bestAimChestNode = poseNodePtrs[FFBoneSpine];
                    bestAimPlayer = p;
                    hasAimCandidate = YES;
                }
            }
        }

        if (!showInESP || pendingCount >= FF_MAX_PLAYERS) continue;

        FFPendingPlayer3D item;
        memset(&item, 0, sizeof(item));
        item.playerPtr = p;
        item.hp = curHP;
        item.maxHp = maxHP;
        item.distanceMeters = dist;
        item.isTeammate = sameTeam;
        item.engineVisible = rendererVisible;
        item.headWorld = headWorld;
        item.rootWorld = rootWorld;
        item.headNodePtr = headNodePtr;
        item.rootNodePtr = rootNodePtr;
        item.headTfAccess = headTfAccess;
        item.rootTfAccess = rootTfAccess;
        item.headTfIdx = headTfIdx;
        item.rootTfIdx = rootTfIdx;
        item.hasRealHead = hasRealHead;
        item.bonesFreshFromStep5 = usedDictSkeletonStep5;
        for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
            item.poseTfAccess[b] = poseTfAccess[b];
            item.poseTfIdx[b] = poseTfIdx[b];
        }

        if (settings && settings->showName) {
            if (nick.length > 0) {
                strlcpy(item.name, nick.UTF8String ?: "", sizeof(item.name));
            } else {
                strlcpy(item.name, isBot ? "[BOT]" : "Enemy", sizeof(item.name));
            }
        }

        if (settings && settings->showSkeleton && enemyNearScreen) {
            for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                if (!poseValid[b]) continue;
                FFVec3 bpos = posePos[b];
                item.boneValid[b] = YES;
                item.bonesWorld[b] = bpos;
                item.boneOccluded[b] = NO;
            }
        }

        pending[pendingCount++] = item;
    }

    // 6. Optional Random Bone selector (overrides default aimBone, weighted strongly toward Head, checking FOV & cover per bone)
    int32_t effectiveBoneMode = aimBoneMode;
    if (settings && settings->randomBoneEnabled) {
        static uint32_t sRbResetGen = 0;
        static uint64_t sRbLastTarget = 0;
        static int32_t sRbBone = 0;
        static int sRbHeadStreak = 0;
        static double sRbNextSwitchSec = 0.0;
        static uint32_t sRbSeed = 0x9e3779b9U;
        if (sRbResetGen != gSceneResetGen) {
            sRbResetGen = gSceneResetGen;
            sRbLastTarget = 0;
            sRbBone = 0;
            sRbHeadStreak = 0;
            sRbNextSwitchSec = 0.0;
        }
        if (bestAimPlayer != sRbLastTarget) {
            sRbLastTarget = bestAimPlayer;
            sRbBone = 0;
            sRbHeadStreak = 0;
            sRbNextSwitchSec = 0.0;
        }
        BOOL firingActive = (isFiring || (nowSec <= gSilentHoldUntilSec &&
                                        (atomic_load(&gSilentBTActiveAtomic) ||
                                         atomic_load(&gSilentPatchActiveAtomic))));
        BOOL rbEngaging = hasAimCandidate && firingActive && (useAimbot || useSilent);
        if (!rbEngaging) {
            if (!hasAimCandidate) {
                sRbBone = 0;
                sRbHeadStreak = 0;
                sRbNextSwitchSec = 0.0;
            }
        } else if (nowSec >= sRbNextSwitchSec) {
            sRbSeed ^= sRbSeed << 13;
            sRbSeed ^= sRbSeed >> 17;
            sRbSeed ^= sRbSeed << 5;
            if (sRbBone != 0) {
                sRbBone = 0;
                sRbHeadStreak = 1;
            } else {
                sRbHeadStreak++;
                if ((sRbHeadStreak >= 2 && (sRbSeed % 100U) < 72U) || sRbHeadStreak >= 3) {
                    sRbBone = ((sRbSeed >> 8) & 1U) ? 2 : 1; // Neck (1) or Chest (2)
                    sRbHeadStreak = 0;
                }
            }
            sRbNextSwitchSec = nowSec + (0.105 + (double)(sRbSeed % 5U) * 0.012);
        }
        effectiveBoneMode = sRbBone;
        if (hasAimCandidate) {
            FFVec3 chosen = (effectiveBoneMode == 1) ? bestAimNeckWorld
                          : ((effectiveBoneMode == 2) ? bestAimChestWorld : bestAimHeadWorld);
            if (effectiveBoneMode != 0) {
                for (int fallbackTry = 0; fallbackTry < 2; ++fallbackTry) {
                    FFVec3 candPt = (effectiveBoneMode == 2) ? bestAimChestWorld : ((effectiveBoneMode == 1) ? bestAimNeckWorld : bestAimHeadWorld);
                    BOOL blocked = NO;
                    for (int w = 0; w < iceWallCount; ++w) {
                        if (FFSegmentIntersectsOBB(rayOrigin, candPt, &iceWalls[w])) {
                            blocked = YES;
                            break;
                        }
                    }
                    BOOL inFov = NO;
                    if (!blocked) {
                        CGPoint bs = CGPointZero;
                        float bw = 0.0f;
                        if (FFProjectWorldToScreen(&viewProj, candPt, screenPts, &bs, &bw)) {
                            float dx = (float)(bs.x - screenCenter.x);
                            float dy = (float)(bs.y - screenCenter.y);
                            inFov = (sqrtf(dx * dx + dy * dy) <= baseFovRadius);
                        }
                    }
                    if (!blocked && inFov) {
                        chosen = candPt;
                        break;
                    }
                    effectiveBoneMode = (effectiveBoneMode == 2) ? 1 : 0;
                    chosen = (effectiveBoneMode == 1) ? bestAimNeckWorld : bestAimHeadWorld;
                    if (effectiveBoneMode == 0) break;
                }
            }
            bestAimWorld = chosen;
        }
    }

    // 7. Distinct Mutually-Exclusive Aimbot & Safe On-Fire Assist (via un-shadowed GBLBPEIBBFE Player+0x6f0)
    if (useAimbot && hasAimCandidate && FFIsUserPtr(localPlayer)) {
        if (atomic_load(&gSilentPatchActiveAtomic)) {
            FFClearSilentAimTarget(procInfo->pid, localPlayer, followCam, off);
        }
        BOOL shouldAim = NO;
        switch (settings->aimTrigger) {
            case 0: shouldAim = YES; break;                      // Always
            case 1: shouldAim = isFiring; break;                 // Fire only
            case 2: shouldAim = isSighting; break;               // Scope only
            default: shouldAim = (isFiring || isSighting); break;// Fire + Scope
        }
        if (shouldAim) {
            float aimDur = isFiring ? 0.18f : 0.22f;
            outScene->aimLocked = FFWriteAimFocusTarget(localPlayer, off, bestAimWorld, aimDur);
        } else {
            FFClearAimFocusTarget(localPlayer, off);
        }
    } else if (useSilent && hasAimCandidate && FFIsUserPtr(localPlayer)) {
        FFVec3 silentRayOrigin = rayOrigin;
        if (off->playerLastAimAdjustedOffset &&
            FFProcReadU8(localPlayer + off->playerLastAimAdjustedOffset) != 0) {
            FFVec3 pRoot = {0}, pHead = {0};
            BOOL gotRoot = FFReadPlayerBonePos(localPlayer, off, NULL, FFBoneRoot, &pRoot) ||
                           FFReadComponentWorldPos(localPlayer, off, &pRoot);
            BOOL gotHead = FFReadPlayerBonePos(localPlayer, off, NULL, FFBoneHead, &pHead) ||
                           (off->playerHeadTFOffset &&
                            FFReadTransformWorldPos(FFProcReadU64(localPlayer + off->playerHeadTFOffset), off, &pHead));
            if (gotRoot && gotHead) {
                // EPKKNLCIBGO switches trace origin from Camera.main to Player::get_AimStartPostion() (~head eye height above root XZ)
                silentRayOrigin = (FFVec3){pRoot.x, pHead.y, pRoot.z};
            } else if (off->playerLastAimInfoOffset && off->aimInfoStartPosOffset) {
                uint64_t lastAim = FFProcReadU64(localPlayer + off->playerLastAimInfoOffset);
                FFVec3 startPos = {0};
                if (FFIsUserPtr(lastAim) &&
                    FFProcMemRead(lastAim + off->aimInfoStartPosOffset, &startPos, sizeof(startPos)) &&
                    isfinite(startPos.x) && FFV3Dist(startPos, camPos) < 4.5f) {
                    silentRayOrigin = startPos;
                }
            }
        }
        uint64_t chosenBoneNode = (effectiveBoneMode == 1) ? bestAimNeckNode
                                : ((effectiveBoneMode == 2) ? bestAimChestNode : bestAimHeadNode);
        BOOL useNeckBlend = (effectiveBoneMode == 0 && bestAimNeckNode != 0);
        float chosenYBias = (effectiveBoneMode == 0) ? 0.020f : 0.0f;
        outScene->silentAimLocked = FFWriteSilentAimTarget(procInfo->pid, procInfo->unityFrameworkBase,
                                                           localPlayer, localWeapon, followCam, bestAimPlayer,
                                                           chosenBoneNode, bestAimNeckNode, useNeckBlend,
                                                           chosenYBias,
                                                           silentRayOrigin, bestAimWorld, bestAimVelLead,
                                                           settings->aimTrigger, isFiring, isSighting, off);
    } else {
        FFClearAimFocusTarget(localPlayer, off);
        FFClearSilentAimTarget(procInfo->pid, localPlayer, followCam, off);
    }

    // 7. Refresh enemy transforms FIRST, then read fresh Proj + WorldToCamera LAST right before 2D projection
    // so fast camera panning has near-zero angular lag between matrix read and SpringBoard frame publish.
    if (pendingCount > 0) {
        FFTfBeginFrameCache();
        int refreshCap = pendingCount;
        BOOL wantSkelRefresh = (settings && settings->showSkeleton);
        for (int ri = 0; ri < refreshCap; ++ri) {
            FFPendingPlayer3D *it = &pending[ri];
            FFVec3 fr = {0}, fh = {0};
            if (it->rootTfAccess && it->rootTfIdx >= 0 &&
                FFReadHierarchyIndexWorldPos(it->rootTfAccess, it->rootTfIdx, &fr) && isfinite(fr.x)) {
                it->rootWorld = fr;
            } else if (it->rootNodePtr && FFReadTransformWorldPos(it->rootNodePtr, off, &fr) && isfinite(fr.x)) {
                it->rootWorld = fr;
            }
            if (it->hasRealHead) {
                if (it->headTfAccess && it->headTfIdx >= 0 &&
                    FFReadHierarchyIndexWorldPos(it->headTfAccess, it->headTfIdx, &fh) && isfinite(fh.x)) {
                    it->headWorld = fh;
                } else if (it->headNodePtr && FFReadTransformWorldPos(it->headNodePtr, off, &fh) && isfinite(fh.x)) {
                    it->headWorld = fh;
                }
            } else if (it->rootNodePtr) {
                it->headWorld = (FFVec3){it->rootWorld.x, it->rootWorld.y + 1.65f, it->rootWorld.z};
            }
            if (wantSkelRefresh && !it->bonesFreshFromStep5) {
                for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                    if (!it->boneValid[b] || !it->poseTfAccess[b] || it->poseTfIdx[b] < 0) continue;
                    FFVec3 fb = {0};
                    if (FFReadHierarchyIndexWorldPos(it->poseTfAccess[b], it->poseTfIdx[b], &fb) && isfinite(fb.x)) {
                        it->bonesWorld[b] = fb;
                    }
                }
                FFSanitizePoseBones(it->rootWorld, it->bonesWorld, it->boneValid);
            }
        }

        FFMat4 freshW2C = {0}, freshProj = {0};
        BOOL fw2cOK = FFProcMemRead(nativeCam + off->cameraWorldToCamOffset, &freshW2C, sizeof(freshW2C));
        BOOL fprojOK = FFProcMemRead(nativeCam + off->cameraProjectionOffset, &freshProj, sizeof(freshProj));
        if (!fw2cOK || !fprojOK) {
            FFProcMemFlushTLB();
            if (!fw2cOK) fw2cOK = FFProcMemRead(nativeCam + off->cameraWorldToCamOffset, &freshW2C, sizeof(freshW2C));
            if (!fprojOK) fprojOK = FFProcMemRead(nativeCam + off->cameraProjectionOffset, &freshProj, sizeof(freshProj));
        }
        BOOL validFreshProj = (fprojOK && isfinite(freshProj.m[0]) && isfinite(freshProj.m[5]) &&
                               fabsf(freshProj.m[0]) >= 0.05f && fabsf(freshProj.m[5]) >= 0.05f);
        BOOL validFreshW2C = (fw2cOK && isfinite(freshW2C.m[0]) && isfinite(freshW2C.m[12]) &&
                              isfinite(freshW2C.m[13]) && isfinite(freshW2C.m[14]));
        if (validFreshProj) {
            projMat = freshProj;
            sLastGoodProj = freshProj;
        }
        if (validFreshW2C) {
            worldToCam = freshW2C;
            sLastGoodW2C = freshW2C;
            outScene->cameraPos = (FFVec3){
                -(freshW2C.m[0] * freshW2C.m[12] + freshW2C.m[1] * freshW2C.m[13] + freshW2C.m[2] * freshW2C.m[14]),
                -(freshW2C.m[4] * freshW2C.m[12] + freshW2C.m[5] * freshW2C.m[13] + freshW2C.m[6] * freshW2C.m[14]),
                -(freshW2C.m[8] * freshW2C.m[12] + freshW2C.m[9] * freshW2C.m[13] + freshW2C.m[10] * freshW2C.m[14]),
            };
        }
        if (validFreshProj || validFreshW2C) {
            viewProj = FFMat4Mul(&projMat, &worldToCam);
            if (validFreshProj && validFreshW2C) {
                sLastGoodUntilSec = FFNowSeconds() + 0.08;
            }
        }
    }

    int outCount = 0;
    for (int i = 0; i < pendingCount && outCount < FF_MAX_PLAYERS; ++i) {
        const FFPendingPlayer3D *it = &pending[i];
        CGPoint headPt = CGPointZero, rootPt = CGPointZero;
        float headW = 0, rootW = 0;
        FFVec3 topWorld = {it->headWorld.x, it->headWorld.y + 0.22f, it->headWorld.z};
        BOOL hasHeadPt = FFProjectWorldToScreen(&viewProj, topWorld, screenPts, &headPt, &headW) && (headW >= 0.20f);
        BOOL hasRootPt = FFProjectWorldToScreen(&viewProj, it->rootWorld, screenPts, &rootPt, &rootW) && (rootW >= 0.20f);
        if (!hasHeadPt && !hasRootPt) continue;

        FFPlayerSnapshot snap = {0};
        snap.playerPtr = it->playerPtr;
        snap.hp = it->hp;
        snap.maxHp = it->maxHp;
        snap.distanceMeters = it->distanceMeters;
        snap.isTeammate = it->isTeammate;
        snap.engineVisible = it->engineVisible;
        snap.hasHead = hasHeadPt;
        snap.hasRoot = hasRootPt;
        snap.headScreen = headPt;
        snap.rootScreen = rootPt;
        strlcpy(snap.name, it->name, sizeof(snap.name));

        if (hasHeadPt && hasRootPt) {
            CGFloat boxH = fabs(rootPt.y - headPt.y);
            if (boxH < 8.0) boxH = 8.0;
            CGFloat boxW = boxH * 0.54;
            CGFloat topY = fmin(headPt.y, rootPt.y);
            CGFloat centerX = (headPt.x + rootPt.x) * 0.5;
            snap.box2D = CGRectMake(centerX - boxW * 0.5, topY, boxW, boxH);
            snap.hasBox2D = YES;
        }

        if (settings && settings->showSkeleton) {
            for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                if (!it->boneValid[b]) continue;
                CGPoint bpt = CGPointZero;
                float bw = 0;
                if (FFProjectWorldToScreen(&viewProj, it->bonesWorld[b], screenPts, &bpt, &bw) && bw >= 0.20f) {
                    snap.bones[b].valid = YES;
                    snap.bones[b].screenPos = bpt;
                    snap.bones[b].occluded = NO;
                }
            }
        }
        outScene->players[outCount++] = snap;
    }
    outScene->playerCount = outCount;
    outScene->totalEnemyCount = totalEnemies;

    snprintf(outScene->debugReason, sizeof(outScene->debugReason), "ok(r=%d)", rawCount);
    return YES;
}

#pragma mark - RAM Diagnostics Dump

static NSString *FFReadObjClassName(uint64_t obj, const FFGameOffsets *off) {
    if (!obj) return @"nil";
    if (!FFIsUserPtr(obj)) return [NSString stringWithFormat:@"badPtr=%#llx", obj];
    uint64_t klass = FFProcReadU64(obj);
    if (!FFIsUserPtr(klass)) return [NSString stringWithFormat:@"badCls=%#llx", klass];
    uint64_t namePtr = FFProcReadU64(klass + off->il2cppClassNameOffset);
    uint64_t nsPtr = FFProcReadU64(klass + off->il2cppClassNameOffset + 8);
    char nm[48] = {0}, ns[48] = {0};
    if (FFIsCStringPtr(namePtr)) FFProcReadCString(namePtr, nm, sizeof(nm));
    if (FFIsCStringPtr(nsPtr)) FFProcReadCString(nsPtr, ns, sizeof(ns));
    if (!nm[0] || (uint8_t)nm[0] < 0x20 || (uint8_t)nm[0] > 0x7e) {
        return [NSString stringWithFormat:@"cls=%#llx", klass];
    }
    if (ns[0] >= 0x20 && ns[0] <= 0x7e) {
        return [NSString stringWithFormat:@"%s.%s", ns, nm];
    }
    return [NSString stringWithUTF8String:nm] ?: @"cls?";
}

static NSString *FFSummarizeEntity(uint64_t p, const FFGameOffsets *off) {
    NSString *cls = FFReadObjClassName(p, off);
    if (!FFIsUserPtr(p)) return cls;

    int32_t curHP = -999, maxHP = -999;
    uint64_t priPool = FFProcReadU64(p + off->playerPRIDataPoolOffset);
    FFReadPRIDataInt32(priPool, 0, off, &curHP);
    FFReadPRIDataInt32(priPool, 1, off, &maxHP);

    uint8_t isDead = FFProcReadU8(p + off->attackableIsDeadOffset);
    int32_t team = FFProcReadS32(p + off->playerTeamIndexOffset);
    uint8_t isLoc = off->playerIsLocalFlagOffset ? FFProcReadU8(p + off->playerIsLocalFlagOffset) : 255;
    NSString *nick = FFProcReadIL2CPPString(FFProcReadU64(p + off->playerNickNameOffset), 24);
    FFVec3 pos = {0};
    BOOL hasTf = FFReadTransformWorldPos(FFProcReadU64(p + off->boneOffsets[FFBoneRoot]), off, &pos);
    if (!hasTf) hasTf = FFReadComponentWorldPos(p, off, &pos);

    return [NSString stringWithFormat:@"%#llx(%@) hp=%d/%d team=%d dead=%u loc=%u root=%d(%.1f,%.1f,%.1f) nick=%@",
            p, cls, curHP, maxHP, team, isDead, isLoc, hasTf ? 1 : 0, pos.x, pos.y, pos.z, nick ?: @"-"];
}

static void FFDumpCollectionField(uint64_t owner,
                                  uint32_t fldOff,
                                  const char *label,
                                  const FFGameOffsets *off,
                                  void (^emit)(NSString *)) {
    uint64_t cont = FFProcReadU64(owner + fldOff);
    if (!FFIsUserPtr(cont)) {
        emit([NSString stringWithFormat:@"[RAM-DUMP]   +%#04x %-14s -> %#llx", fldOff, label, cont]);
        return;
    }
    NSString *cName = FFReadObjClassName(cont, off);
    if ([cName containsString:@"List"]) {
        uint64_t items = FFProcReadU64(cont + 0x10);
        int32_t sz = FFProcReadS32(cont + 0x18);
        uint32_t cap = FFIsUserPtr(items) ? FFProcReadU32(items + 0x18) : 0;
        emit([NSString stringWithFormat:@"[RAM-DUMP]   +%#04x %-14s List(%@) ptr=%#llx sz=%d cap=%u items=%#llx",
              fldOff, label, cName, cont, sz, cap, items]);
        if (FFIsUserPtr(items) && sz > 0) {
            int32_t lim = sz < 4 ? sz : 4;
            for (int32_t i = 0; i < lim; ++i) {
                uint64_t elem = FFProcReadU64(items + 0x20 + (uint64_t)i * 8ULL);
                emit([NSString stringWithFormat:@"[RAM-DUMP]     [%d] %@", i, FFSummarizeEntity(elem, off)]);
            }
        }
    } else if ([cName containsString:@"HashSet"]) {
        uint64_t slots = FFProcReadU64(cont + 0x18);
        int32_t cnt = FFProcReadS32(cont + 0x20);
        int32_t lastIdx = FFProcReadS32(cont + 0x24);
        uint32_t cap = FFIsUserPtr(slots) ? FFProcReadU32(slots + 0x18) : 0;
        emit([NSString stringWithFormat:@"[RAM-DUMP]   +%#04x %-14s HashSet(%@) ptr=%#llx cnt=%d last=%d cap=%u slots=%#llx",
              fldOff, label, cName, cont, cnt, lastIdx, cap, slots]);
        if (FFIsUserPtr(slots) && cap > 0 && cap < 2048) {
            int printed = 0;
            uint32_t scanLim = cap < 64 ? cap : 64;
            for (uint32_t i = 0; i < scanLim && printed < 4; ++i) {
                uint64_t sAddr = slots + 0x20 + (uint64_t)i * 16ULL;
                int32_t hc = FFProcReadS32(sAddr);
                uint64_t val = FFProcReadU64(sAddr + 8);
                if (hc >= 0 && FFIsUserPtr(val)) {
                    emit([NSString stringWithFormat:@"[RAM-DUMP]     slot[%u] hc=%#x %@", i, hc, FFSummarizeEntity(val, off)]);
                    printed++;
                }
            }
        }
    } else {
        uint64_t entries = FFProcReadU64(cont + 0x18);
        int32_t cnt = FFProcReadS32(cont + 0x20);
        uint32_t arrLen = FFIsUserPtr(entries) ? FFProcReadU32(entries + 0x18) : 0;
        emit([NSString stringWithFormat:@"[RAM-DUMP]   +%#04x %-14s Dict(%@) ptr=%#llx cnt=%d arrLen=%u entries=%#llx",
              fldOff, label, cName, cont, cnt, arrLen, entries]);
        if (FFIsUserPtr(entries) && (cnt > 0 || arrLen > 0) && arrLen < 4096) {
            int printed = 0;
            uint32_t scanLim = arrLen < 64 ? arrLen : 64;
            // Probe both 40-byte (+0x20 value) and 24-byte (+0x10 value) entries
            for (uint32_t i = 0; i < scanLim && printed < 3; ++i) {
                uint64_t e40 = entries + 0x20 + (uint64_t)i * 40ULL;
                int32_t hc = FFProcReadS32(e40);
                uint64_t v40 = FFProcReadU64(e40 + 0x20);
                if (hc >= 0 && FFIsUserPtr(v40)) {
                    emit([NSString stringWithFormat:@"[RAM-DUMP]     40B[%u] %@", i, FFSummarizeEntity(v40, off)]);
                    printed++;
                }
            }
            if (printed == 0) {
                for (uint32_t i = 0; i < scanLim && printed < 4; ++i) {
                    uint64_t e24 = entries + 0x20 + (uint64_t)i * 24ULL;
                    int32_t hc = FFProcReadS32(e24);
                    uint64_t v24 = FFProcReadU64(e24 + 0x10);
                    if (hc >= 0 && FFIsUserPtr(v24)) {
                        emit([NSString stringWithFormat:@"[RAM-DUMP]     24B[%u] %@", i, FFSummarizeEntity(v24, off)]);
                        printed++;
                    }
                }
            }
            if (printed == 0 && cnt > 0) {
                uint64_t q[10] = {0};
                if (FFProcMemRead(entries + 0x20, q, sizeof(q))) {
                    emit([NSString stringWithFormat:
                          @"[RAM-DUMP]     rawQ[0..7]: %llx %llx %llx %llx | %llx %llx %llx %llx",
                          q[0], q[1], q[2], q[3], q[4], q[5], q[6], q[7]]);
                }
            }
        }
    }
}

void FFSceneDumpRAM(const FFTargetProcessInfo *procInfo,
                    const FFGameOffsets *off,
                    void (^logger)(NSString *line)) {
    void (^emit)(NSString *) = ^(NSString *s) {
        if (logger && s) logger(s);
    };
    if (!procInfo || !procInfo->unityFrameworkBase || !off || !off->valid) {
        emit(@"[RAM-DUMP] chưa attach FF VN hoặc chưa có offset");
        return;
    }

    emit([NSString stringWithFormat:@"[RAM-DUMP] PID=%d UF=%#llx meta=%#llx facadeRVA=%#llx camMgrRVA=%#llx dyn=%d",
          (int)procInfo->pid, procInfo->unityFrameworkBase, procInfo->globalMetadataAddr,
          off->gameFacadeTypeInfoRVA, off->cameraManagerRVA, off->fromDynamicResolver ? 1 : 0]);

    uint64_t facadeCls = 0, staticFields = 0;
    FFMemReadStatus fSt = FFMemReadOK, sfSt = FFMemReadOK;
    uint64_t fPte = 0, sfPte = 0;
    BOOL fOK = FFProcMemReadU64Status(procInfo->unityFrameworkBase + off->gameFacadeTypeInfoRVA, &facadeCls, &fSt, &fPte);
    BOOL sfOK = (fOK && FFIsUserPtr(facadeCls))
        ? FFProcMemReadU64Status(facadeCls + off->il2cppClassStaticFieldsOffset, &staticFields, &sfSt, &sfPte)
        : NO;
    uint64_t curGame = FFIsUserPtr(staticFields) ? FFProcReadU64(staticFields) : 0;
    uint64_t curMatchGame = FFIsUserPtr(staticFields) ? FFProcReadU64(staticFields + off->gameFacadeCurrentMatchGameOffset) : 0;

    NSString *fTag = fOK ? @"" : [NSString stringWithFormat:@" [f:%@]", FFMemReadStatusDescription(fSt, fPte)];
    NSString *sfTag = (fOK && FFIsUserPtr(facadeCls) && !sfOK)
        ? [NSString stringWithFormat:@" [sf:%@]", FFMemReadStatusDescription(sfSt, sfPte)]
        : @"";
    emit([NSString stringWithFormat:@"[RAM-DUMP] facadeCls=%#llx%@ sf=%#llx%@ CurrentGame=%#llx(%@) CurrentMatchGame=%#llx(%@)",
          facadeCls, fTag, staticFields, sfTag, curGame, FFReadObjClassName(curGame, off),
          curMatchGame, FFReadObjClassName(curMatchGame, off)]);

    uint64_t matchGameCls = off->matchGameTypeInfoRVA
        ? FFProcReadU64(procInfo->unityFrameworkBase + off->matchGameTypeInfoRVA) : 0;
    uint64_t cands[2] = {curMatchGame, curGame};
    uint64_t chosenMatch = 0;
    uint64_t chosenGame = 0;
    for (int ci = 0; ci < 2; ++ci) {
        uint64_t g = cands[ci];
        if (!FFIsUserPtr(g) || (ci == 1 && g == cands[0])) continue;
        BOOL isMG = FFIsMatchGameObject(g, matchGameCls, off);
        uint64_t m = isMG ? FFProcReadU64(g + off->matchGameMatchOffset) : 0;
        uint64_t cc = isMG ? FFProcReadU64(g + off->matchGameCamControllerOffset) : 0;
        uint64_t rep = isMG ? FFProcReadU64(g + off->matchGameReplicationEntitiesOffset) : 0;
        uint64_t lrep = isMG ? FFProcReadU64(g + off->matchGameReplicationEntitiesOffset + 8) : 0;
        emit([NSString stringWithFormat:@"[RAM-DUMP] GameCand[%d]=%#llx(%@) isMG=%d m_Match=%#llx(%@) camCtrl=%#llx(%@) rep=%#llx lrep=%#llx",
              ci, g, FFReadObjClassName(g, off), isMG ? 1 : 0, m, FFReadObjClassName(m, off),
              cc, FFReadObjClassName(cc, off), rep, lrep]);
        if (!chosenMatch && FFIsUserPtr(m)) {
            chosenMatch = m;
            chosenGame = g;
        }
        if (FFIsUserPtr(rep)) {
            FFDumpCollectionField(g, off->matchGameReplicationEntitiesOffset, "m_RepEnts", off, emit);
        }
    }

    // Camera dump (Controller +0x20/+0x28 + GetCameraManager vector)
    uint64_t ccPtr = FFIsUserPtr(chosenGame) ? FFProcReadU64(chosenGame + off->matchGameCamControllerOffset) : 0;
    uint64_t mgdCam = FFIsUserPtr(ccPtr) ? FFProcReadU64(ccPtr + off->camControllerGameCameraOffset) : 0;
    uint64_t mgdCam2 = FFIsUserPtr(ccPtr) ? FFProcReadU64(ccPtr + off->camControllerGameCameraOffset + 8) : 0;
    uint64_t natCamFromCtrl = FFIsUserPtr(mgdCam) ? FFProcReadU64(mgdCam + 0x10) : 0;
    uint64_t natCam2 = FFIsUserPtr(mgdCam2) ? FFProcReadU64(mgdCam2 + 0x10) : 0;
    float natFOV = FFIsUserPtr(natCamFromCtrl) ? FFProcReadF32(natCamFromCtrl + off->cameraFieldOfViewOffset) : -1.0f;
    emit([NSString stringWithFormat:@"[RAM-DUMP] camCtrl=%#llx cam1=%#llx(%#llx) cam2=%#llx(%#llx) fov=%.1f",
          ccPtr, natCamFromCtrl, mgdCam, natCam2, mgdCam2, natFOV]);

    if (off->cameraManagerVecRVA) {
        uint64_t mgr = 0;
        FFMemReadStatus camSt = FFMemReadOK;
        uint64_t camPte = 0;
        BOOL camOK = FFProcMemReadU64Status(procInfo->unityFrameworkBase + off->cameraManagerVecRVA, &mgr, &camSt, &camPte);
        uint64_t buf1 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x10) : 0;
        uint64_t cnt1 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x20) : 0;
        uint64_t buf2 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x38) : 0;
        uint64_t cnt2 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x48) : 0;
        NSString *camTag = camOK ? @"" : [NSString stringWithFormat:@" [%@]", FFMemReadStatusDescription(camSt, camPte)];
        emit([NSString stringWithFormat:@"[RAM-DUMP] CamVec(%#llx)=%#llx%@ v1=(%#llx,%llu) v2=(%#llx,%llu)",
              off->cameraManagerVecRVA, mgr, camTag, buf1, cnt1, buf2, cnt2]);
        for (int v = 0; v < 2; ++v) {
            uint64_t b = (v == 0) ? buf1 : buf2;
            uint64_t c = (v == 0) ? cnt1 : cnt2;
            if (!FFIsUserPtr(b) || c == 0 || c > 32) continue;
            int32_t ids[32] = {0};
            if (FFProcMemRead(b, ids, (size_t)c * sizeof(int32_t))) {
                for (uint64_t i = 0; i < c && i < 8; ++i) {
                    uint64_t cam = FFResolveUnityObjectByInstanceID(procInfo, off, ids[i]);
                    float fov = FFIsUserPtr(cam) ? FFProcReadF32(cam + off->cameraFieldOfViewOffset) : -1.0f;
                    FFMat4 w2c = {0}, proj = {0};
                    uint8_t en = FFIsUserPtr(cam) ? FFProcReadU8(cam + 0x39) : 0;
                    if (FFIsUserPtr(cam)) {
                        FFProcMemRead(cam + off->cameraWorldToCamOffset, &w2c, sizeof(w2c));
                        FFProcMemRead(cam + off->cameraProjectionOffset, &proj, sizeof(proj));
                    }
                    emit([NSString stringWithFormat:@"[RAM-DUMP]   vec%d[%llu] id=%d cam=%#llx en=%u fov=%.1f p0=%.2f p11=%.2f p15=%.2f t=(%.1f,%.1f,%.1f)",
                          v, i, ids[i], cam, en, fov, proj.m[0], proj.m[11], proj.m[15], w2c.m[12], w2c.m[13], w2c.m[14]]);
                }
            }
        }
    }

    uint64_t playerRootCls = off->playerTypeInfoRVA
        ? FFProcReadU64(procInfo->unityFrameworkBase + off->playerTypeInfoRVA) : 0;
    if (off->baseGameTypeInfoRVA) {
        uint64_t bgCls = 0, bgSF = 0;
        FFMemReadStatus bgClsSt = FFMemReadOK, bgSFSt = FFMemReadOK;
        uint64_t bgClsPte = 0, bgSFPte = 0;
        BOOL bgClsOK = FFProcMemReadU64Status(procInfo->unityFrameworkBase + off->baseGameTypeInfoRVA, &bgCls, &bgClsSt, &bgClsPte);
        BOOL bgSFOK = (bgClsOK && FFIsUserPtr(bgCls))
            ? FFProcMemReadU64Status(bgCls + off->il2cppClassStaticFieldsOffset, &bgSF, &bgSFSt, &bgSFPte)
            : NO;
        uint64_t sAllEnts = FFIsUserPtr(bgSF) ? FFProcReadU64(bgSF + 8) : 0;
        uint64_t ents[FF_MAX_PLAYERS] = {0};
        int ec = 0;
        FFCollectPlayersFromDict(sAllEnts, 0x18, 0x10, 4096, playerRootCls, procInfo->pid, off, ents, &ec, FF_MAX_PLAYERS);
        int32_t totalAll = FFIsUserPtr(sAllEnts) ? FFProcReadS32(sAllEnts + 0x20) : -1;
        NSString *bgTag = !bgClsOK
            ? [NSString stringWithFormat:@" [bg:%@]", FFMemReadStatusDescription(bgClsSt, bgClsPte)]
            : ((FFIsUserPtr(bgCls) && !bgSFOK)
                ? [NSString stringWithFormat:@" [bgsf:%@]", FFMemReadStatusDescription(bgSFSt, bgSFPte)]
                : @"");
        emit([NSString stringWithFormat:@"[RAM-DUMP] BaseGame.sAllEntities=%#llx%@ total=%d players=%d playerCls=%#llx",
              sAllEnts, bgTag, totalAll, ec, playerRootCls]);
        for (int i = 0; i < ec && i < 6; ++i) {
            emit([NSString stringWithFormat:@"[RAM-DUMP]   allP[%d] %@", i, FFSummarizeEntity(ents[i], off)]);
        }
    }

    if (!FFIsUserPtr(chosenMatch)) {
        emit(@"[RAM-DUMP] m_Match == 0 (chưa có đối tượng Match sống)");
        return;
    }

    uint64_t localP = FFProcReadU64(chosenMatch + off->matchLocalPlayerOffset);
    if (!FFIsUserPtr(localP) && off->baseGameTypeInfoRVA && off->playerIsLocalFlagOffset) {
        uint64_t prCls = off->playerTypeInfoRVA
            ? FFProcReadU64(procInfo->unityFrameworkBase + off->playerTypeInfoRVA) : 0;
        uint64_t bCls = FFProcReadU64(procInfo->unityFrameworkBase + off->baseGameTypeInfoRVA);
        uint64_t bSF = FFIsUserPtr(bCls) ? FFProcReadU64(bCls + off->il2cppClassStaticFieldsOffset) : 0;
        uint64_t sAll = FFIsUserPtr(bSF) ? FFProcReadU64(bSF + 8) : 0;
        uint64_t ents[FF_MAX_PLAYERS] = {0};
        int ec = 0;
        if (FFIsUserPtr(sAll)) {
            FFCollectPlayersFromDict(sAll, 0x18, 0x10, 4096, prCls, procInfo->pid, off, ents, &ec, FF_MAX_PLAYERS);
            for (int ei = 0; ei < ec; ++ei) {
                if (FFIsUserPtr(ents[ei]) && FFProcReadU8(ents[ei] + off->playerIsLocalFlagOffset)) {
                    localP = ents[ei];
                    break;
                }
            }
        }
    }
    emit([NSString stringWithFormat:@"[RAM-DUMP] m_Match=%#llx(%@) localP(+%#x)=%@",
          chosenMatch, FFReadObjClassName(chosenMatch, off), off->matchLocalPlayerOffset,
          FFSummarizeEntity(localP, off)]);

    if (FFIsUserPtr(localP)) {
        // 1. PlayerAttributes (FireIntervalScale / ScatterRate / ODCGOPGCDFF)
        uint64_t attrs = off->playerAttributesOffset ? FFProcReadU64(localP + off->playerAttributesOffset) : 0;
        if (FFIsUserPtr(attrs)) {
            emit([NSString stringWithFormat:
                  @"[RAM-DUMP] Attrs=%#llx(%@) dynOff(fi1=%#x fi2=%#x sc=%#x odcg=%u@%#x) vals=(%.4f, %.4f, %.4f)",
                  attrs, FFReadObjClassName(attrs, off),
                  off->attrFireIntervalScaleOffset, off->attrFireIntervalScaleTwoOffset, off->attrScatterRateOffset,
                  off->attrScatterObjCount, off->odcgFloatOffset,
                  off->attrFireIntervalScaleOffset ? FFProcReadF32(attrs + off->attrFireIntervalScaleOffset) : -1.0f,
                  off->attrFireIntervalScaleTwoOffset ? FFProcReadF32(attrs + off->attrFireIntervalScaleTwoOffset) : -1.0f,
                  off->attrScatterRateOffset ? FFProcReadF32(attrs + off->attrScatterRateOffset) : -1.0f]);
            float attrFloats[224] = {0};
            if (FFProcMemRead(attrs + 0x10, attrFloats, sizeof(attrFloats))) {
                NSMutableString *s = [NSMutableString stringWithString:@"[RAM-DUMP] AttrsFloats:"];
                int hits = 0;
                for (int idx = 0; idx < 224 && hits < 28; ++idx) {
                    float v = attrFloats[idx];
                    if (isfinite(v) && fabsf(v) >= 0.01f && fabsf(v) <= 250.0f) {
                        [s appendFormat:@" +%#x=%.3f", 0x10 + idx * 4, v];
                        hits++;
                    }
                }
                emit(s);
            }
        }

        // 2. Active Weapon (ItemMgr slots + LLKBKJNHFAO + WeaponGunFeelProfileData)
        uint64_t itemMgr = off->playerItemMgrOffset ? FFProcReadU64(localP + off->playerItemMgrOffset) : 0;
        if (FFIsUserPtr(itemMgr)) {
            uint8_t useAlt = off->itemMgrUseAltFlagOffset ? FFProcReadU8(itemMgr + off->itemMgrUseAltFlagOffset) : 0;
            uint64_t mPtr = FFProcReadU64(itemMgr + (off->itemMgrMainItemOffset ?: 0xa0));
            uint64_t aPtr = FFProcReadU64(itemMgr + (off->itemMgrAltItemOffset ?: 0xa8));
            uint64_t s130 = FFProcReadU64(itemMgr + 0x130);
            uint64_t uiS = off->playerActiveUISightingWeaponOffset ? FFProcReadU64(localP + off->playerActiveUISightingWeaponOffset) : 0;
            emit([NSString stringWithFormat:@"[RAM-DUMP] ItemMgr=%#llx useAlt=%u(off=%#x) main(%#x)=%#llx(%@) alt(%#x)=%#llx(%@) s130=%#llx uiSight=%#llx",
                  itemMgr, (unsigned)useAlt, off->itemMgrUseAltFlagOffset,
                  off->itemMgrMainItemOffset ?: 0xa0, mPtr, FFReadObjClassName(mPtr, off),
                  off->itemMgrAltItemOffset ?: 0xa8, aPtr, FFReadObjClassName(aPtr, off), s130, uiS]);
        }
        uint64_t wpn = FFGetActiveWeaponPtr(procInfo, localP, off);
        if (FFIsUserPtr(wpn)) {
            emit([NSString stringWithFormat:
                  @"[RAM-DUMP] Weapon=%#llx(%@) f068=(%.4f,%.4f,%.4f,%.4f) f338=(%.4f,%.4f,%.4f,%.4f) f3d4=(%.4f,%.4f,%.4f,%.4f)",
                  wpn, FFReadObjClassName(wpn, off),
                  FFProcReadF32(wpn + 0x68), FFProcReadF32(wpn + 0x6c), FFProcReadF32(wpn + 0x70), FFProcReadF32(wpn + 0x78),
                  FFProcReadF32(wpn + 0x338), FFProcReadF32(wpn + 0x33c), FFProcReadF32(wpn + 0x340), FFProcReadF32(wpn + 0x344),
                  FFProcReadF32(wpn + 0x3d4), FFProcReadF32(wpn + 0x3d8), FFProcReadF32(wpn + 0x3e0), FFProcReadF32(wpn + 0x3e8)]);
            emit([NSString stringWithFormat:
                  @"[RAM-DUMP] Weapon2 f43c=(%.4f,%.4f,%.4f) f45c=%.4f f464=(%.4f,%.4f,%.4f) f490=(%.4f,%.4f,%.4f,%.4f) f744=(%.4f,%.4f,%.4f,%.4f)",
                  FFProcReadF32(wpn + 0x43c), FFProcReadF32(wpn + 0x440), FFProcReadF32(wpn + 0x444),
                  FFProcReadF32(wpn + 0x45c),
                  FFProcReadF32(wpn + 0x464), FFProcReadF32(wpn + 0x468), FFProcReadF32(wpn + 0x46c),
                  FFProcReadF32(wpn + 0x490), FFProcReadF32(wpn + 0x494), FFProcReadF32(wpn + 0x498), FFProcReadF32(wpn + 0x49c),
                  FFProcReadF32(wpn + 0x744), FFProcReadF32(wpn + 0x750), FFProcReadF32(wpn + 0x754), FFProcReadF32(wpn + 0x7cc)]);
            uint64_t gunFeel = off->weaponGunFeelOffset ? FFProcReadU64(wpn + off->weaponGunFeelOffset) : 0;
            if (FFIsUserPtr(gunFeel)) {
                float gf[64] = {0};
                if (FFProcMemRead(gunFeel + 0x10, gf, sizeof(gf))) {
                    NSMutableString *gs = [NSMutableString stringWithFormat:@"[RAM-DUMP] GunFeel=%#llx(%@)",
                                           gunFeel, FFReadObjClassName(gunFeel, off)];
                    for (int idx = 0; idx < 64; ++idx) {
                        if (isfinite(gf[idx]) && fabsf(gf[idx]) >= 0.0001f && fabsf(gf[idx]) <= 500.0f) {
                            [gs appendFormat:@" +%#x=%.3f", 0x10 + idx * 4, gf[idx]];
                        }
                    }
                    emit(gs);
                }
            }
        }

        // 3. GBLBPEIBBFE (+0x6f0), m_AimAssist (+0x6b8), EAimAssist (+0x6e0), LastAimInfo (+0xf18), Weapon MMEK (+0x80)
        uint64_t gblb = off->playerSightCameraRotOffset ? FFProcReadU64(localP + off->playerSightCameraRotOffset) : 0;
        uint64_t aimAsst = off->playerAimAssistOffset ? FFProcReadU64(localP + off->playerAimAssistOffset) : 0;
        uint64_t aimInf = off->playerLastAimInfoOffset ? FFProcReadU64(localP + off->playerLastAimInfoOffset) : 0;
        uint64_t aimTgt = off->playerLastAimTargetOffset ? FFProcReadU64(localP + off->playerLastAimTargetOffset) : 0;
        int32_t eAim = off->playerEAimAssistOffset ? FFProcReadS32(localP + off->playerEAimAssistOffset) : -1;
        uint64_t mmek = (FFIsUserPtr(wpn) && off->weaponMmekOffset) ? FFProcReadU64(wpn + off->weaponMmekOffset) : 0;
        emit([NSString stringWithFormat:@"[RAM-DUMP] GBLB=%#llx(%@) eAim=%d AimAssist=%#llx(%@) LastAimInfo=%#llx tgt=%#llx mmek=%#llx(%@)",
              gblb, FFReadObjClassName(gblb, off), eAim,
              aimAsst, FFReadObjClassName(aimAsst, off), aimInf, aimTgt,
              mmek, FFReadObjClassName(mmek, off)]);
    }

    // 4. Active CameraControllerBase -> SpringRecoil (NNBIBGIFEJP) & Shake (OJONAJONOAI)
    {
        FFProcMemFlushTLB();
        uint64_t camBase = FFResolveActiveCamBase(localP, chosenGame ?: (FFIsUserPtr(curMatchGame) ? curMatchGame : curGame), off);
        if (FFIsUserPtr(camBase)) {
            uint64_t springObj = off->camBaseSpringRecoilOffset ? FFProcReadU64(camBase + off->camBaseSpringRecoilOffset) : 0;
            uint64_t shakeObj  = off->camBaseShakeCtrlOffset ? FFProcReadU64(camBase + off->camBaseShakeCtrlOffset) : 0;
            emit([NSString stringWithFormat:@"[RAM-DUMP] CamBase=%#llx(%@) Spring=%#llx(%@) Shake=%#llx(%@)",
                  camBase, FFReadObjClassName(camBase, off),
                  springObj, FFReadObjClassName(springObj, off),
                  shakeObj, FFReadObjClassName(shakeObj, off)]);
            if (FFIsUserPtr(springObj)) {
                float sf[32] = {0};
                if (FFProcMemRead(springObj + 0x10, sf, sizeof(sf))) {
                    NSMutableString *ss = [NSMutableString stringWithString:@"[RAM-DUMP] SpringFloats:"];
                    for (int idx = 0; idx < 32; ++idx) {
                        if (isfinite(sf[idx]) && fabsf(sf[idx]) >= 0.0001f && fabsf(sf[idx]) <= 500.0f) {
                            [ss appendFormat:@" +%#x=%.3f", 0x10 + idx * 4, sf[idx]];
                        }
                    }
                    emit(ss);
                }
            }
            if (FFIsUserPtr(shakeObj)) {
                float kf[32] = {0};
                if (FFProcMemRead(shakeObj + 0x10, kf, sizeof(kf))) {
                    NSMutableString *ks = [NSMutableString stringWithString:@"[RAM-DUMP] ShakeFloats:"];
                    for (int idx = 0; idx < 32; ++idx) {
                        if (isfinite(kf[idx]) && fabsf(kf[idx]) >= 0.0001f && fabsf(kf[idx]) <= 500.0f) {
                            [ks appendFormat:@" +%#x=%.3f", 0x10 + idx * 4, kf[idx]];
                        }
                    }
                    emit(ks);
                }
            }
        }
    }

    static const struct { uint32_t off; const char *name; } kMatchFields[] = {
        {0x128, "DEPGPMJOCKH"},
        {0x130, "JNIFNOGBHIF"},
        {0x140, "OENAJLMFLND"},
        {0x148, "MIFJEJHFJHE"},
        {0x150, "OKGJOOPKCKB"},
        {0x158, "HLHCOMMNLML"},
        {0x160, "ALHEBBHGDNM"},
        {0x168, "CNDCNGBEJBA"},
        {0x170, "HGKKKJNBKPP"},
        {0x178, "OFBJJBAMGNM"},
        {0x580, "KLNKBNHIKGP"},
        {0x5e8, "FPGIDNPEIBE"},
        {0x5f0, "GMNDDGGPBEF"},
        {0x668, "LHBJOJHBKNJ"},
    };
    for (size_t i = 0; i < sizeof(kMatchFields)/sizeof(kMatchFields[0]); ++i) {
        FFDumpCollectionField(chosenMatch, kMatchFields[i].off, kMatchFields[i].name, off, emit);
    }
    // Also check any dynamically resolved dict/list offset not in kMatchFields
    for (uint32_t i = 0; i < off->matchPlayerDictCount; ++i) {
        uint32_t doff = off->matchPlayerDictOffsets[i];
        BOOL seen = NO;
        for (size_t j = 0; j < sizeof(kMatchFields)/sizeof(kMatchFields[0]); ++j) {
            if (kMatchFields[j].off == doff) { seen = YES; break; }
        }
        if (!seen) FFDumpCollectionField(chosenMatch, doff, "dynDict", off, emit);
    }
    for (uint32_t i = 0; i < off->matchPlayerListCount; ++i) {
        uint32_t loff = off->matchPlayerListOffsets[i];
        BOOL seen = NO;
        for (size_t j = 0; j < sizeof(kMatchFields)/sizeof(kMatchFields[0]); ++j) {
            if (kMatchFields[j].off == loff) { seen = YES; break; }
        }
        if (!seen) FFDumpCollectionField(chosenMatch, loff, "dynList", off, emit);
    }
}
