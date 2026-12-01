import { useEffect, useMemo, useRef } from 'react'
import { useFrame, useThree } from '@react-three/fiber'
import * as THREE from 'three'
import { rng } from '../lib/art'
import { particleCount } from './quality'
import { textures } from './textures'
import { CONC, fx, type World } from './world'

// ---------------------------------------------------------------- haze + dust: ONE Points object
const N_SMOKE = 84, N_DUST = 110
export function Atmosphere({ factor = 1 }: { factor?: number }) {
  const T = textures()
  const { camera, gl } = useThree()
  const ref = useRef<THREE.Points>(null)
  const S = useMemo(() => {
    const r = rng(777), n = N_SMOKE + N_DUST
    const pos = new Float32Array(n * 3), vel = new Float32Array(n * 3), size = new Float32Array(n), alpha = new Float32Array(n), col = new Float32Array(n * 3), ph = new Float32Array(n)
    const pockets = Array.from({ length: 7 }, () => [(r() - 0.5) * 56, (r() - 0.5) * 56] as const)
    for (let i = 0; i < N_SMOKE; i++) {
      const dense = i < 40, p = pockets[i % pockets.length]
      pos[i * 3] = dense ? p[0] + (r() - 0.5) * 7 : (r() - 0.5) * 60
      pos[i * 3 + 1] = 2.3 + r() * 1.5
      pos[i * 3 + 2] = dense ? p[1] + (r() - 0.5) * 7 : (r() - 0.5) * 60
      vel[i * 3] = (r() - 0.5) * 0.3; vel[i * 3 + 1] = (r() - 0.5) * 0.03; vel[i * 3 + 2] = (r() - 0.5) * 0.3
      size[i] = dense ? 7 + r() * 4 : 6 + r() * 3; alpha[i] = dense ? 0.05 + r() * 0.04 : 0.025
      col.set([0.45, 0.38, 0.6], i * 3)
    }
    for (let i = N_SMOKE; i < n; i++) {
      pos[i * 3] = (r() - 0.5) * 24; pos[i * 3 + 1] = 0.3 + r() * 3.4; pos[i * 3 + 2] = (r() - 0.5) * 24
      size[i] = 0.1; alpha[i] = 0.5; col.set([1, 0.9, 0.72], i * 3); ph[i] = r() * 6.28
    }
    return { n, pos, vel, size, alpha, col, ph }
  }, [])
  const mat = useMemo(() => new THREE.ShaderMaterial({
    uniforms: { uMap: { value: T.radial }, uScale: { value: 400 } },
    vertexShader: `attribute float aSize; attribute float aAlpha; attribute vec3 aColor; uniform float uScale; varying float vA; varying vec3 vC;
      void main() { vec4 mv = modelViewMatrix * vec4(position, 1.0); gl_Position = projectionMatrix * mv; gl_PointSize = aSize * uScale / max(0.1, -mv.z); vA = aAlpha; vC = aColor; }`,
    fragmentShader: `uniform sampler2D uMap; varying float vA; varying vec3 vC;
      void main() { float a = texture2D(uMap, gl_PointCoord).a; gl_FragColor = vec4(vC * a * vA * 1.0, a * vA); }`,
    transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
  }), [T])
  useEffect(() => () => mat.dispose(), [mat])
  useEffect(() => { ref.current?.geometry.setDrawRange(0, particleCount(S.n, factor)) }, [S, factor])
  useFrame(({ clock }, dtRaw) => {
    const dt = Math.min(dtRaw, 1 / 30), t = clock.elapsedTime, p = S.pos, v = S.vel
    const cx = camera.position.x, cz = camera.position.z
    for (let i = 0; i < N_SMOKE; i++) {
      for (let a = 0; a < 3; a++) p[i * 3 + a] += v[i * 3 + a] * dt
      if (p[i * 3 + 1] > 3.9 || p[i * 3 + 1] < 2.3) v[i * 3 + 1] *= -1
      if (p[i * 3] - cx > 30) p[i * 3] -= 60; else if (p[i * 3] - cx < -30) p[i * 3] += 60
      if (p[i * 3 + 2] - cz > 30) p[i * 3 + 2] -= 60; else if (p[i * 3 + 2] - cz < -30) p[i * 3 + 2] += 60
    }
    for (let i = N_SMOKE; i < S.n; i++) {
      p[i * 3] += Math.sin(t * 0.3 + S.ph[i]) * 0.08 * dt; p[i * 3 + 1] += Math.cos(t * 0.2 + S.ph[i]) * 0.05 * dt - 0.015 * dt; p[i * 3 + 2] += Math.cos(t * 0.25 + S.ph[i]) * 0.08 * dt
      if (p[i * 3 + 1] < 0.2) p[i * 3 + 1] = 3.6
      if (p[i * 3] - cx > 12) p[i * 3] -= 24; else if (p[i * 3] - cx < -12) p[i * 3] += 24
      if (p[i * 3 + 2] - cz > 12) p[i * 3 + 2] -= 24; else if (p[i * 3 + 2] - cz < -12) p[i * 3 + 2] += 24
    }
    const g = ref.current!.geometry
    g.attributes.position.needsUpdate = true
    mat.uniforms.uScale.value = gl.domElement.height * 0.5 / Math.tan((((camera as THREE.PerspectiveCamera).fov) * Math.PI) / 360)
  })
  return (
    <points ref={ref} frustumCulled={false} renderOrder={6} material={mat}>
      <bufferGeometry>
        <bufferAttribute attach="attributes-position" args={[S.pos, 3]} />
        <bufferAttribute attach="attributes-aSize" args={[S.size, 1]} />
        <bufferAttribute attach="attributes-aAlpha" args={[S.alpha, 1]} />
        <bufferAttribute attach="attributes-aColor" args={[S.col, 3]} />
      </bufferGeometry>
    </points>
  )
}

// ---------------------------------------------------------------- real lights: hemisphere (very dim) + 2 player-following point lights
const WARM = new THREE.Color('#ffe6c4')
export function Lights({ world }: { world: World }) {
  const { camera } = useThree()
  const refs = useRef<(THREE.PointLight | null)[]>([null, null])
  const anchors = useMemo(() => {
    const a: { p: THREE.Vector3; c: THREE.Color }[] = []
    a.push({ p: new THREE.Vector3(-4.2, 3.5, 3.6), c: new THREE.Color('#ffd9a8') }, { p: new THREE.Vector3(4.2, 3.5, 3.6), c: new THREE.Color('#ffd9a8') }, { p: new THREE.Vector3(-9, 3.5, 3.6), c: new THREE.Color('#ffd9a8') }, { p: new THREE.Vector3(9, 3.5, 3.6), c: new THREE.Color('#ffd9a8') })
    for (let z = 10; z < world.L - 1; z += 7) a.push({ p: new THREE.Vector3(0, 3.5, z), c: new THREE.Color('#ffd9a8') })
    for (const q of world.aisles) for (let x = CONC + 2.5; x < CONC + q.len - 1; x += 7) a.push({ p: new THREE.Vector3(q.side * x, 3.5, q.zc), c: new THREE.Color(q.color) })
    return a
  }, [world])
  const st = useRef({ acc: 9, i0: 0, i1: 1 })
  useFrame((_, dtRaw) => {
    const dt = Math.min(dtRaw, 1 / 30), s = st.current
    s.acc += dt
    if (s.acc > 0.35) {
      s.acc = 0
      let b0 = 1e9, b1 = 1e9
      for (let i = 0; i < anchors.length; i++) {
        const d = anchors[i].p.distanceToSquared(camera.position)
        if (d < b0) { b1 = b0; s.i1 = s.i0; b0 = d; s.i0 = i } else if (d < b1) { b1 = d; s.i1 = i }
      }
    }
    const k = 1 - Math.exp(-2.5 * dt)
    for (let n = 0; n < 2; n++) {
      const l = refs.current[n]
      if (!l) continue
      const a = anchors[n === 0 ? s.i0 : s.i1]
      if (l.intensity === 0) l.position.copy(a.p); else l.position.lerp(a.p, k)
      l.color.copy(a.c).lerp(WARM, 0.45)
      l.intensity = 26 * fx.buzz
    }
  })
  return (
    <>
      <hemisphereLight args={['#8274cc', '#2a1d38', 0.7]} />
      <pointLight ref={(l) => { refs.current[0] = l }} intensity={0} distance={20} decay={1.7} />
      <pointLight ref={(l) => { refs.current[1] = l }} intensity={0} distance={20} decay={1.7} />
    </>
  )
}
