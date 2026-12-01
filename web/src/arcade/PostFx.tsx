import { useEffect, useMemo } from 'react'
import { useFrame, useThree } from '@react-three/fiber'
import * as THREE from 'three'
import { rng } from '../lib/art'

/**
 * Cheap "post" look in ONE draw call and no render target: a full-screen triangle drawn last with custom blending
 * out = dst * vignetteGrain + liftedBlack. Vignette is kept narrow so the screens and marquees stay the key light;
 * grain is animated per frame.
 */
export function PostFx() {
  const mat = useMemo(() => new THREE.ShaderMaterial({
    uniforms: { uTime: { value: 0 }, uAspect: { value: 1.6 } },
    vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }',
    fragmentShader: `varying vec2 vUv; uniform float uTime; uniform float uAspect;
      float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
      void main() {
        vec2 p = (vUv - 0.5) * vec2(uAspect, 1.0);
        float d = length(p * vec2(0.62, 1.0));
        float vig = 1.0 - 0.7 * smoothstep(0.32, 0.92, d);
        float n = h(gl_FragCoord.xy + fract(uTime * 3.17) * vec2(171.3, 59.7)) - 0.5;
        float a = clamp(vig * (0.95 + n * 0.1), 0.0, 1.0);
        vec3 lift = vec3(0.007, 0.004, 0.013) * (0.4 + 0.6 * vig);
        gl_FragColor = vec4(lift, a);
      }`,
    transparent: true, depthTest: false, depthWrite: false,
    blending: THREE.CustomBlending, blendEquation: THREE.AddEquation, blendSrc: THREE.OneFactor, blendDst: THREE.SrcAlphaFactor,
    blendSrcAlpha: THREE.ZeroFactor, blendDstAlpha: THREE.OneFactor,
  }), [])
  const geo = useMemo(() => { const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array([-1, -1, 0, 3, -1, 0, -1, 3, 0]), 3)); g.setAttribute('uv', new THREE.BufferAttribute(new Float32Array([0, 0, 2, 0, 0, 2]), 2)); return g }, [])
  const size = useThree((s) => s.size)
  useEffect(() => { mat.uniforms.uAspect.value = size.width / Math.max(1, size.height) }, [mat, size])
  useEffect(() => () => { mat.dispose(); geo.dispose() }, [mat, geo])
  useFrame(({ clock }) => { mat.uniforms.uTime.value = clock.elapsedTime })
  return <mesh geometry={geo} material={mat} frustumCulled={false} renderOrder={1000} />
}

/** Dim image-based lighting from a generated "arcade interior" (fluorescent strips overhead, neon blobs at the horizon). Gives gloss on carpet, tile and plastic. */
export function Env() {
  const { gl, scene } = useThree()
  useEffect(() => {
    const c = document.createElement('canvas'); c.width = 512; c.height = 256
    const x = c.getContext('2d')!, r = rng(4242)
    const g = x.createLinearGradient(0, 0, 0, 256); g.addColorStop(0, '#2a2038'); g.addColorStop(0.5, '#130d20'); g.addColorStop(1, '#06040a')
    x.fillStyle = g; x.fillRect(0, 0, 512, 256)
    x.fillStyle = '#ffeccc'
    for (let i = 0; i < 9; i++) x.fillRect(i * 58 + 8, 26 + (i % 2) * 14, 40, 7) // fluorescent strips
    const neon = ['#22d3ee', '#ff3fb4', '#ffb53a', '#7dff5a', '#8f6bff']
    for (let i = 0; i < 34; i++) {
      const px = r() * 512, py = 100 + r() * 60, w = 8 + r() * 30, h = 6 + r() * 20, col = neon[Math.floor(r() * neon.length)]
      const gr = x.createRadialGradient(px, py, 0, px, py, w * 1.6); gr.addColorStop(0, col); gr.addColorStop(1, 'rgba(0,0,0,0)'); x.fillStyle = gr; x.fillRect(px - w * 2, py - h * 2, w * 4, h * 4)
    }
    const t = new THREE.CanvasTexture(c); t.mapping = THREE.EquirectangularReflectionMapping; t.colorSpace = THREE.SRGBColorSpace
    const pm = new THREE.PMREMGenerator(gl), rt = pm.fromEquirectangular(t)
    scene.environment = rt.texture; scene.environmentIntensity = 0.34
    t.dispose(); pm.dispose()
    return () => { scene.environment = null; rt.dispose() }
  }, [gl, scene])
  return null
}
