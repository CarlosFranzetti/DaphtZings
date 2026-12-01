import { Suspense, lazy } from 'react'
import { HashRouter, Route, Routes } from 'react-router-dom'
import { Layout } from './components/Layout'
import { Loading } from './components/Status'
import Flip from './pages/Flip'
import List from './pages/List'
import About from './pages/About'
import NotFound from './pages/NotFound'

const GamePage = lazy(() => import('./pages/Game'))
const Arcade = lazy(() => import('./pages/Arcade'))

export default function App() {
  return (
    <HashRouter>
      <Routes>
        <Route element={<Layout />}>
          <Route index element={<Flip />} />
          <Route path="list" element={<List />} />
          <Route path="arcade" element={<Suspense fallback={<Loading label="Loading arcade" />}><Arcade /></Suspense>} />
          <Route path="game/:id" element={<Suspense fallback={<Loading />}><GamePage /></Suspense>} />
          <Route path="about" element={<About />} />
          <Route path="*" element={<NotFound />} />
        </Route>
      </Routes>
    </HashRouter>
  )
}
