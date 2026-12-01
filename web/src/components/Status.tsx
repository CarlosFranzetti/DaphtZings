export function Loading({ label = 'Loading' }: { label?: string }) {
  return <div role="status" className="grid place-items-center py-24 text-zinc-400"><span className="animate-pulse font-display text-lg">{label}…</span></div>
}
export function ErrorBox({ message }: { message: string }) {
  return <div role="alert" className="mx-auto my-16 max-w-md rounded-xl border border-rose-500/40 bg-rose-500/10 p-6 text-rose-200">Could not load the catalog: {message}</div>
}
