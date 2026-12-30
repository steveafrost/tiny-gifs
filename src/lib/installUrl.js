export function isSafeInstallUrl(value) {
  if (!value) return false
  try {
    const url = new URL(value.trim())
    return url.protocol === 'https:' || url.protocol === 'http:'
  } catch {
    return false
  }
}

export function isBetaInstallUrl(value) {
  if (!value) return false
  try {
    const url = new URL(value.trim())
    return url.hostname === 'testflight.apple.com' || url.hostname.endsWith('.testflight.apple.com')
  } catch {
    return false
  }
}

export function resolveInstallUrl(configuredUrl) {
  const value = configuredUrl?.trim()
  return isSafeInstallUrl(value) ? value : null
}
