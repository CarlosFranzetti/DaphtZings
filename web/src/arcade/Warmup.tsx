import { useEffect } from 'react'
import { useThree } from '@react-three/fiber'
import * as THREE from 'three'

/** Uploads every texture and compiles every shader program once, before the first frame is drawn, so walking never hitches on first use. */
export function Warmup({ onDone }: { onDone: () => void }) {
  const { gl, scene, camera } = useThree()
  useEffect(() => {
    const seen = new Set<THREE.Texture>()
    const take = (v: unknown) => { if (v instanceof THREE.Texture && !seen.has(v)) { seen.add(v); gl.initTexture(v) } }
    scene.traverse((o) => {
      const m = (o as THREE.Mesh).material as THREE.Material | THREE.Material[] | undefined
      for (const mat of Array.isArray(m) ? m : m ? [m] : []) {
        for (const v of Object.values(mat)) take(v)
        const u = (mat as THREE.ShaderMaterial).uniforms
        if (u) for (const k of Object.keys(u)) take(u[k].value)
      }
    })
    take(scene.environment)
    gl.compile(scene, camera)
    const id = window.setTimeout(onDone, 0)
    return () => window.clearTimeout(id)
  }, [gl, scene, camera, onDone])
  return null
}
