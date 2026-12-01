import { useEffect, useMemo } from 'react'
import { useThree } from '@react-three/fiber'
import * as THREE from 'three'
import { buildAtlas } from './atlas'
import { buildGeometry } from './cabinetGeo'
import type { CabKind } from './kinds'
import { textures } from './textures'
import type { Slot } from './world'

const KINDS: CabKind[] = ['classic', 'deluxe', 'hologram', 'bike', 'cockpit', 'flight']
const WARM = new THREE.Color('#ffb53a')

/**
 * One physically-based material shared by every cabinet silhouette. Per-instance atlas cell + two colours + wear + seed;
 * per-vertex "kind" selects paint / printed art / emissive art / chrome / plastic / procedural side art.
 */
function makeMaterial(atlas: THREE.Texture, cell: THREE.Vector2) {
  const m = new THREE.MeshStandardMaterial({ color: '#ffffff', roughness: 1, metalness: 0, envMapIntensity: 0.85 })
  m.onBeforeCompile = (sh) => {
    sh.uniforms.uAtlas = { value: atlas }
    sh.uniforms.uCell = { value: cell }
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', `#include <common>
attribute vec2 aCell; attribute vec3 aColA; attribute vec3 aColB; attribute vec3 aInst; attribute float aKind; attribute float aPart;
uniform vec2 uCell; varying vec2 vAUv; varying vec3 vColA; varying vec3 vColB; varying float vKind; varying vec3 vLocal; varying float vWear; varying float vSeed;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
vAUv = vec2(aCell.x + uv.x * uCell.x, aCell.y - uv.y * uCell.y); vColA = aColA; vColB = aColB; vKind = aKind; vLocal = position; vWear = aInst.y; vSeed = aInst.z;
if (aPart > -0.5 && abs(aPart - aInst.x) < 0.5) transformed = vec3(0.0);`)
    sh.fragmentShader = sh.fragmentShader
      .replace('#include <common>', `#include <common>
uniform sampler2D uAtlas; varying vec2 vAUv; varying vec3 vColA; varying vec3 vColB; varying float vKind; varying vec3 vLocal; varying float vWear; varying float vSeed;
float gRough = 0.6; float gMetal = 0.0;
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float vn(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f); return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y); }
// original generic side art (no real artwork): six pattern families chosen per cabinet from the seed, with wear
vec3 sideArt(vec3 A, vec3 B, vec3 C, float z, float y, float seed, float wear) {
  float pat = floor(seed * 6.0);
  vec3 col = A;
  if (pat < 0.5) { float s = fract((z * 0.9 + y * 0.6 + seed * 3.0) * 1.6); col = mix(A, B, step(s, 0.28)); col = mix(col, C, step(0.5, s) * step(s, 0.56)); }
  else if (pat < 1.5) { float e = 0.62 + 0.12 * sin(z * 8.0 + seed * 9.0) + 0.05 * sin(z * 21.0); float m = step(y, e) * step(0.12, y); col = mix(A, B, m); col = mix(col, C, m * step(y, e - 0.06) * step(e - 0.13, y)); }
  else if (pat < 2.5) { float st = step(0.93, h21(floor(vec2(z * 14.0, y * 14.0)) + seed * 10.0)); col = mix(A * 0.55, vec3(1.0), st * 0.9); float d = length(vec2(z * 1.3, y - 0.95)); col = mix(col, B, smoothstep(0.31, 0.30, d)); col = mix(col, C, step(0.33, d) * step(d, 0.37)); }
  else if (pat < 3.5) { col = mix(A, B, step(0.3, y) * step(y, 0.5)); float ck = mod(floor(z * 10.0) + floor(y * 10.0), 2.0); col = mix(col, vec3(0.92), step(1.62, y) * step(y, 1.72) * ck); col = mix(col, C, step(0.55, y) * step(y, 0.6)); }
  else if (pat < 4.5) { float zz = abs(fract(y * 3.5) - 0.5) * 0.35; float d = abs(z - zz); col = mix(A, B, smoothstep(0.07, 0.06, d)); col = mix(col, C, smoothstep(0.02, 0.0, abs(d - 0.1))); }
  else { float r = length(vec2(z * 1.1, y - 0.35)); col = mix(A, B, step(0.2, r) * step(fract(r * 6.0), 0.35) * step(r, 1.0)); col = mix(col, C, step(r, 0.2)); }
  // wear: sun fade, edge rub, scuffs, grime near the floor, a sticker, kick marks
  float g = dot(col, vec3(0.33)); col = mix(col, vec3(g), 0.3 * wear);
  float n = vn(vec2(z * 30.0, y * 22.0));
  col = mix(col, col * 1.6 + 0.07, smoothstep(0.38, 0.5, abs(z)) * (0.25 + 0.7 * n) * (0.4 + wear));
  col = mix(col, vec3(0.72), step(0.992 - wear * 0.012, h21(floor(vec2(z * 120.0, y * 5.0)) + seed)) * 0.22);
  col *= 1.0 - (1.0 - smoothstep(0.0, 0.55, y)) * (0.4 + 0.3 * wear) * (0.6 + 0.6 * n);
  vec2 sp = vec2(fract(seed * 17.0) * 0.5 - 0.25, 0.85 + fract(seed * 5.0) * 0.5);
  if (abs(z - sp.x) < 0.07 && abs(y - sp.y) < 0.05) col = mix(col, vec3(C.b, C.r, C.g) * 1.2 + 0.1, 0.85);
  return col;
}`)
      .replace('#include <map_fragment>', `
vec4 aTex = texture2D(uAtlas, vAUv);
vec3 aEm = vec3(0.0);
vec3 dc = vColA;
float kk = vKind;
if (kk < 0.5) {
  float n = h21(floor(vLocal.xy * 38.0) + floor(vLocal.zz * 31.0));
  float dirt = 1.0 - vWear * 0.35 * (1.0 - smoothstep(0.0, 0.7, vLocal.y)) - 0.12 * n * vWear;
  dc = vColA * dirt; gRough = 0.82;
} else if (kk < 1.5) { dc = aTex.rgb; gRough = 0.3; }
else if (kk < 2.5) { dc = vec3(0.02); aEm = aTex.rgb * 1.15; gRough = 0.1; }
else if (kk < 3.5) { dc = vec3(0.02); aEm = vColB * 1.1; }
else if (kk < 4.5) { dc = vec3(0.62, 0.64, 0.68); gRough = 0.28; gMetal = 0.85; }
else if (kk < 5.5) { dc = vec3(0.03, 0.03, 0.04); gRough = 0.55; }
else if (kk < 6.5) { dc = vColB * 0.8; gRough = 0.42; }
else if (kk < 7.5) { dc = vec3(0.1); aEm = vec3(1.0, 0.55, 0.12); }
else if (kk < 8.5) { dc = vec3(0.7, 0.04, 0.05); aEm = vec3(0.12, 0.0, 0.0); gRough = 0.22; }
else if (kk < 9.5) { dc = vec3(0.75, 0.55, 0.03); aEm = vec3(0.1, 0.07, 0.0); gRough = 0.22; }
else if (kk < 10.5) { dc = vec3(0.7); gRough = 0.22; }
else if (kk < 11.5) { dc = vec3(0.05, 0.2, 0.7); gRough = 0.22; }
else if (kk < 12.5) { dc = sideArt(vColA * 1.25 + 0.015, vColB * 0.9, vColB.gbr * 0.75 + 0.04, vLocal.z, vLocal.y, vSeed, vWear); gRough = 0.6; }
else if (kk < 13.5) { dc = vColB * 0.5; aEm = vColB * 0.05; gRough = 0.34; }
else { dc = vec3(0.045, 0.045, 0.055); gRough = 0.6; gMetal = 0.4; }
diffuseColor.rgb = dc;`)
      .replace('#include <roughnessmap_fragment>', '#include <roughnessmap_fragment>\nroughnessFactor = gRough;')
      .replace('#include <metalnessmap_fragment>', '#include <metalnessmap_fragment>\nmetalnessFactor = gMetal;')
      .replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
totalEmissiveRadiance += aEm;`)
  }
  m.customProgramCacheKey = () => 'lasercade-cab-v3'
  return m
}

export function Cabinets({ slots, low, shadows = true }: { slots: Slot[]; low: boolean; shadows?: boolean }) {
  const T = textures()
  const gl = useThree((s) => s.gl)
  const built = useMemo(() => {
    const atlas = buildAtlas(slots.map((s) => ({ game: s.game, kind: s.spec.kind, scheme: s.scheme })), low ? 2 / 3 : 1)
    const cell = new THREE.Vector2(atlas.cellW / atlas.w, atlas.cellH / atlas.h)
    const mat = makeMaterial(atlas.tex, cell)
    const group = new THREE.Group()
    const m4 = new THREE.Matrix4(), q = new THREE.Quaternion(), sc = new THREE.Vector3(), up = new THREE.Vector3(0, 1, 0), ca = new THREE.Color(), cb = new THREE.Color()
    const geos: THREE.BufferGeometry[] = []
    for (const kind of KINDS) {
      const list = slots.filter((s) => s.spec.kind === kind)
      if (!list.length) continue
      const geo = buildGeometry(kind)
      geos.push(geo)
      const n = list.length
      const aCell = new Float32Array(n * 2), aColA = new Float32Array(n * 3), aColB = new Float32Array(n * 3), aInst = new Float32Array(n * 3)
      const mesh = new THREE.InstancedMesh(geo, mat, n)
      list.forEach((s, i) => {
        q.setFromAxisAngle(up, s.rotY); sc.setScalar(s.spec.s)
        m4.compose(s.pos, q, sc); mesh.setMatrixAt(i, m4)
        aCell[i * 2] = ((s.index % atlas.cols) * atlas.cellW) / atlas.w; aCell[i * 2 + 1] = 1 - (Math.floor(s.index / atlas.cols) * atlas.cellH) / atlas.h
        ca.set(s.scheme.a); cb.set(s.scheme.b)
        aColA.set([ca.r, ca.g, ca.b], i * 3); aColB.set([cb.r, cb.g, cb.b], i * 3)
        aInst[i * 3] = s.missing; aInst[i * 3 + 1] = s.wear; aInst[i * 3 + 2] = (s.index * 0.61803398875 + 0.13) % 1
      })
      geo.setAttribute('aCell', new THREE.InstancedBufferAttribute(aCell, 2))
      geo.setAttribute('aColA', new THREE.InstancedBufferAttribute(aColA, 3))
      geo.setAttribute('aColB', new THREE.InstancedBufferAttribute(aColB, 3))
      geo.setAttribute('aInst', new THREE.InstancedBufferAttribute(aInst, 3))
      mesh.instanceMatrix.needsUpdate = true
      mesh.frustumCulled = false
      group.add(mesh)
    }
    // floor decals: contact shadow (multiply-ish) and coloured light pool + marquee halo (additive), 1 draw call each
    const plane = new THREE.PlaneGeometry(1, 1)
    const shadow = new THREE.InstancedMesh(plane, new THREE.MeshBasicMaterial({ map: T.radial, color: '#000', transparent: true, depthWrite: false, opacity: 0.8, polygonOffset: true, polygonOffsetFactor: -1 }), slots.length)
    const glow = new THREE.InstancedMesh(plane, new THREE.MeshBasicMaterial({ map: T.radial, color: '#fff', transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, opacity: 0.5, polygonOffset: true, polygonOffsetFactor: -2 }), slots.length * 2)
    const o = new THREE.Object3D(), col = new THREE.Color(); o.rotation.order = 'YXZ'
    slots.forEach((s, i) => {
      const fx_ = Math.sin(s.rotY), fz_ = Math.cos(s.rotY), d = s.spec.d
      o.position.set(s.pos.x, 0.006, s.pos.z); o.rotation.set(-Math.PI / 2, s.rotY, 0); o.scale.set(s.spec.w + 0.9, d + 1.1, 1); o.updateMatrix(); shadow.setMatrixAt(i, o.matrix)
      o.position.set(s.pos.x + fx_ * (d / 2 + 0.7), 0.012, s.pos.z + fz_ * (d / 2 + 0.7)); o.rotation.set(-Math.PI / 2, s.rotY, 0); o.scale.set(2.2, 2.0, 1); o.updateMatrix(); glow.setMatrixAt(i * 2, o.matrix)
      col.set(s.scheme.b).multiplyScalar(0.55); glow.setColorAt(i * 2, col)
      const top = s.spec.kind === 'hologram' ? 1.7 : s.spec.h - 0.2
      o.position.set(s.pos.x + fx_ * (d / 2 + 0.05), top, s.pos.z + fz_ * (d / 2 + 0.05)); o.rotation.set(0, s.rotY, 0); o.scale.set(s.spec.w * 1.8, 0.7, 1); o.updateMatrix(); glow.setMatrixAt(i * 2 + 1, o.matrix)
      col.set(s.scheme.b).lerp(WARM, 0.2).multiplyScalar(0.3); glow.setColorAt(i * 2 + 1, col)
    })
    for (const m of [shadow, glow]) { m.instanceMatrix.needsUpdate = true; m.frustumCulled = false }
    if (glow.instanceColor) glow.instanceColor.needsUpdate = true
    shadow.renderOrder = 1; glow.renderOrder = 4
    group.add(shadow, glow)
    return { group, atlas, mat, geos, plane, extra: [shadow, glow] }
  }, [slots, low, T])
  useEffect(() => { built.extra[0].visible = shadows }, [built, shadows])
  useEffect(() => { gl.initTexture(built.atlas.tex) }, [gl, built]) // upload now, not during the first frames
  useEffect(() => () => {
    built.atlas.tex.dispose(); built.mat.dispose(); built.geos.forEach((g) => g.dispose()); built.plane.dispose()
    built.extra.forEach((m) => (m.material as THREE.Material).dispose())
  }, [built])
  return <primitive object={built.group} />
}
