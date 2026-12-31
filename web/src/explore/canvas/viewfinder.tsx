import { useState } from 'react'
import { Command } from './controls'
import type { Shot } from './content'
import { ShotArt } from './shots'

export type Aim = 'rest' | 'screen' | 'paste' | 'call' | 'taken'

/** The crop marks move to frame whatever source the pointer or keyboard is on. */
export function Viewfinder({ taken, allowed, onAllow, onScreen, onPaste, onCall }: {
  taken: Shot | null
  allowed: boolean
  onAllow: () => void
  onScreen: () => void
  onPaste: () => void
  onCall: () => void
}) {
  const [aim, setAim] = useState<Aim>('rest')
  const rest = () => setAim('rest')
  return <div className="cv-finder">
    <div className="cv-frame" data-aim={taken ? 'taken' : aim}>
      <i data-corner="tl" /><i data-corner="tr" /><i data-corner="bl" /><i data-corner="br" />
      {taken && <div className="cv-taken"><ShotArt shot={taken} /></div>}
      <div className="cv-prompt" data-hidden={taken ? true : undefined}>
        <h1>Put a problem in view and press <kbd>⌥A</kbd></h1>
        <div className="cv-commands">
          <Command keys="⌥A" onClick={onScreen} onFocus={() => setAim('screen')} onBlur={rest}>Screen</Command>
          <Command keys="⌘V" onClick={onPaste} onFocus={() => setAim('paste')} onBlur={rest}>Paste</Command>
          <Command keys="⌥S" onClick={onCall} onFocus={() => setAim('call')} onBlur={rest}>Call</Command>
        </div>
        <p className="cv-access">{allowed
          ? 'Your window keeps the keyboard. Screen shares don’t show this panel.'
          : <>LumaKey needs permission to see the screen. <button type="button" onClick={onAllow}>Allow access</button></>}</p>
      </div>
    </div>
  </div>
}
