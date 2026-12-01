import { useEffect, useRef } from 'react'
import { useFrame } from '@react-three/fiber'
import { input, type NavApi } from './Walker'
import { AW, BOOTH, CONC, LOBBY, LOBBY_HALF, patronPos, player, type World } from './world'

export function Minimap({ world, navApi }: { world: World; navApi: React.MutableRefObject<NavApi | null> }) {
  const ref = useRef<HTMLCanvasElement>(null)
  const W = 168
  const sc = W / (world.halfW * 2)
  const H = Math.ceil(world.L * sc)
  useEffect(() => {
    const c = ref.current!, x = c.getContext('2d')!
    const px = (wx: number) => (wx + world.halfW) * sc, py = (wz: number) => wz * sc
    // static layer once
    const bg = document.createElement('canvas'); bg.width = W; bg.height = H
    const b = bg.getContext('2d')!
    b.fillStyle = 'rgba(8,8,18,.85)'; b.fillRect(0, 0, W, H)
    b.fillStyle = 'rgba(80,70,140,.35)'; b.fillRect(px(-CONC), 0, CONC * 2 * sc, H); b.fillRect(px(-LOBBY_HALF), 0, LOBBY_HALF * 2 * sc, py(LOBBY))
    for (const a of world.aisles) {
      b.fillStyle = 'rgba(60,55,110,.45)'
      const x0 = a.side > 0 ? px(CONC) : px(-CONC - a.len)
      b.fillRect(x0, py(a.zc - AW), a.len * sc, AW * 2 * sc)
      b.strokeStyle = a.color; b.globalAlpha = 0.5; b.strokeRect(x0, py(a.zc - AW), a.len * sc, AW * 2 * sc); b.globalAlpha = 1
    }
    for (const s of world.slots) { b.fillStyle = s.scheme.b; b.fillRect(px(s.pos.x) - 1, py(s.pos.z) - 1, 2.2, 2.2) }
    b.fillStyle = '#facc15'; b.fillRect(px(BOOTH.x - BOOTH.w / 2), py(0.6), BOOTH.w * sc, 3)
    const id = setInterval(() => { // ~12 Hz: the minimap is a small overview, not part of the render loop
      if (document.hidden) return
      x.drawImage(bg, 0, 0)
      x.fillStyle = '#ffffffaa'
      const pp = patronPos.arr
      for (let i = 0; i < pp.length; i += 2) x.fillRect(px(pp[i]) - 1, py(pp[i + 1]) - 1, 2, 2)
      const ang = Math.atan2(-Math.cos(player.yaw), -Math.sin(player.yaw))
      x.save(); x.translate(px(player.x), py(player.z)); x.rotate(ang)
      x.fillStyle = '#22d3ee'; x.beginPath(); x.moveTo(7, 0); x.lineTo(-4, -4); x.lineTo(-2, 0); x.lineTo(-4, 4); x.closePath(); x.fill(); x.restore()
    }, 83)
    return () => clearInterval(id)
  }, [world, sc, H])
  const click = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const r = e.currentTarget.getBoundingClientRect()
    const wx = ((e.clientX - r.left) / r.width) * W / sc - world.halfW, wz = ((e.clientY - r.top) / r.height) * H / sc
    for (let rad = 0; rad < 6; rad += 0.5) for (let a = 0; a < 12; a++) {
      const tx = wx + Math.cos(a) * rad, tz = wz + Math.sin(a) * rad
      if (world.walkable(tx, tz)) { navApi.current?.glideTo(tx, tz); return }
    }
  }
  return <canvas ref={ref} width={W} height={H} onPointerDown={click} role="img" aria-label="Arcade minimap. Click to walk to a spot." className="pointer-events-auto cursor-pointer rounded-lg border border-white/20 shadow-lg" style={{ width: W, height: H }} />
}

/** Virtual joystick (bottom-left). Writes input.joyX / joyY (y up = forward). */
export function Joystick() {
  const knob = useRef<HTMLDivElement>(null)
  const base = useRef<HTMLDivElement>(null)
  const id = useRef<number | null>(null)
  const R = 48
  const set = (e: React.PointerEvent) => {
    const r = base.current!.getBoundingClientRect()
    let dx = e.clientX - (r.left + r.width / 2), dy = e.clientY - (r.top + r.height / 2)
    const l = Math.hypot(dx, dy)
    if (l > R) { dx = (dx / l) * R; dy = (dy / l) * R }
    input.joyX = dx / R; input.joyY = -dy / R
    knob.current!.style.transform = `translate(${dx}px, ${dy}px)`
  }
  const end = () => { id.current = null; input.joyX = input.joyY = 0; if (knob.current) knob.current.style.transform = 'translate(0,0)' }
  return (
    <div ref={base} role="presentation" aria-label="Movement joystick" className="pointer-events-auto absolute bottom-4 left-4 h-28 w-28 touch-none rounded-full border border-white/25 bg-white/10 backdrop-blur-sm"
      onPointerDown={(e) => { if (id.current !== null) return; id.current = e.pointerId; e.currentTarget.setPointerCapture(e.pointerId); set(e) }}
      onPointerMove={(e) => { if (e.pointerId === id.current) set(e) }} onPointerUp={end} onPointerCancel={end}>
      <div ref={knob} className="pointer-events-none absolute left-1/2 top-1/2 -ml-6 -mt-6 h-12 w-12 rounded-full bg-white/40 shadow-lg" />
    </div>
  )
}

/** Only mounted with ?debug. Updates a DOM node a few times per second. */
export function FpsProbe({ target }: { target: React.RefObject<HTMLDivElement> }) {
  const acc = useRef({ t: 0, n: 0 })
  useFrame(({ gl }, dt) => {
    const a = acc.current
    a.t += dt; a.n++
    if (a.t >= 0.5 && target.current) {
      const i = gl.info
      target.current.textContent = `${Math.round(a.n / a.t)} fps · ${i.render.calls} calls · ${Math.round(i.render.triangles / 1000)}k tris · dpr ${gl.getPixelRatio().toFixed(2)}`
      a.t = 0; a.n = 0
    }
  })
  return null
}
