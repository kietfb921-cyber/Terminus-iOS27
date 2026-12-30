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

static BOOL FFIsUserPtr(uint64_t p) {
    return p >= 0x100000000ULL && p < 0x0000800000000000ULL && (p & 3ULL) == 0;
}

static BOOL FFReadNativeTransformWorldPos(uint64_t nativeTf,
                                          const FFGameOffsets *off,
                                          FFVec3 *outPos) {
    if (!FFIsUserPtr(nativeTf)) return NO;

    uint64_t tfAccess = FFProcReadU64(nativeTf + off->transformDataOffset);
    int32_t index = FFProcReadS32(nativeTf + off->transformIndexOffset);
    if (!FFIsUserPtr(tfAccess) || index < 0 || index > 65536) return NO;

    uint64_t matrixArray = FFProcReadU64(tfAccess + 0x18);
    uint64_t parentArray = FFProcReadU64(tfAccess + 0x20);
    if (!FFIsUserPtr(matrixArray) || !FFIsUserPtr(parentArray)) return NO;

    FFTransformNode node = {0};
    if (!FFProcMemRead(matrixArray + (uint64_t)index * sizeof(FFTransformNode), &node, sizeof(node))) {
        return NO;
    }
    FFVec3 pos = {node.pos.x, node.pos.y, node.pos.z};
    int32_t parentIdx = FFProcReadS32(parentArray + (uint64_t)index * 4ULL);

    for (int depth = 0; depth < 32 && parentIdx >= 0 && parentIdx < 65536; ++depth) {
        FFTransformNode pnode = {0};
        if (!FFProcMemRead(matrixArray + (uint64_t)parentIdx * sizeof(FFTransformNode), &pnode, sizeof(pnode))) {
            break;
        }
        FFVec3 scaled = {pos.x * pnode.scale.x, pos.y * pnode.scale.y, pos.z * pnode.scale.z};
        FFVec3 rotated = FFRotateByQuat(pnode.rot, scaled);
        pos.x = rotated.x + pnode.pos.x;
        pos.y = rotated.y + pnode.pos.y;
        pos.z = rotated.z + pnode.pos.z;

        parentIdx = FFProcReadS32(parentArray + (uint64_t)parentIdx * 4ULL);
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

static BOOL FFIsPlayerObject(uint64_t objPtr, const FFGameOffsets *off) {
    if (!FFIsUserPtr(objPtr)) return NO;
    uint64_t klass = FFProcReadU64(objPtr);
    if (!FFIsUserPtr(klass)) return NO;

    static uint64_t sPlayerKlasses[8] = {0};
    static uint64_t sBadKlasses[16] = {0};
    static int sBadNext = 0;

    for (int i = 0; i < 8; ++i) {
        if (sPlayerKlasses[i] == klass) return YES;
    }
    for (int i = 0; i < 16; ++i) {
        if (sBadKlasses[i] == klass) return NO;
    }

    uint64_t namePtr = FFProcReadU64(klass + off->il2cppClassNameOffset);
    char cname[48] = {0};
    if (FFIsUserPtr(namePtr) && FFProcMemRead(namePtr, cname, sizeof(cname) - 1)) {
        if (strstr(cname, "Player") != NULL) {
            for (int i = 0; i < 8; ++i) {
                if (sPlayerKlasses[i] == 0) {
                    sPlayerKlasses[i] = klass;
                    break;
                }
            }
            return YES;
        }
    }
    sBadKlasses[sBadNext & 15] = klass;
    sBadNext++;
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
        if (!FFIsPlayerObject(p, off)) continue;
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
                                     const FFGameOffsets *off,
                                     uint64_t *outArr,
                                     int *ioCount,
                                     int maxOut) {
    if (!FFIsUserPtr(dictObj) || *ioCount >= maxOut) return;
    uint64_t entries = FFProcReadU64(dictObj + 0x18);
    int32_t count = FFProcReadS32(dictObj + 0x20);
    if (!FFIsUserPtr(entries) || count <= 0 || count > 256) return;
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
        if (!FFIsPlayerObject(val, off)) continue;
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
            if (!FFIsPlayerObject(val, off)) continue;
            BOOL dup = NO;
            for (int j = 0; j < *ioCount; ++j) {
                if (outArr[j] == val) { dup = YES; break; }
            }
            if (!dup) outArr[(*ioCount)++] = val;
        }
    }
}

#pragma mark - Camera Resolution & FOV Control

static BOOL gFOVModified = NO;
static float gOriginalFOV = 60.0f;

static uint64_t FFFindActiveNativeCamera(const FFTargetProcessInfo *pi,
                                         const FFGameOffsets *off,
                                         uint64_t matchGame) {
    // Prefer CameraControllerManager->GameCamera (managed Camera) -> m_CachedPtr (+0x10)
    if (FFIsUserPtr(matchGame)) {
        uint64_t camCtrl = FFProcReadU64(matchGame + off->matchGameCamControllerOffset);
        if (FFIsUserPtr(camCtrl)) {
            uint64_t mgdCam = FFProcReadU64(camCtrl + off->camControllerGameCameraOffset);
            if (FFIsUserPtr(mgdCam)) {
                uint64_t nativeCam = FFProcReadU64(mgdCam + 0x10);
                if (FFIsUserPtr(nativeCam)) return nativeCam;
            }
        }
    }
    // Fallback: Unity C++ g_CameraManager vector of Camera*
    if (off->cameraManagerRVA) {
        uint64_t mgr = FFProcReadU64(pi->unityFrameworkBase + off->cameraManagerRVA);
        if (FFIsUserPtr(mgr)) {
            uint64_t begin = FFProcReadU64(mgr);
            uint64_t end = FFProcReadU64(mgr + 8);
            if (FFIsUserPtr(begin) && end > begin && (end - begin) <= 256 * 8) {
                size_t cnt = (size_t)((end - begin) / 8);
                for (size_t i = 0; i < cnt; ++i) {
                    uint64_t cam = FFProcReadU64(begin + i * 8);
                    if (FFIsUserPtr(cam)) {
                        float fov = FFProcReadF32(cam + off->cameraFieldOfViewOffset);
                        if (fov >= 20.0f && fov <= 140.0f) return cam;
                    }
                }
            }
        }
    }
    return 0;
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

#pragma mark - Main Frame Reader

BOOL FFSceneReadFrame(const FFTargetProcessInfo *procInfo,
                      const FFGameOffsets *off,
                      const FFHUDSettings *settings,
                      CGSize screenPts,
                      FFSceneSnapshot *outScene) {
    if (!outScene) return NO;
    memset(outScene, 0, sizeof(*outScene));
    if (!procInfo || !procInfo->unityFrameworkBase || !off || !off->valid) return NO;

    outScene->attached = YES;
    outScene->gamePID = procInfo->pid;

    // 1. Read GameFacade static_fields -> CurrentMatchGame (+0x8, or fallback CurrentGame +0x0)
    uint64_t facadeClass = FFProcReadU64(procInfo->unityFrameworkBase + off->gameFacadeTypeInfoRVA);
    if (!FFIsUserPtr(facadeClass)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "facade=0(%llx)", facadeClass);
        return NO;
    }
    uint64_t staticFields = FFProcReadU64(facadeClass + off->il2cppClassStaticFieldsOffset);
    if (!FFIsUserPtr(staticFields)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "sf=0(%llx)", staticFields);
        return NO;
    }
    uint64_t matchGame = FFProcReadU64(staticFields + off->gameFacadeCurrentMatchGameOffset);
    uint64_t matchObj = FFIsUserPtr(matchGame) ? FFProcReadU64(matchGame + off->matchGameMatchOffset) : 0;
    if (!FFIsUserPtr(matchObj)) {
        uint64_t altGame = FFProcReadU64(staticFields);
        uint64_t altMatch = FFIsUserPtr(altGame) ? FFProcReadU64(altGame + off->matchGameMatchOffset) : 0;
        if (FFIsUserPtr(altMatch)) {
            matchGame = altGame;
            matchObj = altMatch;
        }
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

    uint64_t nativeCam = FFFindActiveNativeCamera(procInfo, off, matchGame);
    if (!FFIsUserPtr(nativeCam)) {
        snprintf(outScene->debugReason, sizeof(outScene->debugReason), "nocam");
        return YES;
    }

    float liveFOV = FFProcReadF32(nativeCam + off->cameraFieldOfViewOffset);
    outScene->currentFOV = liveFOV;
    if (settings && settings->wideCamEnabled) {
        if (!gFOVModified && liveFOV >= 25.0f && liveFOV <= 95.0f) {
            gOriginalFOV = liveFOV;
            gFOVModified = YES;
        }
        float baseFOV = (gFOVModified && gOriginalFOV >= 35.0f && gOriginalFOV <= 90.0f) ? gOriginalFOV : 60.0f;
        float targetFOV = settings->wideCamFOV;
        if (targetFOV < 40.0f) targetFOV = 40.0f;
        if (targetFOV > 125.0f) targetFOV = 125.0f;

        if (FFIsUserPtr(followCam) && off->followCamFOVOffset) {
            float desiredDelta = targetFOV - baseFOV;
            float curDelta = FFProcReadF32(followCam + off->followCamFOVOffset);
            if (!isfinite(curDelta) || fabsf(curDelta - desiredDelta) > 0.2f) {
                FFProcMemWrite(followCam + off->followCamFOVOffset, &desiredDelta, sizeof(desiredDelta));
            }
        }
        if (fabsf(liveFOV - targetFOV) > 0.25f) {
            FFProcMemWrite(nativeCam + off->cameraFieldOfViewOffset, &targetFOV, sizeof(targetFOV));
            uint16_t dirty = 0x0101;
            FFProcMemWrite(nativeCam + off->cameraDirtyFlagsOffset, &dirty, sizeof(dirty));
        }
        outScene->currentFOV = targetFOV;
    } else if (gFOVModified) {
        if (FFIsUserPtr(followCam) && off->followCamFOVOffset) {
            float zeroDelta = 0.0f;
            FFProcMemWrite(followCam + off->followCamFOVOffset, &zeroDelta, sizeof(zeroDelta));
        }
        FFProcMemWrite(nativeCam + off->cameraFieldOfViewOffset, &gOriginalFOV, sizeof(gOriginalFOV));
        uint16_t dirty = 0x0101;
        FFProcMemWrite(nativeCam + off->cameraDirtyFlagsOffset, &dirty, sizeof(dirty));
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

    // 3. Collect all Player instances & identify LocalPlayer
    int32_t localTeam = FFIsUserPtr(localPlayer) ? FFProcReadS32(localPlayer + off->playerTeamIndexOffset) : -1;

    uint64_t rawPlayers[FF_MAX_PLAYERS] = {0};
    int rawCount = 0;
    for (uint32_t i = 0; i < off->matchPlayerDictCount; ++i) {
        uint64_t dictObj = FFProcReadU64(matchObj + off->matchPlayerDictOffsets[i]);
        FFCollectPlayersFromDict(dictObj,
                                 off->matchPlayerDictEntryStrides[i],
                                 off->matchPlayerDictValueOffsets[i],
                                 off,
                                 rawPlayers, &rawCount, FF_MAX_PLAYERS);
    }
    for (uint32_t i = 0; i < off->matchPlayerListCount; ++i) {
        uint64_t listObj = FFProcReadU64(matchObj + off->matchPlayerListOffsets[i]);
        FFCollectPlayersFromList(listObj, off, rawPlayers, &rawCount, FF_MAX_PLAYERS);
    }
    outScene->rawPlayerCount = rawCount;

    // 4. Collect active Gloo Walls (IceWalls) for per-bone occlusion testing
    FFIceWallOBB iceWalls[FF_MAX_ICEWALLS];
    int iceWallCount = 0;
    if (settings && settings->showSkeleton) {
        iceWallCount = FFCollectIceWalls(matchGame, off, iceWalls, FF_MAX_ICEWALLS);
    }

    // 5. Build each visible enemy snapshot
    int outCount = 0;
    for (int i = 0; i < rawCount && outCount < FF_MAX_PLAYERS; ++i) {
        uint64_t p = rawPlayers[i];
        if (!FFIsUserPtr(p) || p == localPlayer) continue;
        if (off->playerIsLocalFlagOffset && FFProcReadU8(p + off->playerIsLocalFlagOffset)) continue;

        uint8_t isDead = FFProcReadU8(p + off->attackableIsDeadOffset);
        if (isDead) continue;

        int32_t team = FFProcReadS32(p + off->playerTeamIndexOffset);
        BOOL sameTeam = (localTeam > 0 && team == localTeam);
        if (sameTeam) continue;

        int32_t curHP = 0, maxHP = 200;
        uint64_t priPool = FFProcReadU64(p + off->playerPRIDataPoolOffset);
        if (!FFReadPRIDataInt32(priPool, 0, off, &curHP) || curHP <= 0) continue;
        if (!FFReadPRIDataInt32(priPool, 1, off, &maxHP) || maxHP <= 0) maxHP = 200;
        if (curHP > maxHP && maxHP < 500) maxHP = curHP;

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
        if (dist > 600.0f) continue;

        // Engine visibility flag (`BitArrayBoolean::get`: mode==1 ? mask!=0 : mask==0xffffffff)
        BOOL engineVisible = YES;
        uint64_t visObj = FFProcReadU64(p + off->playerIsVisibleFlagOffset);
        if (FFIsUserPtr(visObj)) {
            uint32_t visMask = FFProcReadU32(visObj + 0x10);
            uint32_t visMode = FFProcReadU32(visObj + 0x18);
            engineVisible = (visMode == 1) ? (visMask != 0) : (visMask == 0xffffffffU);
        }

        FFPlayerSnapshot snap = {0};
        snap.playerPtr = p;
        snap.hp = curHP;
        snap.maxHp = maxHP;
        snap.distanceMeters = dist;
        snap.isTeammate = sameTeam;
        snap.engineVisible = engineVisible;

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
            NSString *nick = FFProcReadIL2CPPString(FFProcReadU64(p + off->playerNickNameOffset), 32);
            if (nick.length > 0) {
                strlcpy(snap.name, nick.UTF8String, sizeof(snap.name));
            } else {
                strlcpy(snap.name, "Enemy", sizeof(snap.name));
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
                    BOOL occluded = !engineVisible;
                    if (!occluded && iceWallCount > 0) {
                        for (int w = 0; w < iceWallCount; ++w) {
                            if (FFSegmentIntersectsOBB(camPos, bpos, &iceWalls[w])) {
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

    uint64_t cands[2] = {curMatchGame, curGame};
    uint64_t chosenMatch = 0;
    uint64_t chosenGame = 0;
    for (int ci = 0; ci < 2; ++ci) {
        uint64_t g = cands[ci];
        if (!FFIsUserPtr(g) || (ci == 1 && g == cands[0])) continue;
        uint64_t m = FFProcReadU64(g + off->matchGameMatchOffset);
        uint64_t cc = FFProcReadU64(g + off->matchGameCamControllerOffset);
        uint64_t rep = FFProcReadU64(g + off->matchGameReplicationEntitiesOffset);
        uint64_t lrep = FFProcReadU64(g + off->matchGameReplicationEntitiesOffset + 8);
        emit([NSString stringWithFormat:@"[RAM-DUMP] GameCand[%d]=%#llx(%@) m_Match=%#llx(%@) camCtrl=%#llx(%@) rep=%#llx lrep=%#llx",
              ci, g, FFReadObjClassName(g, off), m, FFReadObjClassName(m, off),
              cc, FFReadObjClassName(cc, off), rep, lrep]);
        if (!chosenMatch && FFIsUserPtr(m)) {
            chosenMatch = m;
            chosenGame = g;
        }
        if (FFIsUserPtr(rep)) {
            FFDumpCollectionField(g, off->matchGameReplicationEntitiesOffset, "m_RepEnts", off, emit);
        }
    }

    // Camera dump
    uint64_t ccPtr = FFIsUserPtr(chosenGame) ? FFProcReadU64(chosenGame + off->matchGameCamControllerOffset) : 0;
    uint64_t mgdCam = FFIsUserPtr(ccPtr) ? FFProcReadU64(ccPtr + off->camControllerGameCameraOffset) : 0;
    uint64_t natCamFromCtrl = FFIsUserPtr(mgdCam) ? FFProcReadU64(mgdCam + 0x10) : 0;
    float natFOV = FFIsUserPtr(natCamFromCtrl) ? FFProcReadF32(natCamFromCtrl + off->cameraFieldOfViewOffset) : -1.0f;
    emit([NSString stringWithFormat:@"[RAM-DUMP] camCtrl=%#llx mgdCam=%#llx(%@) nativeCam(ctrl)=%#llx fov=%.1f",
          ccPtr, mgdCam, FFReadObjClassName(mgdCam, off), natCamFromCtrl, natFOV]);

    if (off->cameraManagerRVA) {
        uint64_t mgr = FFProcReadU64(procInfo->unityFrameworkBase + off->cameraManagerRVA);
        uint64_t begin = FFIsUserPtr(mgr) ? FFProcReadU64(mgr) : 0;
        uint64_t end = FFIsUserPtr(mgr) ? FFProcReadU64(mgr + 8) : 0;
        size_t cnt = (FFIsUserPtr(begin) && end > begin && (end - begin) <= 256 * 8)
            ? (size_t)((end - begin) / 8) : 0;
        emit([NSString stringWithFormat:@"[RAM-DUMP] g_CameraManager=%#llx ptr=%#llx begin=%#llx end=%#llx cnt=%zu",
              procInfo->unityFrameworkBase + off->cameraManagerRVA, mgr, begin, end, cnt]);
        for (size_t i = 0; i < cnt && i < 6; ++i) {
            uint64_t c = FFProcReadU64(begin + i * 8);
            float fov = FFIsUserPtr(c) ? FFProcReadF32(c + off->cameraFieldOfViewOffset) : -1.0f;
            FFMat4 w2c = {0}, proj = {0};
            if (FFIsUserPtr(c)) {
                FFProcMemRead(c + off->cameraWorldToCamOffset, &w2c, sizeof(w2c));
                FFProcMemRead(c + off->cameraProjectionOffset, &proj, sizeof(proj));
            }
            emit([NSString stringWithFormat:@"[RAM-DUMP]   cam[%zu]=%#llx fov=%.1f proj0=%.3f w2c15=%.2f",
                  i, c, fov, proj.m[0], w2c.m[15]]);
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
