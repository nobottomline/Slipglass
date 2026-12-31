import './preview.css'
import { createRoot } from 'react-dom/client'
import { TooltipProvider } from '../components/ui/tooltip'
import { prepareWindow } from '../lib/hooks'
import { ShowcaseApp } from './showcase-app'

prepareWindow()
createRoot(document.getElementById('root')!).render(<TooltipProvider><ShowcaseApp /></TooltipProvider>)
