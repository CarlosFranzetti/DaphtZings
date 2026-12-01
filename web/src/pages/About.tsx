const ext = (href: string, label: string) => <a className="text-cyan-300 underline underline-offset-2" href={href} target="_blank" rel="noopener noreferrer">{label}</a>

export default function About() {
  return (
    <div className="mx-auto max-w-3xl px-4 py-10">
      <h1 className="text-4xl">About DaphtZings</h1>
      <div className="mt-5 space-y-4 leading-relaxed text-zinc-300">
        <p>DaphtZings is an archive and front end for laserdisc arcade games: Daphne originals, Singe ports, light-gun titles, remasters and fan-made games. The main product is a macOS app that launches games through Hypseus Singe. This website is the browse-only companion: the same catalog and history, with a flip view, a list and a 3D arcade. It cannot run games.</p>
        <p>The artwork you see here is original and generated procedurally from each title and category. No game images are used.</p>
      </div>
      <section className="glass mt-8 rounded-2xl p-6" aria-labelledby="legal-h">
        <h2 id="legal-h" className="text-xl">Legal note</h2>
        <p className="mt-2 leading-relaxed text-zinc-300">DaphtZings hosts no ROMs and no game video. You supply your own legally obtained files. History text is original writing with sources listed; only short factual data (titles, years, makers) is reproduced. Game names belong to their rights holders.</p>
        <ul className="mt-3 list-disc space-y-1 pl-6 text-zinc-300">
          <li>{ext('https://github.com/DirtBagXon/hypseus-singe', 'Hypseus Singe')}: the emulator (GPL-3)</li>
          <li>{ext('https://github.com/DirtBagXon/hypseus_singe_data', 'hypseus_singe_data')}: scripts, frame files and bezels</li>
        </ul>
      </section>
      <p className="mt-8"><a className="btn btn-primary" href="https://github.com/CarlosFranzetti/DaphtZings" target="_blank" rel="noopener noreferrer">View on GitHub</a></p>
    </div>
  )
}
