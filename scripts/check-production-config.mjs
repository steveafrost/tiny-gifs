import { isBetaInstallUrl, resolveInstallUrl } from '../src/lib/installUrl.js'

const required = ['KLIPY_API_KEY', 'VITE_INSTALL_URL']
const missing = required.filter((name) => !process.env[name]?.trim())

if (missing.length) {
  console.error(`Production build requires: ${missing.join(', ')}`)
  process.exit(1)
}

const installUrl = resolveInstallUrl(process.env.VITE_INSTALL_URL)
if (!installUrl || !installUrl.startsWith('https://')) {
  console.error('Production VITE_INSTALL_URL must be a valid https URL.')
  process.exit(1)
}
if (isBetaInstallUrl(installUrl)) {
  console.error('Production VITE_INSTALL_URL must point to the public App Store listing, not a TestFlight beta link.')
  process.exit(1)
}

console.log('Production GIF configuration and install destination are present.')
