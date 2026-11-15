import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, writeFileSync, mkdtempSync, mkdirSync, rmSync } from 'fs'
import { execFileSync } from 'child_process'
import path from 'path'

test('detects when Package.swift uses `from:` instead of `exact:`', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/TestPackage'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.17.5"),
  ]
)`)
    const result = execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], {
      cwd: dir,
      encoding: 'utf8',
      stdio: ['pipe', 'pipe', 'pipe']
    }).catch(e => ({ stdout: e.stdout, stderr: e.stderr, status: e.status }))
    assert.fail('Should have thrown when detecting `from:` instead of `exact:`')
  } catch (e) {
    assert.match(String(e), /exact:/, 'Error should mention `exact:`')
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('passes when all FluidAudio pins are exact and consistent', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/TestPackage'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.resolved'), JSON.stringify({
      pins: [{ identity: 'fluidaudio', state: { version: '0.17.5' } }]
    }, null, 2))
    execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('detects version mismatch between Package.swift and Package.resolved', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/TestPackage'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.resolved'), JSON.stringify({
      pins: [{ identity: 'fluidaudio', state: { version: '0.17.4' } }]
    }, null, 2))
    assert.throws(
      () => execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir }),
      /0.17.5.*0.17.4/,
      'Should detect version mismatch'
    )
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('detects when multiple packages have different FluidAudio versions', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/PackageA'), { recursive: true })
    mkdirSync(path.join(dir, 'Packages/PackageB'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/PackageA/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/PackageB/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.4"),
  ]
)`)
    assert.throws(
      () => execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir, encoding: 'utf8' }),
      /0.17.4.*0.17.5|0.17.5.*0.17.4/,
      'Should detect version mismatch across packages'
    )
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('ignores packages without FluidAudio dependency', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/TestPackage'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/someother/lib.git", exact: "1.0.0"),
  ]
)`)
    execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('extracts version from various exact: formats', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/TestPackage'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.swift'), `
let package = Package(
  dependencies: [
    .package(
      url: "https://github.com/FluidInference/FluidAudio.git",
      exact: "0.17.5"
    ),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.resolved'), JSON.stringify({
      pins: [{ identity: 'fluidaudio', state: { version: '0.17.5' } }]
    }, null, 2))
    execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('handles Package.resolved with no FluidAudio pin gracefully', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/TestPackage'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.resolved'), JSON.stringify({
      pins: []
    }, null, 2))
    assert.throws(
      () => execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir, encoding: 'utf8' }),
      /FluidAudio.*not.*resolved|Package.resolved/,
      'Should detect missing FluidAudio in resolved'
    )
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('succeeds with multiple packages all using exact: 0.17.5', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/PackageA'), { recursive: true })
    mkdirSync(path.join(dir, 'Packages/PackageB'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/PackageA/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/PackageB/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/PackageA/Package.resolved'), JSON.stringify({
      pins: [{ identity: 'fluidaudio', state: { version: '0.17.5' } }]
    }, null, 2))
    writeFileSync(path.join(dir, 'Packages/PackageB/Package.resolved'), JSON.stringify({
      pins: [{ identity: 'fluidaudio', state: { version: '0.17.5' } }]
    }, null, 2))
    execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('validates that all FluidAudio pins across resolved files agree', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/PackageA'), { recursive: true })
    mkdirSync(path.join(dir, 'Packages/PackageB'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/PackageA/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/PackageB/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
  ]
)`)
    writeFileSync(path.join(dir, 'Packages/PackageA/Package.resolved'), JSON.stringify({
      pins: [{ identity: 'fluidaudio', state: { version: '0.17.5' } }]
    }, null, 2))
    writeFileSync(path.join(dir, 'Packages/PackageB/Package.resolved'), JSON.stringify({
      pins: [{ identity: 'fluidaudio', state: { version: '0.17.4' } }]
    }, null, 2))
    assert.throws(
      () => execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], { cwd: dir, encoding: 'utf8' }),
      /0.17.5.*0.17.4|0.17.4.*0.17.5/,
      'Should detect version mismatch across resolved files'
    )
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('reports clear error message when FluidAudio version is not exact', () => {
  const dir = mkdtempSync()
  try {
    mkdirSync(path.join(dir, 'Packages/TestPackage'), { recursive: true })
    writeFileSync(path.join(dir, 'Packages/TestPackage/Package.swift'), `
let package = Package(
  dependencies: [
    .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.17.5"),
  ]
)`)
    const result = execFileSync('node', [path.resolve('./scripts/check-fluidaudio-pin.mjs')], {
      cwd: dir,
      encoding: 'utf8',
      stdio: ['pipe', 'pipe', 'pipe']
    }).catch(e => e.stderr || String(e))
    assert.fail('Should have thrown')
  } catch (e) {
    const msg = e.stderr || e.stdout || String(e)
    assert.match(msg, /exact:/i, 'Error should mention exact:')
    assert.match(msg, /FluidAudio/i, 'Error should mention FluidAudio')
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})
