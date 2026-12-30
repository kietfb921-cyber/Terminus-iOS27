#import "ff_scene_reader.h"
#import "ff_proc_mem.h"
#import <math.h>
#import <string.h>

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

#pragma mark - Math Helpers

static inline FFVec3 FFV3Sub(FFVec3 a, FFVec3 b) {
    return (FFVec3){a.x - b.x, a.y - b.y, a.z - b.z};
}

static inline float FFV3Dist(FFVec3 a, FFVec3 b) {
    FFVec3 d = FFV3Sub(a, b);
    return sqrtf(d.x * d.x + d.y * d.y + d.z * d.z);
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

static inline FFVec3 FFRotateByQuatConj(FFVec4 q, FFVec3 v) {
    FFVec4 qc = {-q.x, -q.y, -q.z, q.w};
    return FFRotateByQuat(qc, v);
}

static inline FFQuat FFQuatNormalize(FFQuat q) {
    float n = sqrtf(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
    if (!isfinite(n) || n < 1e-6f) return (FFQuat){0.0f, 0.0f, 0.0f, 1.0f};
    float inv = 1.0f / n;
    return (FFQuat){q.x * inv, q.y * inv, q.z * inv, q.w * inv};
}

static inline float FFQuatAngleDeg(FFQuat a, FFQuat b) {
    float d = fabsf(a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w);
    if (d > 1.0f) d = 1.0f;
    return 2.0f * acosf(d) * (180.0f / (float)M_PI);
}

static inline FFQuat FFSlerpQuat(FFQuat a, FFQuat b, float t) {
    if (t <= 0.0f) return FFQuatNormalize(a);
    if (t >= 1.0f) return FFQuatNormalize(b);
    float dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
    if (dot < 0.0f) {
        b.x = -b.x; b.y = -b.y; b.z = -b.z; b.w = -b.w;
        dot = -dot;
    }
    if (dot > 0.9995f) {
        FFQuat r = {
            a.x + t * (b.x - a.x),
            a.y + t * (b.y - a.y),
            a.z + t * (b.z - a.z),
            a.w + t * (b.w - a.w)
        };
        return FFQuatNormalize(r);
    }
    float theta0 = acosf(dot);
    float theta = theta0 * t;
    float sinTheta0 = sinf(theta0);
    float sinTheta = sinf(theta);
    float s0 = cosf(theta) - dot * sinTheta / sinTheta0;
    float s1 = sinTheta / sinTheta0;
    return FFQuatNormalize((FFQuat){
        s0 * a.x + s1 * b.x,
        s0 * a.y + s1 * b.y,
        s0 * a.z + s1 * b.z,
        s0 * a.w + s1 * b.w
    });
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
    if (cw < 0.05f) return NO;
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

static BOOL FFIsUserPtr(uint64_t p) {
    return p >= 0x100000000ULL && p < 0x0000800000000000ULL && (p & 3ULL) == 0;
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

static BOOL FFIsKlassSubclassOf(uint64_t klass, uint64_t targetCls) {
    if (!FFIsUserPtr(klass) || !FFIsUserPtr(targetCls)) return NO;
    if (klass == targetCls) return YES;
    uint8_t kDepth = FFProcReadU8(klass + 0x130);
    uint8_t tDepth = FFProcReadU8(targetCls + 0x130);
    if (tDepth == 0 || kDepth < tDepth) return NO;
    uint64_t th = FFProcReadU64(klass + 0xc8);
    if (!FFIsUserPtr(th)) return NO;
    return FFProcReadU64(th + ((uint64_t)tDepth - 1ULL) * 8ULL) == targetCls;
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

static BOOL FFReadNativeTransformWorldPos(uint64_t nativeTf,
                                          const FFGameOffsets *off,
                                          FFVec3 *outPos) {
    if (!FFIsUserPtr(nativeTf)) return NO;

    uint64_t tfAccess = FFProcReadU64(nativeTf + off->transformDataOffset);
    int32_t index = FFProcReadS32(nativeTf + off->transformIndexOffset);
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
            break;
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

static BOOL FFReadTransformWorldPos(uint64_t objOrTransformPtr,
                                    const FFGameOffsets *off,
                                    FFVec3 *outPos) {
    if (!FFIsUserPtr(objOrTransformPtr)) return NO;

    static uint64_t sTransformKlass = 0;
    static uint64_t sNonTransformKlass = 0;

    uint64_t tfPtr = objOrTransformPtr;
    uint64_t klass = FFProcReadU64(tfPtr);
    if (!FFIsUserPtr(klass)) return NO;

    BOOL isTransform = NO;
    if (klass == sTransformKlass) {
        isTransform = YES;
    } else if (klass != sNonTransformKlass) {
        uint64_t namePtr = FFProcReadU64(klass + off->il2cppClassNameOffset);
        char cname[32] = {0};
        if (FFIsUserPtr(namePtr)) {
            FFProcMemRead(namePtr, cname, sizeof(cname) - 1);
        }
        if (strcmp(cname, "Transform") == 0) {
            sTransformKlass = klass;
            isTransform = YES;
        } else {
            sNonTransformKlass = klass;
        }
    }
    if (!isTransform) {
        // TransformNode wraps UnityEngine.Transform at +0x10
        tfPtr = FFProcReadU64(tfPtr + off->transformNodeTransformOffset);
        if (!FFIsUserPtr(tfPtr)) return NO;
    }

    // UnityEngine.Transform->m_CachedPtr (+0x10) -> C++ Unity::Transform
    uint64_t nativeTf = FFProcReadU64(tfPtr + 0x10);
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
    uint64_t klass = FFProcReadU64(objPtr);
    if (!FFIsUserPtr(klass)) return NO;

    static pid_t sCachedPID = -1;
    static uint64_t sPlayerRootKlass = 0;
    static uint64_t sPlayerKlasses[24] = {0};
    static uint64_t sBadKlasses[64] = {0};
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
    for (int i = 0; i < 64; ++i) {
        if (sBadKlasses[i] == klass) return NO;
    }

    uint64_t namePtr = FFProcReadU64(klass + off->il2cppClassNameOffset);
    char cname[48] = {0};
    if (FFIsUserPtr(namePtr)) {
        FFProcMemRead(namePtr, cname, sizeof(cname) - 1);
    }

    if (cname[0] && strstr(cname, "Watching") != NULL) {
        sBadKlasses[sBadNext & 63] = klass;
        sBadNext++;
        return NO;
    }

    BOOL matched = NO;
    if (FFIsUserPtr(sPlayerRootKlass)) {
        // Pure RAM IL2CPP typeHierarchy pointer check — never fails when global-metadata string pages are paged out!
        matched = FFIsKlassSubclassOf(klass, sPlayerRootKlass);
    } else if (cname[0]) {
        if (strstr(cname, "Player") != NULL || strcmp(cname, "AFJJDJHACFN") == 0) {
            uint8_t depth = FFProcReadU8(klass + 0x130);
            uint64_t th = (depth > 0 && depth <= 16) ? FFProcReadU64(klass + 0xc8) : 0;
            if (FFIsUserPtr(th)) {
                for (uint8_t d = 0; d < depth; ++d) {
                    uint64_t anc = FFProcReadU64(th + (uint64_t)d * 8ULL);
                    if (!FFIsUserPtr(anc)) break;
                    uint64_t apName = FFProcReadU64(anc + off->il2cppClassNameOffset);
                    uint64_t apNs = FFProcReadU64(anc + off->il2cppClassNameOffset + 8);
                    char anm[24] = {0}, ans[24] = {0};
                    if (FFIsUserPtr(apName)) FFProcMemRead(apName, anm, sizeof(anm) - 1);
                    if (FFIsUserPtr(apNs)) FFProcMemRead(apNs, ans, sizeof(ans) - 1);
                    if (strcmp(anm, "Player") == 0 && strcmp(ans, "COW.GamePlay") == 0) {
                        sPlayerRootKlass = anc;
                        matched = YES;
                        break;
                    }
                }
            } else if (strcmp(cname, "Player") == 0 || strcmp(cname, "PlayerSocial") == 0 ||
                       strcmp(cname, "PlayerNetwork") == 0 || strcmp(cname, "Player_TrainingHumanTarget") == 0) {
                matched = YES;
            }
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

    // Only cache negative result when we had authoritative type info (never blacklist on paged-out name read)
    if (FFIsUserPtr(sPlayerRootKlass) || cname[0] != 0) {
        sBadKlasses[sBadNext & 63] = klass;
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
    for (int32_t i = 0; i < count && *ioCount < maxOut; ++i) {
        uint64_t entryAddr = entries + 0x20 + (uint64_t)i * (uint64_t)stride;
        int32_t hashCode = FFProcReadS32(entryAddr);
        if (hashCode < 0) continue;
        uint64_t val = FFProcReadU64(entryAddr + voff);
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
    // Auto-fallback between 24B/16B-val and 40B/32B-val layouts if a dynamic dict key shifted layout
    if (added == 0 && stride == 24 && count <= 256) {
        for (int32_t i = 0; i < count && *ioCount < maxOut; ++i) {
            uint64_t entryAddr = entries + 0x20 + (uint64_t)i * 40ULL;
            int32_t hashCode = FFProcReadS32(entryAddr);
            if (hashCode < 0) continue;
            uint64_t val = FFProcReadU64(entryAddr + 0x20);
            if (!FFIsPlayerObject(val, playerRootCls, gamePID, off)) continue;
            BOOL dup = NO;
            for (int j = 0; j < *ioCount; ++j) {
                if (outArr[j] == val) { dup = YES; break; }
            }
            if (!dup) outArr[(*ioCount)++] = val;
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

static BOOL gFOVModified = NO;
static float gOriginalFOV = 60.0f;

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
            FFProcMemWrite(followCam + off->followCamFOVOffset, &fovDelta, sizeof(fovDelta));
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
        FFProcMemWrite(fovLerp + 0x10, &lerpState, sizeof(lerpState));
    } else {
        uint8_t active = 1;
        float speed = 1.0f;
        if (off->fovLerpCurOffset) FFProcMemWrite(fovLerp + off->fovLerpCurOffset, &targetFOV, sizeof(targetFOV));
        if (off->fovLerpDestOffset) FFProcMemWrite(fovLerp + off->fovLerpDestOffset, &targetFOV, sizeof(targetFOV));
        if (off->fovLerpSpeedOffset) FFProcMemWrite(fovLerp + off->fovLerpSpeedOffset, &speed, sizeof(speed));
        if (off->fovLerpActiveOffset) FFProcMemWrite(fovLerp + off->fovLerpActiveOffset, &active, sizeof(active));
    }
    if (off->followCamNeedUpdateOffset) {
        uint8_t needUpd = 1;
        FFProcMemWrite(followCam + off->followCamNeedUpdateOffset, &needUpd, sizeof(needUpd));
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

static BOOL FFIsMatchGameObject(uint64_t g, uint64_t matchGameCls, const FFGameOffsets *off) {
    if (!FFIsUserPtr(g)) return NO;
    if (FFIsUserPtr(matchGameCls)) {
        return FFIsKlassSubclassOf(FFProcReadU64(g), matchGameCls);
    }
    NSString *cn = FFReadObjClassName(g, off);
    if ([cn containsString:@"FrontEndGame"] || [cn containsString:@"HotupdaterGame"]) return NO;
    return [cn containsString:@"MatchGame"] || [cn containsString:@"GamePlay."];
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

    static uint64_t sIceWallKlass = 0;
    static uint64_t sNonIceKlasses[32] = {0};
    static int sNonIceNext = 0;

    int found = 0;
    for (int32_t i = 0; i < count && found < maxWalls; ++i) {
        uint64_t entryAddr = entries + 0x20 + (uint64_t)i * 24ULL;
        int32_t hash = FFProcReadS32(entryAddr);
        if (hash < 0) continue;
        uint64_t entity = FFProcReadU64(entryAddr + 0x10);
        if (!FFIsUserPtr(entity)) continue;

        uint64_t klass = FFProcReadU64(entity);
        if (!FFIsUserPtr(klass)) continue;

        BOOL isIce = (klass == sIceWallKlass);
        if (!isIce) {
            BOOL knownNotIce = NO;
            for (int k = 0; k < 32; ++k) {
                if (sNonIceKlasses[k] == klass) { knownNotIce = YES; break; }
            }
            if (knownNotIce) continue;

            uint64_t namePtr = FFProcReadU64(klass + off->il2cppClassNameOffset);
            char cname[32] = {0};
            if (!FFIsUserPtr(namePtr) || !FFProcMemRead(namePtr, cname, sizeof(cname) - 1)) continue;
            if (strstr(cname, "IceWall") != NULL) {
                sIceWallKlass = klass;
                isIce = YES;
            } else {
                sNonIceKlasses[sNonIceNext & 31] = klass;
                sNonIceNext++;
            }
        }
        if (!isIce) continue;

        uint64_t lvlWall = FFProcReadU64(entity + off->iceWallLevelIceWallOffset);
        if (!FFIsUserPtr(lvlWall)) continue;

        FFVec3 pos = {0};
        FFVec4 rot = {0, 0, 0, 1};
        if (FFProcMemRead(lvlWall + off->levelIceWallPosOffset, &pos, sizeof(pos)) &&
            FFProcMemRead(lvlWall + off->levelIceWallRotOffset, &rot, sizeof(rot)) &&
            isfinite(pos.x) && isfinite(pos.y) && isfinite(pos.z)) {
            // Standard Free Fire gloo wall collider bounds (~3.4m wide x 2.2m tall x 0.45m thick)
            outWalls[found].center = (FFVec3){pos.x, pos.y + 1.0f, pos.z};
            outWalls[found].rot = rot;
            outWalls[found].halfExtents = (FFVec3){1.75f, 1.15f, 0.30f};
            found++;
        }
    }
    return found;
}

static FFQuat FFLookRotationQuat(FFVec3 forward) {
    float fLen = sqrtf(forward.x * forward.x + forward.y * forward.y + forward.z * forward.z);
    if (fLen < 1e-5f) return (FFQuat){0, 0, 0, 1};
    FFVec3 z = {forward.x / fLen, forward.y / fLen, forward.z / fLen};
    // Unity left-handed: right = normalize(cross(up(0,1,0), z))
    FFVec3 x = {z.z, 0.0f, -z.x};
    float xLen = sqrtf(x.x * x.x + x.z * x.z);
    if (xLen < 1e-5f) {
        x = (FFVec3){1.0f, 0.0f, 0.0f};
    } else {
        x.x /= xLen; x.z /= xLen;
    }
    // up = cross(z, x)
    FFVec3 y = {
        z.y * x.z - z.z * x.y,
        z.z * x.x - z.x * x.z,
        z.x * x.y - z.y * x.x
    };
    float m00 = x.x, m01 = y.x, m02 = z.x;
    float m10 = x.y, m11 = y.y, m12 = z.y;
    float m20 = x.z, m21 = y.z, m22 = z.z;
    float trace = m00 + m11 + m22;
    FFQuat q;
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
    float qn = sqrtf(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
    if (qn > 1e-5f) { q.x /= qn; q.y /= qn; q.z /= qn; q.w /= qn; }
    return q;
}

static NSString *FFReadCachedPlayerNick(uint64_t playerPtr, pid_t gamePID, const FFGameOffsets *off) {
    typedef struct {
        uint64_t ptr;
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
    for (int i = 0; i < 96; ++i) {
        if (sNickCache[i].ptr == playerPtr) {
            return sNickCache[i].hasName ? [NSString stringWithUTF8String:sNickCache[i].name] : nil;
        }
    }
    NSString *nick = FFProcReadIL2CPPString(FFProcReadU64(playerPtr + off->playerNickNameOffset), 32);
    FFNickCacheEntry *slot = &sNickCache[sNickNext % 96];
    sNickNext++;
    slot->ptr = playerPtr;
    if (nick.length > 0) {
        strlcpy(slot->name, nick.UTF8String ?: "", sizeof(slot->name));
        slot->hasName = YES;
    } else {
        slot->name[0] = '\0';
        slot->hasName = NO;
    }
    return nick;
}

static BOOL FFWriteAimQuatIfValid(uint64_t addr, FFQuat q) {
    if (!FFIsUserPtr(addr)) return NO;
    FFQuat cur = {0};
    if (!FFProcMemRead(addr, &cur, sizeof(cur))) return NO;
    float normSq = cur.x * cur.x + cur.y * cur.y + cur.z * cur.z + cur.w * cur.w;
    if (!isfinite(normSq) || normSq < 0.70f || normSq > 1.30f) return NO;
    return FFProcMemWrite(addr, &q, sizeof(q));
}

/// Checks Unity native Renderer visibility flags (`m_Visible` + `m_SceneHandle != -1`)
/// via `Player->AvatarManager (+0x7c0)`. Fails open (`YES`) if no valid Renderer list is bound.
static BOOL FFCheckPlayerAvatarVisible(uint64_t playerPtr, const FFGameOffsets *off) {
    if (!FFIsUserPtr(playerPtr) || !off || !off->playerAvatarManagerOffset) return YES;
    uint64_t avatarMgr = FFProcReadU64(playerPtr + off->playerAvatarManagerOffset);
    if (!FFIsUserPtr(avatarMgr)) return YES;

    if (off->avatarMgrVisibleOffset && FFProcReadU8(avatarMgr + off->avatarMgrVisibleOffset) == 0) {
        return NO;
    }
    if (!off->avatarMgrRendererDictOffset || !off->rendererVisibleByteOffset || !off->rendererSceneHandleOffset) {
        return YES;
    }
    uint64_t renDict = FFProcReadU64(avatarMgr + off->avatarMgrRendererDictOffset);
    if (!FFIsUserPtr(renDict)) return YES;

    uint64_t entries = FFProcReadU64(renDict + 0x18);
    int32_t count = FFProcReadS32(renDict + 0x20);
    if (!FFIsUserPtr(entries) || count <= 0 || count > 64) return YES;
    uint32_t arrLen = FFProcReadU32(entries + 0x18);
    if ((uint32_t)count > arrLen) count = (int32_t)arrLen;
    if (count > 24) count = 24;

    uint8_t entryBuf[24 * 24] = {0};
    if (!FFProcMemRead(entries + 0x20, entryBuf, (size_t)count * 24ULL)) return YES;

    uint32_t minOff = (off->rendererVisibleByteOffset < off->rendererSceneHandleOffset)
        ? off->rendererVisibleByteOffset : off->rendererSceneHandleOffset;
    uint32_t maxEnd = (off->rendererVisibleByteOffset + 1U > off->rendererSceneHandleOffset + 4U)
        ? (off->rendererVisibleByteOffset + 1U) : (off->rendererSceneHandleOffset + 4U);
    uint32_t span = maxEnd - minOff;
    if (span == 0 || span > 128) return YES;

    int validRenderers = 0;
    for (int32_t i = 0; i < count; ++i) {
        int32_t hashCode = *(int32_t *)(entryBuf + (size_t)i * 24ULL);
        if (hashCode < 0) continue;
        uint64_t slotObj = *(uint64_t *)(entryBuf + (size_t)i * 24ULL + 0x10);
        if (!FFIsUserPtr(slotObj)) continue;
        uint64_t renObj = FFProcReadU64(slotObj + 0x10);
        if (!FFIsUserPtr(renObj)) continue;
        uint64_t nativeRen = FFProcReadU64(renObj + 0x10);
        if (!FFIsUserPtr(nativeRen)) continue;

        uint8_t rbuf[128] = {0};
        if (!FFProcMemRead(nativeRen + minOff, rbuf, span)) continue;
        int32_t sceneHandle = *(int32_t *)(rbuf + (off->rendererSceneHandleOffset - minOff));
        if (sceneHandle < -1 || sceneHandle > 2000000) continue;

        validRenderers++;
        uint8_t visByte = rbuf[off->rendererVisibleByteOffset - minOff];
        uint8_t visMask = off->rendererVisibleBitMask ? off->rendererVisibleBitMask : 0x10;
        if ((visByte & visMask) != 0 && sceneHandle != -1) {
            return YES;
        }
    }
    return (validRenderers == 0);
}

static void FFReadLocalPlayerAimTriggers(uint64_t localPlayer,
                                         const FFGameOffsets *off,
                                         BOOL *outFiring,
                                         BOOL *outSighting) {
    static float sLastFireBtnTime = 0.0f;
    static CFAbsoluteTime sFireActiveUntil = 0.0;
    BOOL isFiring = NO;
    BOOL isSighting = NO;

    if (FFIsUserPtr(localPlayer)) {
        if (off->playerIsFiringOffset) {
            uint8_t fBuf[4] = {0};
            if (FFProcMemRead(localPlayer + off->playerIsFiringOffset, fBuf, sizeof(fBuf))) {
                if (fBuf[0] != 0 || fBuf[2] != 0) isFiring = YES;
            }
        }
        if (off->playerLastFireTimeOffset) {
            float curFireT = FFProcReadF32(localPlayer + off->playerLastFireTimeOffset);
            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            if (isfinite(curFireT) && curFireT > 0.01f && fabsf(curFireT - sLastFireBtnTime) > 0.001f) {
                sLastFireBtnTime = curFireT;
                sFireActiveUntil = now + 0.28;
            }
            if (now < sFireActiveUntil) isFiring = YES;
        }
        uint64_t localPriPool = FFProcReadU64(localPlayer + off->playerPRIDataPoolOffset);
        if (FFIsUserPtr(localPriPool)) {
            int32_t sightVal = 0;
            // Player::get_IsSighting reads PRIData key 12 (0xc); get_IsFiringFromPRI reads key 21 == 2.
            if (FFReadPRIDataInt32(localPriPool, 12, off, &sightVal) && sightVal != 0) {
                isSighting = YES;
            }
            int32_t firePriVal = 0;
            if (!isFiring && FFReadPRIDataInt32(localPriPool, 21, off, &firePriVal) && firePriVal == 2) {
                isFiring = YES;
            }
        }
    }
    if (outFiring) *outFiring = isFiring;
    if (outSighting) *outSighting = isSighting;
}

/// Writes the live aim rotation to `Player` (+0x68c AimRotation, +0x6a8 AuxAimRotation),
/// `FollowCamera` (+0x150), and the High-FPS aim lerp triple (+0x1c84/+0x1c94/+0x1ca4 + +0x1d0d)
/// so smooth aim lock works on both 60Hz and 90/120Hz devices.
static BOOL FFWriteAimRotation(uint64_t localPlayer,
                               uint64_t followCam,
                               const FFGameOffsets *off,
                               FFQuat nextQ) {
    if (!FFIsUserPtr(localPlayer) || !off) return NO;
    BOOL ok = NO;

    // 1. Primary live AimRotation (+0x68c) & AuxAimRotation (+0x6a8) used on 60Hz devices
    if (off->playerAimRotationOffset) {
        ok |= FFWriteAimQuatIfValid(localPlayer + off->playerAimRotationOffset, nextQ);
    }
    if (off->playerAuxAimRotOffset) {
        ok |= FFWriteAimQuatIfValid(localPlayer + off->playerAuxAimRotOffset, nextQ);
    }

    // 2. FollowCamera rotation (+0x150) so camera view tracks smoothly in lockstep
    if (FFIsUserPtr(followCam) && off->followCamRotationOffset) {
        FFWriteAimQuatIfValid(followCam + off->followCamRotationOffset, nextQ);
    }

    // 3. High-FPS aim lerp buffer (+0x1c84/+0x1c94/+0x1ca4 + flag +0x1d0d)
    uint32_t prevOff = off->playerPrevAimRotOffset;
    uint32_t curOff = off->playerCurrentAimRotOffset;
    uint32_t dstOff = off->playerTargetAimRotOffset;
    if (curOff) {
        FFQuat existing = {0};
        if (FFProcMemRead(localPlayer + curOff, &existing, sizeof(existing))) {
            float normSq = existing.x * existing.x + existing.y * existing.y +
                           existing.z * existing.z + existing.w * existing.w;
            if (isfinite(normSq) && normSq >= 0.70f && normSq <= 1.30f) {
                BOOL tripleOK = NO;
                if (prevOff && dstOff && curOff == prevOff + 16U && dstOff == curOff + 16U) {
                    FFQuat triple[3] = {nextQ, nextQ, nextQ};
                    tripleOK = FFProcMemWrite(localPlayer + prevOff, triple, sizeof(triple));
                } else {
                    if (prevOff) tripleOK |= FFWriteAimQuatIfValid(localPlayer + prevOff, nextQ);
                    tripleOK |= FFWriteAimQuatIfValid(localPlayer + curOff, nextQ);
                    if (dstOff) tripleOK |= FFWriteAimQuatIfValid(localPlayer + dstOff, nextQ);
                }
                if (tripleOK && off->playerAimLerpFlagOffset &&
                    FFProcReadU8(localPlayer + off->playerAimLerpFlagOffset) == 0) {
                    uint8_t one = 1;
                    FFProcMemWrite(localPlayer + off->playerAimLerpFlagOffset, &one, sizeof(one));
                }
                ok |= tripleOK;
            }
        }
    }
    return ok;
}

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

    outScene->attached = YES;
    outScene->gamePID = procInfo->pid;

    // 1. Read GameFacade static_fields -> CurrentMatchGame (+0x8) or CurrentGame (+0x0, only if MatchGame subclass)
    uint64_t facadeClass = FFProcReadU64(procInfo->unityFrameworkBase + off->gameFacadeTypeInfoRVA);
    if (!FFIsUserPtr(facadeClass)) {
        FFProcMemFlushTLB();
        facadeClass = FFProcReadU64(procInfo->unityFrameworkBase + off->gameFacadeTypeInfoRVA);
    }
    if (!FFIsUserPtr(facadeClass)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "facade=0(%llx)", facadeClass);
        return NO;
    }
    uint64_t staticFields = FFProcReadU64(facadeClass + off->il2cppClassStaticFieldsOffset);
    if (!FFIsUserPtr(staticFields)) {
        FFProcMemFlushTLB();
        facadeClass = FFProcReadU64(procInfo->unityFrameworkBase + off->gameFacadeTypeInfoRVA);
        staticFields = FFIsUserPtr(facadeClass) ? FFProcReadU64(facadeClass + off->il2cppClassStaticFieldsOffset) : 0;
    }
    if (!FFIsUserPtr(staticFields)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "sf=0(%llx)", staticFields);
        return NO;
    }
    uint64_t matchGameCls = off->matchGameTypeInfoRVA
        ? FFProcReadU64(procInfo->unityFrameworkBase + off->matchGameTypeInfoRVA) : 0;
    uint64_t curMatchGame = FFProcReadU64(staticFields + off->gameFacadeCurrentMatchGameOffset);
    uint64_t curGame = FFProcReadU64(staticFields);

    uint64_t matchGame = 0;
    uint64_t matchObj = 0;
    if (FFIsMatchGameObject(curMatchGame, matchGameCls, off)) {
        matchGame = curMatchGame;
        matchObj = FFProcReadU64(matchGame + off->matchGameMatchOffset);
    }
    if (!FFIsUserPtr(matchObj) && FFIsMatchGameObject(curGame, matchGameCls, off)) {
        matchGame = curGame;
        matchObj = FFProcReadU64(matchGame + off->matchGameMatchOffset);
    }
    if (!FFIsUserPtr(matchGame) || !FFIsUserPtr(matchObj)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason),
                 FFIsUserPtr(matchGame) ? "match=0" : "mg=0");
        return NO;
    }

    outScene->inMatch = YES;

    // 2. Read Active Camera matrices & handle Wide-Cam FOV slider cleanly
    uint64_t localPlayer = FFProcReadU64(matchObj + off->matchLocalPlayerOffset);
    uint64_t followCam = 0;
    if (FFIsUserPtr(localPlayer) && off->playerFollowCamOffset) {
        followCam = FFProcReadU64(localPlayer + off->playerFollowCamOffset);
    }
    if (!FFIsUserPtr(followCam) && off->camControllerFollowCamOffset) {
        uint64_t camCtrl = FFProcReadU64(matchGame + off->matchGameCamControllerOffset);
        if (FFIsUserPtr(camCtrl)) {
            uint64_t cand = FFProcReadU64(camCtrl + off->camControllerFollowCamOffset);
            if (FFIsUserPtr(cand)) {
                uint64_t fk = FFProcReadU64(cand);
                uint64_t fkn = FFIsUserPtr(fk) ? FFProcReadU64(fk + off->il2cppClassNameOffset) : 0;
                char fname[32] = {0};
                if (FFIsUserPtr(fkn) && FFProcMemRead(fkn, fname, sizeof(fname) - 1) &&
                    strstr(fname, "FollowCamera") != NULL) {
                    followCam = cand;
                }
            }
        }
    }

    uint64_t nativeCam = FFFindActiveNativeCamera(procInfo, off, matchGame, curGame);
    if (!FFIsUserPtr(nativeCam)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "nocam");
        return YES;
    }

    BOOL isFiring = NO;
    BOOL isSighting = NO;
    if (FFIsUserPtr(localPlayer)) {
        FFReadLocalPlayerAimTriggers(localPlayer, off, &isFiring, &isSighting);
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
    if (!FFProcMemRead(nativeCam + off->cameraWorldToCamOffset, &worldToCam, sizeof(worldToCam)) ||
        !FFProcMemRead(nativeCam + off->cameraProjectionOffset, &projMat, sizeof(projMat))) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "nomat");
        return YES;
    }
    FFMat4 viewProj = FFMat4Mul(&projMat, &worldToCam);

    // Derive camera world position from inverse of WorldToCamera rotation*translation (-R^T * t)
    FFVec3 camPos = {
        -(worldToCam.m[0] * worldToCam.m[12] + worldToCam.m[1] * worldToCam.m[13] + worldToCam.m[2] * worldToCam.m[14]),
        -(worldToCam.m[4] * worldToCam.m[12] + worldToCam.m[5] * worldToCam.m[13] + worldToCam.m[6] * worldToCam.m[14]),
        -(worldToCam.m[8] * worldToCam.m[12] + worldToCam.m[9] * worldToCam.m[13] + worldToCam.m[10] * worldToCam.m[14]),
    };
    outScene->cameraPos = camPos;

    // 3. Collect all Player instances across Match, MatchGame.m_ReplicationEntitis & BaseGame.sAllEntities
    uint64_t playerRootCls = off->playerTypeInfoRVA
        ? FFProcReadU64(procInfo->unityFrameworkBase + off->playerTypeInfoRVA) : 0;
    uint64_t rawPlayers[FF_MAX_PLAYERS] = {0};
    int rawCount = 0;
    for (uint32_t i = 0; i < off->matchPlayerDictCount; ++i) {
        uint64_t dictObj = FFProcReadU64(matchObj + off->matchPlayerDictOffsets[i]);
        FFCollectPlayersFromDict(dictObj,
                                 off->matchPlayerDictEntryStrides[i],
                                 off->matchPlayerDictValueOffsets[i],
                                 256,
                                 playerRootCls, procInfo->pid, off,
                                 rawPlayers, &rawCount, FF_MAX_PLAYERS);
    }
    for (uint32_t i = 0; i < off->matchPlayerListCount; ++i) {
        uint64_t listObj = FFProcReadU64(matchObj + off->matchPlayerListOffsets[i]);
        FFCollectPlayersFromList(listObj, playerRootCls, procInfo->pid, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);
    }
    FFCollectPlayersFromHashSet(FFProcReadU64(matchObj + 0x668), playerRootCls, procInfo->pid, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);

    uint64_t repEntDict = FFProcReadU64(matchGame + off->matchGameReplicationEntitiesOffset);
    FFCollectPlayersFromDict(repEntDict, 0x18, 0x10, 4096, playerRootCls, procInfo->pid, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);

    if (off->baseGameTypeInfoRVA) {
        uint64_t bgCls = FFProcReadU64(procInfo->unityFrameworkBase + off->baseGameTypeInfoRVA);
        uint64_t bgSF = FFIsUserPtr(bgCls) ? FFProcReadU64(bgCls + off->il2cppClassStaticFieldsOffset) : 0;
        uint64_t sAllEnts = FFIsUserPtr(bgSF) ? FFProcReadU64(bgSF + 8) : 0;
        FFCollectPlayersFromDict(sAllEnts, 0x18, 0x10, 4096, playerRootCls, procInfo->pid, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);
    }

    if (!FFIsUserPtr(localPlayer) && off->playerIsLocalFlagOffset) {
        for (int i = 0; i < rawCount; ++i) {
            if (FFIsUserPtr(rawPlayers[i]) && FFProcReadU8(rawPlayers[i] + off->playerIsLocalFlagOffset)) {
                localPlayer = rawPlayers[i];
                break;
            }
        }
    }
    int32_t localTeam = FFIsUserPtr(localPlayer) ? FFProcReadS32(localPlayer + off->playerTeamIndexOffset) : -1;
    int32_t localFaction = -1;
    if (FFIsUserPtr(localPlayer)) {
        uint64_t localPriPool = FFProcReadU64(localPlayer + off->playerPRIDataPoolOffset);
        int32_t lf = 0;
        // Player::get_FactionId() reads PRIData key 0x22 (34) — exact key compared by GameFacade::IsTeammate.
        if (FFIsUserPtr(localPriPool) && FFReadPRIDataInt32(localPriPool, 0x22, off, &lf) && lf >= 1) {
            localFaction = lf;
        }
    }
    uint64_t localPlayerKlass = FFIsUserPtr(localPlayer) ? FFProcReadU64(localPlayer) : 0;
    float espMaxDist = (settings && settings->espMaxDistance >= 50.0f && settings->espMaxDistance <= 500.0f)
        ? settings->espMaxDistance : 300.0f;
    outScene->rawPlayerCount = rawCount;

    // 4. Collect active Gloo Walls (IceWalls) for both Skeleton occlusion & Aimbot wall filtering
    FFIceWallOBB iceWalls[FF_MAX_ICEWALLS];
    int iceWallCount = 0;
    if (settings && (settings->showSkeleton || settings->aimEnabled)) {
        iceWallCount = FFCollectIceWalls(matchGame, off, iceWalls, FF_MAX_ICEWALLS);
    }

    // Match the exact ray origin used by Player::UpdateAiming (`MainCameraTransform.position`)
    FFVec3 rayOrigin = camPos;
    if (FFIsUserPtr(localPlayer) && off->playerMainCamTransformOffset) {
        FFVec3 mainCamPos = {0};
        uint64_t mainCamTf = FFProcReadU64(localPlayer + off->playerMainCamTransformOffset);
        if (FFReadTransformWorldPos(mainCamTf, off, &mainCamPos) && FFV3Dist(mainCamPos, camPos) < 2.5f) {
            rayOrigin = mainCamPos;
        }
    }

    // 5. Build each enemy snapshot (count ALL alive enemies even behind camera + pick best visible aim target inside FOV)
    static pid_t sAimLockPID = -1;
    static uint64_t sLockedTargetPtr = 0;
    if (sAimLockPID != procInfo->pid || !settings || !settings->aimEnabled) {
        sAimLockPID = procInfo->pid;
        sLockedTargetPtr = 0;
    }

    int outCount = 0;
    int totalEnemies = 0;
    BOOL hasAimCandidate = NO;
    float baseFovRadius = (settings && settings->aimFovRadius >= 40.0f) ? settings->aimFovRadius : 110.0f;
    float bestAimScore = 1e9f;
    uint64_t bestAimPlayer = 0;
    FFVec3 bestAimWorld = {0};
    CGPoint screenCenter = CGPointMake(screenPts.width * 0.5, screenPts.height * 0.5);
    int32_t aimBoneMode = settings ? settings->aimBone : 0;

    for (int i = 0; i < rawCount; ++i) {
        uint64_t p = rawPlayers[i];
        if (!FFIsUserPtr(p) || p == localPlayer) continue;
        if (off->playerIsLocalFlagOffset && FFProcReadU8(p + off->playerIsLocalFlagOffset)) continue;

        uint8_t isDead = FFProcReadU8(p + off->attackableIsDeadOffset);
        if (isDead) continue;

        uint64_t priPool = FFProcReadU64(p + off->playerPRIDataPoolOffset);

        // Filter teammates via PRIData key 0x22 (get_FactionId) + TeamIndex fallback
        int32_t pFaction = -1;
        BOOL hasPFaction = (FFIsUserPtr(priPool) && FFReadPRIDataInt32(priPool, 0x22, off, &pFaction));
        int32_t team = FFProcReadS32(p + off->playerTeamIndexOffset);
        BOOL sameTeam = (localFaction >= 1 && hasPFaction && pFaction == localFaction) ||
                        (localTeam > 0 && team == localTeam);
        if (sameTeam) continue;

        // Filter knocked / downed enemies via PRIData key 0x109 (get_IsKnockDownFromPRI) + IsKnockedDownBleed (+0x13c8)
        int32_t knockVal = 0;
        if (FFIsUserPtr(priPool) && FFReadPRIDataInt32(priPool, 0x109, off, &knockVal) && knockVal != 0) {
            continue;
        }
        if (FFProcReadU8(p + 0x13c8) != 0) continue;

        NSString *nick = FFReadCachedPlayerNick(p, procInfo->pid, off);
        uint64_t pKlass = FFProcReadU64(p);
        BOOL isBot = NO;
        if (FFIsUserPtr(localPlayerKlass) && FFIsUserPtr(pKlass) && pKlass != localPlayerKlass) {
            isBot = YES;
        } else if (nick.length == 0) {
            isBot = YES;
        }

        int32_t curHP = 200, maxHP = 200;
        if (FFReadPRIDataInt32(priPool, 0, off, &curHP)) {
            if (curHP <= 0) continue;
            if (!FFReadPRIDataInt32(priPool, 1, off, &maxHP) || maxHP <= 0) maxHP = 200;
            if (curHP > maxHP && maxHP < 500) maxHP = curHP;
        }

        // Read root & head world positions (with Component->GameObject->Transform fallback)
        FFVec3 rootWorld = {0}, headWorld = {0};
        BOOL hasRoot = FFReadTransformWorldPos(FFProcReadU64(p + off->boneOffsets[FFBoneRoot]), off, &rootWorld);
        BOOL hasHead = FFReadTransformWorldPos(FFProcReadU64(p + off->boneOffsets[FFBoneHead]), off, &headWorld);
        if (!hasRoot && !hasHead) {
            hasRoot = FFReadComponentWorldPos(p, off, &rootWorld);
        }
        if (!hasRoot && !hasHead) continue;
        if (!hasRoot) rootWorld = (FFVec3){headWorld.x, headWorld.y - 1.65f, headWorld.z};
        if (!hasHead) headWorld = (FFVec3){rootWorld.x, rootWorld.y + 1.65f, rootWorld.z};

        float dist = FFV3Dist(camPos, rootWorld);
        if (dist > espMaxDist) continue;

        BOOL showInESP = (!isBot || (settings && settings->showBots));
        // Count every valid alive enemy within ESP distance
        if (showInESP) totalEnemies++;

        // Engine visibility flag (`BitArrayBoolean::get`: mode==1 ? mask!=0 : mask==0xffffffff)
        BOOL engineVisible = YES;
        uint64_t visObj = FFProcReadU64(p + off->playerIsVisibleFlagOffset);
        if (FFIsUserPtr(visObj)) {
            uint32_t visMask = FFProcReadU32(visObj + 0x10);
            uint32_t visMode = FFProcReadU32(visObj + 0x18);
            engineVisible = (visMode == 1) ? (visMask != 0) : (visMask == 0xffffffffU);
        }
        BOOL avatarVisible = FFCheckPlayerAvatarVisible(p, off);
        BOOL playerVisible = (engineVisible && avatarVisible);

        // Evaluate Aimbot target bone inside FOV circle (0=Head, 1=Neck, 2=Belly/Spine)
        // Skip targets occluded by walls (native Renderer/engine visibility) or Gloo Walls (IceWall OBBs),
        // and respect `aimIgnoreBots` when toggled ON.
        if (settings && settings->aimEnabled && playerVisible && !(settings->aimIgnoreBots && isBot)) {
            FFVec3 aimPos = headWorld;
            if (aimBoneMode == 1) {
                FFVec3 neckPos = {0};
                if (FFReadTransformWorldPos(FFProcReadU64(p + off->boneOffsets[FFBoneNeck]), off, &neckPos)) {
                    aimPos = neckPos;
                } else {
                    aimPos = (FFVec3){headWorld.x, headWorld.y - 0.16f, headWorld.z};
                }
            } else if (aimBoneMode == 2) {
                FFVec3 bellyPos = {0};
                if (FFReadTransformWorldPos(FFProcReadU64(p + off->boneOffsets[FFBoneSpine]), off, &bellyPos)) {
                    aimPos = bellyPos;
                } else {
                    aimPos = (FFVec3){rootWorld.x, rootWorld.y + 1.05f, rootWorld.z};
                }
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
                float maxAllowed = (p == sLockedTargetPtr) ? (baseFovRadius * 1.15f) : baseFovRadius;
                if (d2d <= maxAllowed) {
                    float score = (p == sLockedTargetPtr) ? (d2d * 0.72f) : d2d;
                    if (score < bestAimScore) {
                        bestAimScore = score;
                        bestAimWorld = aimPos;
                        bestAimPlayer = p;
                        hasAimCandidate = YES;
                    }
                }
            }
        }

        if (!showInESP || outCount >= FF_MAX_PLAYERS) continue;

        FFPlayerSnapshot snap = {0};
        snap.playerPtr = p;
        snap.hp = curHP;
        snap.maxHp = maxHP;
        snap.distanceMeters = dist;
        snap.isTeammate = sameTeam;
        snap.engineVisible = playerVisible;

        CGPoint headPt = CGPointZero, rootPt = CGPointZero;
        float headW = 0, rootW = 0;
        FFVec3 topWorld = {headWorld.x, headWorld.y + 0.22f, headWorld.z};
        snap.hasHead = FFProjectWorldToScreen(&viewProj, topWorld, screenPts, &headPt, &headW);
        snap.hasRoot = FFProjectWorldToScreen(&viewProj, rootWorld, screenPts, &rootPt, &rootW);
        if (!snap.hasHead && !snap.hasRoot) continue;
        snap.headScreen = headPt;
        snap.rootScreen = rootPt;

        if (snap.hasHead && snap.hasRoot) {
            CGFloat boxH = fabs(rootPt.y - headPt.y);
            if (boxH < 8.0) boxH = 8.0;
            CGFloat boxW = boxH * 0.54;
            CGFloat topY = fmin(headPt.y, rootPt.y);
            CGFloat centerX = (headPt.x + rootPt.x) * 0.5;
            snap.box2D = CGRectMake(centerX - boxW * 0.5, topY, boxW, boxH);
            snap.hasBox2D = YES;
        }

        if (settings && settings->showName) {
            if (nick.length > 0) {
                strlcpy(snap.name, nick.UTF8String, sizeof(snap.name));
            } else {
                strlcpy(snap.name, isBot ? "[BOT]" : "Enemy", sizeof(snap.name));
            }
        }

        if (settings && settings->showSkeleton) {
            for (NSUInteger b = 0; b < FFBoneRoot; ++b) {
                uint32_t boff = off->boneOffsets[b];
                if (!boff) continue;
                FFVec3 bpos = {0};
                if (!FFReadTransformWorldPos(FFProcReadU64(p + boff), off, &bpos)) continue;
                CGPoint bpt = CGPointZero;
                float bw = 0;
                if (FFProjectWorldToScreen(&viewProj, bpos, screenPts, &bpt, &bw)) {
                    snap.bones[b].valid = YES;
                    snap.bones[b].screenPos = bpt;
                    BOOL occluded = !playerVisible;
                    if (!occluded && iceWallCount > 0) {
                        for (int w = 0; w < iceWallCount; ++w) {
                            if (FFSegmentIntersectsOBB(rayOrigin, bpos, &iceWalls[w])) {
                                occluded = YES;
                                break;
                            }
                        }
                    }
                    snap.bones[b].occluded = occluded;
                }
            }
        }

        outScene->players[outCount++] = snap;
    }
    outScene->playerCount = outCount;
    outScene->totalEnemyCount = totalEnemies;

    // 6. Safe Smooth Aimbot (writes ONLY shadow-free aim lerp buffer +0x1c84/+0x1c94/+0x1ca4)
    if (settings && settings->aimEnabled && hasAimCandidate && FFIsUserPtr(localPlayer)) {
        static CFAbsoluteTime sLastAimWriteTime = 0.0;
        BOOL shouldAim = NO;
        switch (settings->aimTrigger) {
            case 0: shouldAim = YES; break;                     // Always
            case 1: shouldAim = isFiring; break;                // Fire only
            case 2: shouldAim = isSighting; break;              // Scope only
            default: shouldAim = (isFiring || isSighting); break; // Fire + Scope (default)
        }

        if (shouldAim) {
            sLockedTargetPtr = bestAimPlayer;

            FFVec3 aimDir = FFV3Sub(bestAimWorld, rayOrigin);
            FFQuat targetQ = FFLookRotationQuat(aimDir);

            CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
            float dt = (sLastAimWriteTime > 0.0) ? (float)(now - sLastAimWriteTime) : 0.016f;
            if (!isfinite(dt) || dt < 0.004f) dt = 0.004f;
            if (dt > 0.050f) dt = 0.050f;
            sLastAimWriteTime = now;

            FFQuat curQ = targetQ;
            BOOL hasCurQ = NO;
            if (off->playerAimRotationOffset &&
                FFProcMemRead(localPlayer + off->playerAimRotationOffset, &curQ, sizeof(curQ))) {
                float n2 = curQ.x * curQ.x + curQ.y * curQ.y + curQ.z * curQ.z + curQ.w * curQ.w;
                if (isfinite(n2) && n2 >= 0.70f && n2 <= 1.30f) {
                    curQ = FFQuatNormalize(curQ);
                    hasCurQ = YES;
                }
            }

            FFQuat writeQ = targetQ;
            if (hasCurQ) {
                float errDeg = FFQuatAngleDeg(curQ, targetQ);
                if (errDeg <= 0.08f) {
                    writeQ = targetQ;
                } else {
                    float smoothAlpha = 1.0f - expf(-24.0f * dt);
                    float maxStepDeg = 420.0f * dt; // Keep StartFiring angular velocity natural (deg/s cap)
                    float capAlpha = maxStepDeg / errDeg;
                    float alpha = fminf(smoothAlpha, capAlpha);
                    if (alpha > 1.0f) alpha = 1.0f;
                    writeQ = FFSlerpQuat(curQ, targetQ, alpha);
                }
            }

            outScene->aimLocked = FFWriteAimRotation(localPlayer, followCam, off, writeQ);
        } else {
            sLockedTargetPtr = 0;
            sLastAimWriteTime = 0.0;
        }
    } else {
        sLockedTargetPtr = 0;
    }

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
    if (FFIsUserPtr(namePtr)) FFProcMemRead(namePtr, nm, sizeof(nm) - 1);
    if (FFIsUserPtr(nsPtr)) FFProcMemRead(nsPtr, ns, sizeof(ns) - 1);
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

    uint64_t facadeCls = FFProcReadU64(procInfo->unityFrameworkBase + off->gameFacadeTypeInfoRVA);
    uint64_t staticFields = FFIsUserPtr(facadeCls) ? FFProcReadU64(facadeCls + off->il2cppClassStaticFieldsOffset) : 0;
    uint64_t curGame = FFIsUserPtr(staticFields) ? FFProcReadU64(staticFields) : 0;
    uint64_t curMatchGame = FFIsUserPtr(staticFields) ? FFProcReadU64(staticFields + off->gameFacadeCurrentMatchGameOffset) : 0;

    emit([NSString stringWithFormat:@"[RAM-DUMP] facadeCls=%#llx sf=%#llx CurrentGame=%#llx(%@) CurrentMatchGame=%#llx(%@)",
          facadeCls, staticFields, curGame, FFReadObjClassName(curGame, off),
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
        uint64_t mgr = FFProcReadU64(procInfo->unityFrameworkBase + off->cameraManagerVecRVA);
        uint64_t buf1 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x10) : 0;
        uint64_t cnt1 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x20) : 0;
        uint64_t buf2 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x38) : 0;
        uint64_t cnt2 = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 0x48) : 0;
        emit([NSString stringWithFormat:@"[RAM-DUMP] CamVec(%#llx)=%#llx v1=(%#llx,%llu) v2=(%#llx,%llu)",
              off->cameraManagerVecRVA, mgr, buf1, cnt1, buf2, cnt2]);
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
        uint64_t bgCls = FFProcReadU64(procInfo->unityFrameworkBase + off->baseGameTypeInfoRVA);
        uint64_t bgSF = FFIsUserPtr(bgCls) ? FFProcReadU64(bgCls + off->il2cppClassStaticFieldsOffset) : 0;
        uint64_t sAllEnts = FFIsUserPtr(bgSF) ? FFProcReadU64(bgSF + 8) : 0;
        uint64_t ents[FF_MAX_PLAYERS] = {0};
        int ec = 0;
        FFCollectPlayersFromDict(sAllEnts, 0x18, 0x10, 4096, playerRootCls, procInfo->pid, off, ents, &ec, FF_MAX_PLAYERS);
        int32_t totalAll = FFIsUserPtr(sAllEnts) ? FFProcReadS32(sAllEnts + 0x20) : -1;
        emit([NSString stringWithFormat:@"[RAM-DUMP] BaseGame.sAllEntities=%#llx total=%d players=%d playerCls=%#llx",
              sAllEnts, totalAll, ec, playerRootCls]);
        for (int i = 0; i < ec && i < 6; ++i) {
            emit([NSString stringWithFormat:@"[RAM-DUMP]   allP[%d] %@", i, FFSummarizeEntity(ents[i], off)]);
        }
    }

    if (!FFIsUserPtr(chosenMatch)) {
        emit(@"[RAM-DUMP] m_Match == 0 (chưa có đối tượng Match sống)");
        return;
    }

    uint64_t localP = FFProcReadU64(chosenMatch + off->matchLocalPlayerOffset);
    emit([NSString stringWithFormat:@"[RAM-DUMP] m_Match=%#llx(%@) localP(+%#x)=%@",
          chosenMatch, FFReadObjClassName(chosenMatch, off), off->matchLocalPlayerOffset,
          FFSummarizeEntity(localP, off)]);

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
