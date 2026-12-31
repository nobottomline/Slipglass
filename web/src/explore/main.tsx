import 'katex/dist/katex.min.css'
import './explore.css'
import { createRoot } from 'react-dom/client'
import { prepareWindow } from '../lib/hooks'
import { ExploreApp } from './explore-app'

prepareWindow()
createRoot(document.getElementById('root')!).render(<ExploreApp />)
