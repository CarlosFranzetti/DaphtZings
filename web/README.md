# DaphtZings web

Browse-only companion to the DaphtZings macOS app: flip view, list, 3D arcade (react-three-fiber) and game pages. Vite + React 18 + TypeScript + Tailwind 3, HashRouter, static build.

## Develop

```sh
npm install
npm run dev      # predev copies ../data into public/data
npm test         # vitest
npm run build    # prebuild copies data, then tsc + vite build -> dist/
npm run preview
```

Data comes from `../data/catalog.json` and `../data/history/*.md`; `scripts/copy-data.mjs` copies them to `public/data/` (gitignored) and writes `history-index.json`. Missing history files are handled gracefully.

## Deploy (Vercel)

Import the repo, set **Root Directory** to `web`. `vercel.json` sets framework `vite`, build `npm run build`, output `dist`. No server, no env vars. Routes use the hash router, so no rewrites are needed.
