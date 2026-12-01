import { useEffect, useMemo } from 'react'
import * as THREE from 'three'
import { buildAtlas } from './atlas'
import { buildGeometry } from './cabinetGeo'
import type { CabKind } from './kinds'
import { textures } from './textures'
import type { Slot } from './world'

const KINDS: CabKind[] = ['classic', 'deluxe', 'hologram', 'bike', 'cockpit']
const WARM = new THREE.Color('#ffb53a')

/** One Lambert material shared by every cabinet silhouette. Per-instance atlas cell + two colours; per-vertex "kind" selects paint/art/glow. */
function makeMaterial(atlas: THREE.Texture, cell: THREE.Vector2) {
  const m = new THREE.MeshLambertMaterial({ color: '#ffffff' })
  m.onBeforeCompile = (sh) => {
    sh.uniforms.uAtlas = { value: atlas }
    sh.uniforms.uCell = { value: cell }
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', `#include <common>
attribute vec2 aCell; attribute vec3 aColA; attribute vec3 aColB; attribute vec2 aInst; attribute float aKind; attribute float aPart;
uniform vec2 uCell; varying vec2 vAUv; varying vec3 vColA; varying vec3 vColB; varying float vKind; varying vec3 vLocal; varying float vWear;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
vAUv = vec2(aCell.x + uv.x * uCell.x, aCell.y - uv.y * uCell.y); vColA = aColA; vColB = aColB; vKind = aKind; vLocal = position; vWear = aInst.y;
if (aPart > -0.5 && abs(aPart - aInst.x) < 0.5) transformed = vec3(0.0);`)
    sh.fragmentShader = sh.fragmentShader
      .replace('#include <common>', `#include <common>
uniform sampler2D uAtlas; varying vec2 vAUv; varying vec3 vColA; varying vec3 vColB; varying float vKind; varying vec3 vLocal; varying float vWear;
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }`)
      .replace('#include <map_fragment>', `
vec4 aTex = texture2D(uAtlas, vAUv);
vec3 aEm = vec3(0.0);
vec3 dc = vColA;
float kk = vKind;
if (kk < 0.5) {
  float n = h21(floor(vLocal.xy * 38.0) + floor(vLocal.zz * 31.0));
  float dirt = 1.0 - vWear * 0.35 * (1.0 - smoothstep(0.0, 0.7, vLocal.y)) - 0.12 * n * vWear;
  dc = vColA * dirt;
} else if (kk < 1.5) dc = aTex.rgb;
else if (kk < 2.5) { dc = vec3(0.02); aEm = aTex.rgb * 1.15; }
else if (kk < 3.5) { dc = vec3(0.02); aEm = vColB * 1.1; }
else if (kk < 4.5) dc = vec3(0.55, 0.57, 0.62);
else if (kk < 5.5) dc = vec3(0.03, 0.03, 0.04);
else if (kk < 6.5) dc = vColB * 0.8;
else if (kk < 7.5) { dc = vec3(0.1); aEm = vec3(1.0, 0.55, 0.12); }
else if (kk < 8.5) { dc = vec3(0.7, 0.04, 0.05); aEm = vec3(0.12, 0.0, 0.0); }
else if (kk < 9.5) { dc = vec3(0.75, 0.55, 0.03); aEm = vec3(0.1, 0.07, 0.0); }
else if (kk < 10.5) dc = vec3(0.7);
else dc = vec3(0.05, 0.2, 0.7);
diffuseColor.rgb = dc;`)
      .replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
totalEmissiveRadiance += aEm;`)
  }
  m.customProgramCacheKey = () => 'daphtzings-cab-v2'
  return m
}

export function Cabinets({ slots, low }: { slots: Slot[]; low: boolean }) {
  const T = textures()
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
      const aCell = new Float32Array(n * 2), aColA = new Float32Array(n * 3), aColB = new Float32Array(n * 3), aInst = new Float32Array(n * 2)
      const mesh = new THREE.InstancedMesh(geo, mat, n)
      list.forEach((s, i) => {
        q.setFromAxisAngle(up, s.rotY); sc.setScalar(s.spec.s)
        m4.compose(s.pos, q, sc); mesh.setMatrixAt(i, m4)
        aCell[i * 2] = ((s.index % atlas.cols) * atlas.cellW) / atlas.w; aCell[i * 2 + 1] = 1 - (Math.floor(s.index / atlas.cols) * atlas.cellH) / atlas.h
        ca.set(s.scheme.a); cb.set(s.scheme.b)
        aColA.set([ca.r, ca.g, ca.b], i * 3); aColB.set([cb.r, cb.g, cb.b], i * 3)
        aInst[i * 2] = s.missing; aInst[i * 2 + 1] = s.wear
      })
      geo.setAttribute('aCell', new THREE.InstancedBufferAttribute(aCell, 2))
      geo.setAttribute('aColA', new THREE.InstancedBufferAttribute(aColA, 3))
      geo.setAttribute('aColB', new THREE.InstancedBufferAttribute(aColB, 3))
      geo.setAttribute('aInst', new THREE.InstancedBufferAttribute(aInst, 2))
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
  useEffect(() => () => {
    built.atlas.tex.dispose(); built.mat.dispose(); built.geos.forEach((g) => g.dispose()); built.plane.dispose()
    built.extra.forEach((m) => (m.material as THREE.Material).dispose())
  }, [built])
  return <primitive object={built.group} />
}
