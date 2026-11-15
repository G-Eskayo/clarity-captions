import { test } from 'node:test'
import assert from 'node:assert/strict'
import { writeFileSync, mkdtempSync, rmSync } from 'fs'
import { execFileSync } from 'child_process'
import path from 'path'

test('matches when manifest and resolved versions are the same', () => {
  const dir = mkdtempSync()
  try {
    writeFileSync(path.join(dir, 'Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'workspace-state.json'), JSON.stringify({
      object: {
        pins: [{
          identity: 'fluidaudio',
          state: { checkoutState: { version: '0.17.5' } }
        }]
      }
    }, null, 2))
    execFileSync('node', [path.resolve('./scripts/check-fluidaudio-resolution.mjs'),
      path.join(dir, 'workspace-state.json'), path.join(dir, 'Package.swift')], { cwd: dir })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('detects when manifest pins higher version than resolved', () => {
  const dir = mkdtempSync()
  try {
    writeFileSync(path.join(dir, 'Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.6"),
  ]
)`)
    writeFileSync(path.join(dir, 'workspace-state.json'), JSON.stringify({
      object: {
        pins: [{
          identity: 'fluidaudio',
          state: { checkoutState: { version: '0.17.5' } }
        }]
      }
    }, null, 2))
    assert.throws(
      () => execFileSync('node', [path.resolve('./scripts/check-fluidaudio-resolution.mjs'),
        path.join(dir, 'workspace-state.json'), path.join(dir, 'Package.swift')],
        { cwd: dir, encoding: 'utf8' }),
      /0.17.6.*0.17.5|mismatch/i,
      'Should detect version mismatch'
    )
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('detects when manifest pins lower version than resolved', () => {
  const dir = mkdtempSync()
  try {
    writeFileSync(path.join(dir, 'Package.swift'), `
Let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.4"),
  ]
)`)
    writeFileSync(path.join(dir, 'workspace-state.json'), JSON.stringify({
      object: {
        pins: [{
          identity: 'fluidaudio',
          state: { checkoutState: { version: '0.17.5' } }
        }]
      }
    }, null, 2))
    assert.throws(
      () => execFileSync('node', [path.resolve('./scripts/check-fluidaudio-resolution.mjs'),
        path.join(dir, 'workspace-state.json'), path.join(dir, 'Package.swift')],
        { cwd: dir, encoding: 'utf8' }),
      /0.17.4.*0.17.5|mismatch/i,
      'Should detect version mismatch'
    )
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('extracts version from various format variations in Package.swift', () => {
  const dir = mkdtempSync()
  try {
    writeFileSync(path.join(dir, 'Package.swift'), `
let package = Package(
  dependencies: [
    .package(
      url: "https://github.com/FluidInference/FluidAudio.git",
      exact: "0.17.5"
    ),
  ]
)`)
    writeFileSync(path.join(dir, 'workspace-state.json'), JSON.stringify({
      object: {
        pins: [{
          identity: 'fluidaudio',
          state: { checkoutState: { version: '0.17.5' } }
        }]
      }
    }, null, 2))
    execFileSync('node', [path.resolve('./scripts/check-fluidaudio-resolution.mjs'),
      path.join(dir, 'workspace-state.json'), path.join(dir, 'Package.swift')], { cwd: dir })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('reports clear error when versions mismatch', () => {
  const dir = mkdtempSync()
  try {
    writeFileSync(path.join(dir, 'Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.0"),
  ]
)`)
    writeFileSync(path.join(dir, 'workspace-state.json'), JSON.stringify({
      object: {
        pins: [{
          identity: 'fluidaudio',
          state: { checkoutState: { version: '0.17.5' } }
        }]
      }
    }, null, 2))
    try {
      execFileSync('node', [path.resolve('./scripts/check-fluidaudio-resolution.mjs'),
        path.join(dir, 'workspace-state.json'), path.join(dir, 'Package.swift')],
        { cwd: dir, encoding: 'utf8' })
      assert.fail('Should have thrown')
    } catch (e) {
      const msg = e.stderr || e.stdout || String(e)
      assert.match(msg, /FluidAudio/i, 'Error should mention FluidAudio')
      assert.match(msg, /0.18.0|0.17.5/, 'Error should show the versions')
    }
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('handles missing FluidAudio dependency gracefully', () => {
  const dir = mkdtempSync()
  try {
    writeFileSync(path.join(dir, 'Package.swift'), `
Let package = Package(
  dependencies: [
    .package(url: "https://github.com/someother/lib.git", exact: "1.0.0"),
  ]
)`)
    writeFileSync(path.join(dir, 'workspace-state.json'), JSON.stringify({
      object: { pins: [] }
    }, null, 2))
    try {
      execFileSync('node', [path.resolve('./scripts/check-fluidaudio-resolution.mjs'),
        path.join(dir, 'workspace-state.json'), path.join(dir, 'Package.swift')],
        { cwd: dir, encoding: 'utf8' })
      assert.fail('Should have thrown or returned gracefully')
    } catch (e) {
      const msg = e.stderr || e.stdout || String(e)
      assert.match(msg, /FluidAudio|not.*found/i, 'Should report missing FluidAudio')
    }
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})
