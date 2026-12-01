import { Link } from 'react-router-dom'

export default function NotFound({ what = 'page' }: { what?: string }) {
  return (
    <div className="mx-auto max-w-lg px-4 py-24 text-center">
      <p className="font-display text-7xl text-fuchsia-400" style={{ textShadow: '0 0 30px #d946ef' }}>404</p>
      <h1 className="mt-2 text-2xl">That {what} is not in the archive</h1>
      <p className="mt-2 text-zinc-400">The disc you are looking for may have been ejected.</p>
      <Link to="/" className="btn btn-primary mt-6">Back to the flip view</Link>
    </div>
  )
}
