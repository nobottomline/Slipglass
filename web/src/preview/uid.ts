// Browsers offer randomUUID only on https and localhost. The showcase is also opened by LAN address.
export const uid = () => typeof crypto.randomUUID === 'function'
  ? crypto.randomUUID()
  : Array.from(crypto.getRandomValues(new Uint8Array(16)), byte => byte.toString(16).padStart(2, '0')).join('')
