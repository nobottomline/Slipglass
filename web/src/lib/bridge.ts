import type { PageContent, PanelCommand, SettingsCommand } from '../bridge/types'

// A rejected message means the native side went away. Callers treat it as no reply.
export function sendPanel(command: PanelCommand): Promise<unknown> {
  const reply = window.webkit?.messageHandlers?.slipglassPanel?.postMessage(command)
  return reply ? reply.catch(() => undefined) : Promise.resolve(undefined)
}

export function sendSettings(command: SettingsCommand): Promise<unknown> {
  const reply = window.webkit?.messageHandlers?.slipglassSettings?.postMessage(command)
  return reply ? reply.catch(() => undefined) : Promise.resolve(undefined)
}

// True only when Swift confirmed the command. A refusal and a lost bridge both read as false.
export const sendPanelBool = async (command: PanelCommand): Promise<boolean> => await sendPanel(command) === true

export const sendSettingsBool = async (command: SettingsCommand): Promise<boolean> => await sendSettings(command) === true

const isPage = (reply: unknown): reply is PageContent => typeof reply === 'object' && reply !== null &&
  'text' in reply && typeof reply.text === 'string' && 'image' in reply && typeof reply.image === 'string'

// Null when the page is gone or has nothing to show.
export async function openResearchPage(index: number, key: string): Promise<PageContent | null> {
  const reply = await sendPanel({ type: 'research.openPage', index, key })
  return isPage(reply) && (reply.text || reply.image) ? reply : null
}
