import test from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'

const appStore = 'https://apps.apple.com/us/app/tiny-gifs/id6789700899'

function checkProductionConfig(env) {
  return spawnSync('node', ['scripts/check-production-config.mjs'], {
    cwd: new URL('..', import.meta.url),
    env: { ...process.env, KLIPY_API_KEY: '', VITE_INSTALL_URL: '', ...env },
    encoding: 'utf8',
  })
}

test('production config rejects a deployment without a KLIPY key', () => {
  const result = checkProductionConfig({ VITE_INSTALL_URL: appStore })
  assert.notEqual(result.status, 0)
  assert.match(result.stderr, /KLIPY_API_KEY/)
})

test('production config accepts a non-empty KLIPY key without revealing it', () => {
  const result = checkProductionConfig({ KLIPY_API_KEY: 'test-key', VITE_INSTALL_URL: appStore })
  assert.equal(result.status, 0)
  assert.doesNotMatch(`${result.stdout}${result.stderr}`, /test-key/)
})

test('production config requires VITE_INSTALL_URL', () => {
  const result = checkProductionConfig({ KLIPY_API_KEY: 'test-key' })
  assert.notEqual(result.status, 0)
  assert.match(result.stderr, /VITE_INSTALL_URL/)
})

test('production config rejects a TestFlight beta link', () => {
  const result = checkProductionConfig({
    KLIPY_API_KEY: 'test-key',
    VITE_INSTALL_URL: 'https://testflight.apple.com/join/thtzuBek',
  })
  assert.notEqual(result.status, 0)
  assert.match(result.stderr, /TestFlight/)
})

test('production config rejects a non-https install URL', () => {
  const result = checkProductionConfig({
    KLIPY_API_KEY: 'test-key',
    VITE_INSTALL_URL: 'http://example.com/tiny-gifs',
  })
  assert.notEqual(result.status, 0)
  assert.match(result.stderr, /https/)
})

test('production config accepts a non-TestFlight https override', () => {
  const result = checkProductionConfig({
    KLIPY_API_KEY: 'test-key',
    VITE_INSTALL_URL: 'https://example.com/tiny-gifs-override',
  })
  assert.equal(result.status, 0)
})
