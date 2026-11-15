#!/usr/bin/env node
import { readFileSync } from 'fs'
import path from 'path'

const args = process.argv.slice(2)
if (args.length < 2) {
  console.error('Usage: check-fluidaudio-resolution.mjs <workspace-state.json path> <Package.swift path>')
  process.exit(2)
}

const [workspaceStatePath, packageSwiftPath] = args

try {
  const packageContent = readFileSync(packageSwiftPath, 'utf8')
  const exactMatch = packageContent.match(/\.package\s*\(\s*url\s*:\s*"https:\/\/github\.com\/FluidInference\/FluidAudio\.git"[^)]*exact\s*:\s*"([^"]+)"/s)

  if (!exactMatch) {
    console.error('❌ FluidAudio dependency not found or not using exact: in Package.swift')
    process.exit(1)
  }

  const manifestVersion = exactMatch[1]

  const workspaceState = JSON.parse(readFileSync(workspaceStatePath, 'utf8'))
  const fluidPin = workspaceState.object?.pins?.find(p => p.identity?.toLowerCase() === 'fluidaudio')

  if (!fluidPin?.state?.checkoutState?.version) {
    console.error('❌ FluidAudio not found in workspace state or version missing')
    process.exit(1)
  }

  const resolvedVersion = fluidPin.state.checkoutState.version

  if (manifestVersion !== resolvedVersion) {
    console.error(`❌ FluidAudio version mismatch: Package.swift pins ${manifestVersion} but workspace-state.json has ${resolvedVersion}`)
    process.exit(1)
  }

  console.log(`✓ FluidAudio ${manifestVersion} matches between Package.swift and workspace-state.json`)
} catch (e) {
  if (e.code === 'ENOENT') {
    console.error(`❌ File not found: ${e.path}`)
  } else {
    console.error(`❌ Error: ${e.message}`)
  }
  process.exit(1)
}
