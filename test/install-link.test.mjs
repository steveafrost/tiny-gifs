import test from 'node:test'
import assert from 'node:assert/strict'
import { isBetaInstallUrl, resolveInstallUrl } from '../src/lib/installUrl.js'

const appStore = 'https://apps.apple.com/us/app/tiny-gifs/id6789700899'

test('install URL keeps the App Store destination and any valid https override', () => {
  assert.equal(resolveInstallUrl(appStore), appStore)
  assert.equal(resolveInstallUrl(`  ${appStore}  `), appStore)
  assert.equal(resolveInstallUrl('https://example.com/tiny-gifs-override'), 'https://example.com/tiny-gifs-override')
})

test('install URL rejects missing, malformed and non-web values', () => {
  for (const value of [undefined, '', '   ', 'not-a-url', 'javascript:alert(1)', 'file:///tmp/index.html']) {
    assert.equal(resolveInstallUrl(value), null)
  }
})

test('TestFlight beta invites are recognized', () => {
  assert.equal(isBetaInstallUrl('https://testflight.apple.com/join/thtzuBek'), true)
  assert.equal(isBetaInstallUrl('https://beta.testflight.apple.com/join/abc'), true)
  assert.equal(isBetaInstallUrl(appStore), false)
  assert.equal(isBetaInstallUrl('https://example.com'), false)
  assert.equal(isBetaInstallUrl('not-a-url'), false)
})
