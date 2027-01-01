import { AppWindow, CircleCheck, Mic } from 'lucide-react'
import { useState } from 'react'
import type { SettingsState } from '../bridge/types'
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent } from '../components/ui/alert-dialog'
import { Badge } from '../components/ui/badge'
import { Button } from '../components/ui/button'
import { sendSettings } from '../lib/bridge'
import { Row } from './parts'

const Allowed = () =>
  <Badge tone="accent"><CircleCheck size={12} strokeWidth={2} aria-hidden />Allowed</Badge>

const relaunch = () => { void sendSettings({ type: 'relaunchApp' }) }

// A restart drops whatever has not been saved, so it asks first when there is something to lose.
function Restart({ unsaved }: { unsaved: boolean }) {
  const [asking, setAsking] = useState(false)
  return <>
    <Button aria-label="Restart Slipglass" onClick={() => { if (unsaved) setAsking(true); else relaunch() }}>Restart</Button>
    <AlertDialog open={asking} onOpenChange={setAsking}>
      <AlertDialogContent title="Restart without saving?" description="The changes you made in this window are not saved yet.">
        <AlertDialogAction variant="primary" onClick={relaunch}>Restart</AlertDialogAction>
        <AlertDialogCancel>Cancel</AlertDialogCancel>
      </AlertDialogContent>
    </AlertDialog>
  </>
}

export interface ScreenCopy { allowed: string; waiting: string; ask: string }

const SCREEN_CONFIRM = {
  confirming: 'Click Allow in the macOS prompt to finish direct screen and audio access.',
  needsConfirmation: 'macOS needs one more confirmation for direct screen and audio capture.',
}

export function ScreenAccess({ state, copy, unsaved, primary, onRequest }: {
  state: SettingsState
  copy: ScreenCopy
  unsaved: boolean
  primary?: boolean
  onRequest: () => void
}) {
  const waiting = state.screenRequested && !state.screenAllowed
  const confirming = state.screenAllowed && state.screenCaptureStatus === 'confirming'
  const needsConfirm = state.screenAllowed && state.screenCaptureStatus === 'needsConfirmation'
  const ready = state.screenAllowed && !confirming && !needsConfirm
  const detail = ready ? copy.allowed
    : confirming ? SCREEN_CONFIRM.confirming
    : needsConfirm ? SCREEN_CONFIRM.needsConfirmation
    : waiting ? copy.waiting
    : copy.ask
  return <Row testId="screen-access" icon={AppWindow} title="Screen & System Audio" stack={waiting}
    detail={<span role="status">{detail}</span>}>
    {ready ? <Allowed />
      : confirming ? <Button disabled aria-label="Confirming Screen & System Audio access">Confirming…</Button>
      : needsConfirm ? <Button variant={primary ? 'primary' : undefined}
        aria-label="Confirm Screen & System Audio access" onClick={onRequest}>Confirm Access</Button>
      : waiting ? <>
        <Button aria-label="System Settings for Screen & System Audio" onClick={onRequest}>System Settings</Button>
        <Restart unsaved={unsaved} />
      </>
      : <Button variant={primary ? 'primary' : undefined} aria-label="Allow Access to Screen & System Audio" onClick={onRequest}>
        Allow Access
      </Button>}
  </Row>
}

const MIC = {
  allowed: 'Voice dictation is ready in Quick and Research',
  denied: 'Allow Microphone for Slipglass in System Settings',
  notDetermined: 'Dictate follow-up questions in Quick and Research',
}

export function MicAccess({ state: { micStatus }, unsaved, primary }: {
  state: SettingsState
  unsaved: boolean
  primary?: boolean
}) {
  const [asking, setAsking] = useState(false)
  const denied = micStatus === 'denied'
  const label = denied ? 'System Settings' : 'Allow Access'
  const request = () => { void sendSettings({ type: 'requestMicAccess' }) }
  return <>
    <Row testId="mic-access" icon={Mic} title="Microphone" detail={<span role="status">{MIC[micStatus]}</span>}>
      {micStatus === 'allowed' ? <Allowed />
        : <Button variant={primary && micStatus === 'notDetermined' ? 'primary' : undefined}
          aria-label={denied ? `${label} for Microphone` : `${label} to Microphone`}
          onClick={() => { if (denied && unsaved) setAsking(true); else request() }}>{label}</Button>}
    </Row>
    <AlertDialog open={asking} onOpenChange={setAsking}>
      <AlertDialogContent title="Open System Settings without saving?"
        description="Changing Microphone access can restart Slipglass and discard unsaved edits in this window.">
        <AlertDialogAction variant="primary" onClick={request}>Open System Settings</AlertDialogAction>
        <AlertDialogCancel>Cancel</AlertDialogCancel>
      </AlertDialogContent>
    </AlertDialog>
  </>
}
