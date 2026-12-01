import { useEffect, useMemo, useRef } from 'react'
import { useFrame, useThree } from '@react-three/fiber'
import * as THREE from 'three'
import { MOVE, accelerateToward, applyFriction, createKeys, glideSteer, keyActive, keyClear, keyCodeOf, keyDown, keyTick, keyUp, moveWithCollision, steer, stepBob, stepYaw, wrapPi, type Glide } from './movement'
import { CONC, LOBBY, PICK_DIST, PITCH, player, type Slot, type World } from './world'
import { WATCH, lerpPose, makePose, ndcToRect, screenCorners, screenFrame, watchPose, type PxRect, type ScreenFrame } from './watch'

/** Watch-mode camera state: idle, easing in to the screen, parked in front of it, or easing back out. */
export type WatchPhase = 'idle' | 'in' | 'on' | 'out'
export interface WatchApi {
  enter: (slot: Slot) => void
  exit: () => void
  /** The cabinet screen's projected rectangle in CSS px of the 3D view (valid while parked). */
  rect: () => PxRect | null
  phase: () => WatchPhase
}
export interface NavApi { glideTo: (x: number, z: number, finalYaw?: number | null) => void; watch: WatchApi }

const isOn = (c: string) => keyActive(kb, c) // hoisted: no closure allocated per frame
/** Shared input state: keys, virtual joystick (y up = forward) and accumulated drag-turn. */
const kb = createKeys()
export const input = { kb, keys: kb.held, joyX: 0, joyY: 0, dyaw: 0, dragging: false, lastDrag: -10 }

export function Walker({ world, navApi, onNear, onOpen, onWatch }: { world: World; navApi: React.MutableRefObject<NavApi | null>; onNear: (s: Slot | null) => void; onOpen: (s: Slot) => void; onWatch: (p: WatchPhase) => void }) {
  const { camera, gl, size } = useThree()
  const glide = useRef<Glide | null>(null)
  const nearest = useRef<Slot | null>(null)
  const lastId = useRef<string | null>(null)
  const tick = useRef(9)
  const dragVel = useRef(0)
  const onWatchRef = useRef(onWatch)
  onWatchRef.current = onWatch
  // watch mode: everything is preallocated, so the render loop never allocates
  const W = useMemo(() => ({
    phase: 'idle' as WatchPhase, t: 0, frame: null as ScreenFrame | null,
    from: makePose(), to: makePose(), rest: makePose(), cur: makePose(),
    corners: new Float32Array(12), ndc: new Float32Array(8), v: new THREE.Vector3(),
  }), [])
  const sizeRef = useRef(size)
  sizeRef.current = size

  // keep a comfortable horizontal field of view in portrait
  useEffect(() => {
    const cam = camera as THREE.PerspectiveCamera
    const aspect = size.width / Math.max(1, size.height)
    const hf = (78 * Math.PI) / 180
    cam.fov = Math.min(100, Math.max(70, (2 * Math.atan(Math.tan(hf / 2) / aspect) * 180) / Math.PI))
    cam.updateProjectionMatrix()
  }, [camera, size])

  useEffect(() => {
    camera.rotation.order = 'YXZ'
    const P = player
    P.x = 0; P.z = 1.2; P.yaw = P.yawTarget = Math.PI; P.vx = P.vz = P.yawVel = 0
    const at = new URLSearchParams(window.location.search).get('at') // debug: ?debug&at=x,z,yaw
    if (at && window.location.search.includes('debug')) { const [ax, az, ay] = at.split(',').map(Number); P.x = ax; P.z = az; P.yaw = P.yawTarget = ay ?? Math.PI }
    camera.position.set(P.x, MOVE.EYE, P.z)
    const el = gl.domElement
    const typing = (e: KeyboardEvent) => { const t = e.target as HTMLElement | null; return !!t?.closest?.('input,textarea,select,[contenteditable="true"]') }
    const dn = (e: KeyboardEvent) => {
      if (e.ctrlKey || e.metaKey || e.altKey || typing(e)) return
      const c = keyCodeOf(e); if (!c) return
      keyDown(kb, c, performance.now())
      if (c.startsWith('Arrow')) e.preventDefault()
    }
    const up = (e: KeyboardEvent) => { const c = keyCodeOf(e); if (c) keyUp(kb, c, performance.now()) }
    let drag: { id: number; x: number; moved: number } | null = null
    const pd = (e: PointerEvent) => {
      if (drag || W.phase !== 'idle') return
      const r = el.getBoundingClientRect()
      if (e.pointerType === 'touch' && e.clientX < r.left + r.width / 2) return // left half belongs to the joystick
      drag = { id: e.pointerId, x: e.clientX, moved: 0 }; input.dragging = true
      const ae = document.activeElement as HTMLElement | null; if (ae && ae !== document.body && ae.closest?.('select,input,textarea,button')) ae.blur() // keys must reach the scene after a click on the canvas
      el.setPointerCapture?.(e.pointerId)
    }
    const pm = (e: PointerEvent) => {
      if (!drag || e.pointerId !== drag.id) return
      const cam = camera as THREE.PerspectiveCamera
      const hFov = 2 * Math.atan(Math.tan((cam.fov * Math.PI) / 360) * cam.aspect)
      const sens = (hFov / Math.max(1, el.clientWidth)) * (e.pointerType === 'touch' ? 1.25 : 0.9) // radians per pixel, scales with FOV and viewport
      const dx = e.clientX - drag.x; drag.x = e.clientX; drag.moved += Math.abs(dx)
      input.dyaw -= dx * sens
    }
    const pu = (e: PointerEvent) => {
      if (!drag || e.pointerId !== drag.id) return
      if (drag.moved < 6 && nearest.current) onOpen(nearest.current)
      drag = null; input.dragging = false
    }
    const blur = () => { keyClear(kb) }
    window.addEventListener('keydown', dn); window.addEventListener('keyup', up); window.addEventListener('blur', blur); document.addEventListener('visibilitychange', blur)
    el.addEventListener('pointerdown', pd); el.addEventListener('pointermove', pm); el.addEventListener('pointerup', pu); el.addEventListener('pointercancel', pu)
    return () => {
      window.removeEventListener('keydown', dn); window.removeEventListener('keyup', up); window.removeEventListener('blur', blur); document.removeEventListener('visibilitychange', blur)
      el.removeEventListener('pointerdown', pd); el.removeEventListener('pointermove', pm); el.removeEventListener('pointerup', pu); el.removeEventListener('pointercancel', pu)
    }
  }, [camera, gl, onOpen, W])

  const nav = useMemo(() => {
    const aisleAt = (x: number, z: number) => world.aisles.filter((a) => a.side === Math.sign(x)).sort((p, q) => Math.abs(p.zc - z) - Math.abs(q.zc - z))[0]
    const toConc = (x: number, z: number): number[] => {
      if (Math.abs(x) < CONC) return []
      if (z < LOBBY) return [0, z]
      const a = aisleAt(x, z)
      return a ? [x, a.zc, 0, a.zc] : [0, z]
    }
    return (x: number, z: number, finalYaw: number | null = null) => {
      const sameAisle = Math.abs(player.x) > CONC && Math.abs(x) > CONC && aisleAt(player.x, player.z) === aisleAt(x, z)
      const to = toConc(x, z), rev: number[] = []
      for (let i = to.length - 2; i >= 0; i -= 2) rev.push(to[i], to[i + 1])
      const pts = sameAisle ? [x, z] : [...toConc(player.x, player.z), ...rev, x, z]
      glide.current = { pts, i: 0, finalYaw, arrived: false }
    }
  }, [world])
  const watchApi = useMemo<WatchApi>(() => ({
    enter: (slot) => {
      if (W.phase !== 'idle') return
      const P = player, cam = camera
      // park the player exactly where they stand; the rest pose is where the camera eases back to
      W.rest.x = P.x; W.rest.z = P.z; W.rest.eye = MOVE.EYE; W.rest.yaw = P.yaw; W.rest.pitch = PITCH; W.rest.roll = 0
      W.from.x = cam.position.x; W.from.z = cam.position.z; W.from.eye = cam.position.y; W.from.yaw = P.yaw; W.from.pitch = PITCH; W.from.roll = cam.rotation.z
      P.vx = P.vz = P.yawVel = 0; P.yawTarget = P.yaw; P.bobAmp = P.bobX = P.bobY = P.roll = P.lean = 0
      glide.current = null; dragVel.current = 0; input.dyaw = 0; input.joyX = input.joyY = 0; input.dragging = false
      keyClear(kb)
      W.frame = screenFrame(slot.spec.kind, slot.spec.s, slot.pos.x, slot.pos.z, slot.rotY)
      watchPose(W.frame, WATCH.DIST, W.to)
      W.t = 0; W.phase = 'in'
    },
    exit: () => {
      if (W.phase !== 'in' && W.phase !== 'on') return
      W.from.x = W.cur.x = camera.position.x; W.from.z = W.cur.z = camera.position.z; W.from.eye = W.cur.eye = camera.position.y
      W.from.yaw = W.cur.yaw = camera.rotation.y; W.from.pitch = W.cur.pitch = camera.rotation.x; W.from.roll = W.cur.roll = camera.rotation.z
      W.t = 0; W.phase = 'out'
    },
    phase: () => W.phase,
    rect: () => {
      if (W.phase !== 'on' || !W.frame) return null
      camera.updateMatrixWorld(true)
      screenCorners(W.frame, W.corners)
      for (let i = 0; i < 4; i++) { W.v.set(W.corners[i * 3], W.corners[i * 3 + 1], W.corners[i * 3 + 2]).project(camera); W.ndc[i * 2] = W.v.x; W.ndc[i * 2 + 1] = W.v.y }
      return ndcToRect(W.ndc, 4, sizeRef.current.width, sizeRef.current.height)
    },
  }), [W, camera])
  useEffect(() => { navApi.current = { glideTo: nav, watch: watchApi }; return () => { navApi.current = null } }, [nav, navApi, watchApi])

  useFrame(({ clock }, dtRaw) => {
    if (W.phase !== 'idle') { // watch mode: a plain eased straight zoom; no walking, bob, sway or roll; input is ignored
      if (W.phase === 'on') return // parked: the camera stays perfectly still
      W.t += Math.min(dtRaw, 0.25) // wall-clock: the zoom lasts 0.65 s even on a slow device
      const done = W.t >= WATCH.DURATION
      const goingIn = W.phase === 'in'
      lerpPose(W.from, goingIn ? W.to : W.rest, done ? 1 : W.t / WATCH.DURATION, W.cur)
      camera.position.set(W.cur.x, W.cur.eye, W.cur.z)
      camera.rotation.set(W.cur.pitch, W.cur.yaw, W.cur.roll)
      if (done) {
        W.phase = goingIn ? 'on' : 'idle'
        if (!goingIn) { keyClear(kb); input.dyaw = 0; tick.current = 9 }
        onWatchRef.current(W.phase)
      }
      return
    }
    const dt = Math.min(dtRaw, MOVE.DT_MAX), P = player, k = input.keys
    const turnKey = (isOn('ArrowLeft') || isOn('KeyQ') ? 1 : 0) - (isOn('ArrowRight') || isOn('KeyE') ? 1 : 0)
    let fwd = (isOn('KeyW') || isOn('ArrowUp') ? 1 : 0) - (isOn('KeyS') || isOn('ArrowDown') ? 1 : 0)
    let str = (isOn('KeyD') ? 1 : 0) - (isOn('KeyA') ? 1 : 0)
    keyTick(kb, dt) // tap time is spent in simulated seconds, so a short press moves the same distance at any frame rate
    const joyMag = Math.hypot(input.joyX, input.joyY)
    if (joyMag > 0.12) { fwd += input.joyY; str += input.joyX }
    const g = glide.current
    if (g && (fwd !== 0 || str !== 0)) glide.current = null

    // --- yaw: drag/keys move the target; a critically damped spring follows it (inertia), drag velocity coasts on release
    const now = clock.elapsedTime
    if (input.dyaw !== 0) { P.yawTarget += input.dyaw; dragVel.current += (input.dyaw / dt - dragVel.current) * 0.4; input.dyaw = 0; input.lastDrag = now }
    else if (!input.dragging) { P.yawTarget += dragVel.current * dt; dragVel.current *= Math.exp(-5 * dt) }
    else dragVel.current *= Math.exp(-12 * dt)
    P.yawTarget += turnKey * MOVE.TURN_RATE * dt

    const gl_ = glide.current
    if (gl_) {
      glideSteer(P, gl_)
      if (gl_.arrived) {
        applyFriction(P, dt)
        if (gl_.finalYaw !== null) P.yawTarget = P.yaw + wrapPi(gl_.finalYaw - P.yaw)
        if (Math.hypot(P.vx, P.vz) < 0.05 && (gl_.finalYaw === null || Math.abs(wrapPi(P.yaw - P.yawTarget)) < 0.03)) glide.current = null
      } else {
        accelerateToward(P, steer.tx, steer.tz, dt)
        if (now - input.lastDrag > 1.2 && Math.hypot(P.vx, P.vz) > 0.4) P.yawTarget = P.yaw + wrapPi(Math.atan2(-P.vx, -P.vz) - P.yaw)
      }
    } else {
      const wl = Math.hypot(fwd, str)
      if (wl > 0.001) {
        const sc = Math.min(1, wl) / wl
        fwd *= sc; str *= sc
        const sy = Math.sin(P.yaw), cy = Math.cos(P.yaw)
        const mag = Math.min(1, wl), speed = MOVE.SPEED * (joyMag > 0.12 && !k.size && kb.budget.size === 0 ? Math.min(1, mag / 0.7) : 1)
        const nx = (-sy * fwd + cy * str) / mag, nz = (-cy * fwd - sy * str) / mag
        accelerateToward(P, nx * speed, nz * speed, dt)
      } else applyFriction(P, dt)
    }
    stepYaw(P, dt)
    moveWithCollision(P, dt, world.walkable)
    stepBob(P, dt)

    const sy = Math.sin(P.yaw), cy = Math.cos(P.yaw)
    camera.position.set(P.x + cy * P.bobX, MOVE.EYE + P.bobY, P.z - sy * P.bobX)
    camera.rotation.set(PITCH, P.yaw, P.roll)

    tick.current += dt
    if (tick.current < 0.1) return
    tick.current = 0
    const fx_ = -sy, fz_ = -cy
    let best: Slot | null = null, bd = PICK_DIST
    const sl = world.slots
    for (let i = 0; i < sl.length; i++) {
      const s = sl[i], ox = s.pos.x - P.x, oz = s.pos.z - P.z, d = Math.hypot(ox, oz)
      if (d < bd && (ox * fx_ + oz * fz_) / (d || 1) > 0.4) { bd = d; best = s }
    }
    nearest.current = best
    const id = best ? best.game.id : null
    if (id !== lastId.current) { lastId.current = id; onNear(best) }
  })
  return null
}
