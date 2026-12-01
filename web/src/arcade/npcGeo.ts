import * as THREE from 'three'

/** One cross-section of a lofted limb or torso: height, half extents (x, z) and an optional centre offset. */
export interface Ring { y: number; a: number; b: number; cx?: number; cz?: number }

/**
 * Loft a tube through elliptical rings (bottom to top). u runs round the tube with the front (+z) at u = 0.5 and the back seam
 * at u = 0 / 1; v is 1 at the top ring and 0 at the bottom. Normals are analytic (finite differences along u and v), so the seam is smooth.
 * `e` > 2 squares the section a little (shoulders, chest). A ring with a = b = 0 closes the end.
 */
export function loft(rings: Ring[], seg = 14, e = 2): THREE.BufferGeometry {
  const n = rings.length, nu = seg + 1
  const pos = new Float32Array(n * nu * 3), uv = new Float32Array(n * nu * 2), nor = new Float32Array(n * nu * 3)
  const sc = (t: number) => { const s = Math.sin(t), c = Math.cos(t); return [Math.sign(s) * Math.pow(Math.abs(s), 2 / e), Math.sign(c) * Math.pow(Math.abs(c), 2 / e)] }
  const P = (i: number, j: number, out: number[]) => {
    const r = rings[i], th = ((((j % seg) + seg) % seg) / seg - 0.5) * Math.PI * 2, [sx, cz] = sc(th)
    out[0] = (r.cx ?? 0) + r.a * sx; out[1] = r.y; out[2] = (r.cz ?? 0) + r.b * cz
  }
  const p0 = [0, 0, 0], p1 = [0, 0, 0], p2 = [0, 0, 0], p3 = [0, 0, 0]
  for (let i = 0; i < n; i++) for (let j = 0; j < nu; j++) {
    const k = i * nu + j
    P(i, j, p0); pos.set(p0, k * 3); uv[k * 2] = j / seg; uv[k * 2 + 1] = (rings[i].y - rings[0].y) / (rings[n - 1].y - rings[0].y || 1)
    P(i, j + 1, p1); P(i, j - 1, p2)
    const ia = Math.min(n - 1, i + 1), ib = Math.max(0, i - 1)
    P(ia, j, p3); const up = [p3[0], p3[1], p3[2]]; P(ib, j, p3)
    const du = [p1[0] - p2[0], p1[1] - p2[1], p1[2] - p2[2]], dv = [up[0] - p3[0], up[1] - p3[1], up[2] - p3[2]]
    // outward normal = du x dv (u runs toward +x at the front, v runs up)
    let nx = du[1] * dv[2] - du[2] * dv[1], ny = du[2] * dv[0] - du[0] * dv[2], nz = du[0] * dv[1] - du[1] * dv[0]
    const l = Math.hypot(nx, ny, nz)
    if (l < 1e-9) { nx = 0; ny = i === 0 ? -1 : 1; nz = 0 } else { nx /= l; ny /= l; nz /= l }
    nor[k * 3] = nx; nor[k * 3 + 1] = ny; nor[k * 3 + 2] = nz
  }
  const idx: number[] = []
  for (let i = 0; i < n - 1; i++) for (let j = 0; j < seg; j++) {
    const a = i * nu + j, b = a + 1, c = a + nu, d = c + 1
    idx.push(a, b, c, b, d, c) // winding fixed below by the orientation test
  }
  const g = new THREE.BufferGeometry()
  g.setAttribute('position', new THREE.BufferAttribute(pos, 3)); g.setAttribute('normal', new THREE.BufferAttribute(nor, 3)); g.setAttribute('uv', new THREE.BufferAttribute(uv, 2))
  g.setIndex(idx)
  // make triangle winding agree with the stored normals
  const ia = g.index!.array as unknown as number[]
  for (let t = 0; t < ia.length; t += 3) {
    const A = ia[t] * 3, B = ia[t + 1] * 3, C = ia[t + 2] * 3
    const e1 = [pos[B] - pos[A], pos[B + 1] - pos[A + 1], pos[B + 2] - pos[A + 2]], e2 = [pos[C] - pos[A], pos[C + 1] - pos[A + 1], pos[C + 2] - pos[A + 2]]
    const fx = e1[1] * e2[2] - e1[2] * e2[1], fy = e1[2] * e2[0] - e1[0] * e2[2], fz = e1[0] * e2[1] - e1[1] * e2[0]
    if (fx * (nor[A] + nor[B] + nor[C]) + fy * (nor[A + 1] + nor[B + 1] + nor[C + 1]) + fz * (nor[A + 2] + nor[B + 2] + nor[C + 2]) < 0) { const tmp = ia[t + 1]; ia[t + 1] = ia[t + 2]; ia[t + 2] = tmp }
  }
  return g
}

/** Head with a jaw: an ellipsoid whose lower half tapers to a chin and whose face is slightly flattened. Front is +z, u = 0.5 at the face. */
export function headGeo(hx: number, hy: number, hz: number): THREE.BufferGeometry {
  const g = new THREE.SphereGeometry(1, 28, 18)
  g.rotateY(-Math.PI / 2)
  const p = g.attributes.position
  for (let i = 0; i < p.count; i++) {
    let x = p.getX(i), y = p.getY(i), z = p.getZ(i)
    if (y < 0) { const k = -y; x *= 1 - 0.3 * k * k; z *= 1 - 0.12 * k; if (k > 0.55) z -= (k - 0.55) * 0.06 } // jaw narrows toward the chin
    if (z > 0 && y > -0.5 && y < 0.65) z *= 1 - 0.1 * (1 - Math.abs(x)) // flat-ish face plane
    p.setXYZ(i, x * hx, y * hy, z * hz)
  }
  g.computeVertexNormals()
  // seam normals: average the duplicated u = 0 / 1 columns so lighting stays continuous
  const n = g.attributes.normal, uv = g.attributes.uv, key = (x: number, y: number, z: number) => `${x.toFixed(5)},${y.toFixed(5)},${z.toFixed(5)}`
  const acc = new Map<string, number[]>()
  for (let i = 0; i < p.count; i++) { const k = key(p.getX(i), p.getY(i), p.getZ(i)); (acc.get(k) ?? acc.set(k, []).get(k)!).push(i) }
  void uv
  for (const ids of acc.values()) if (ids.length > 1) { let x = 0, y = 0, z = 0; ids.forEach((i) => { x += n.getX(i); y += n.getY(i); z += n.getZ(i) }); const l = Math.hypot(x, y, z) || 1; ids.forEach((i) => n.setXYZ(i, x / l, y / l, z / l)) }
  return g
}
