#!/usr/bin/env node
import { readdirSync, readFileSync } from 'fs'
import path from 'path'
import { fileURLToPath } from 'url'

const ROOT = process.env.CLARITY_ROOT || process.cwd()
const packagesDir = path.join(ROOT, 'Packages')

try {
  const packages = readdirSync(packagesDir, { withFileTypes: true })
    .filter(e => e.isDirectory())
    .map(e => e.name)

  const versions = new Map()
  const resolvedVersions = new Map()

  for (const pkg of packages) {
    const pkgSwift = path.join(packagesDir, pkg, 'Package.swift')
    const pkgResolved = path.join(packagesDir, pkg, 'Package.resolved')

    try {
      const content = readFileSync(pkgSwift, 'utf8')
      const exactMatch = content.match(/\.package\s*\(\s*url\s*:\s*"https:\/\/github\.com\/FluidInference\/FluidAudio\.git"[^)]*exact\s*:\s*"([^"]+)"/s)

      if (exactMatch) {
        const version = exactMatch[1]
        versions.set(pkg, version)

        try {
          const resolved = JSON.parse(readFileSync(pkgResolved, 'utf8'))
          const fluidPin = resolved.pins?.find(p => p.identity?.toLowerCase() === 'fluidaudio')
          if (!fluidPin?.state?.version) {
            throw new Error(`Package.resolved for ${pkg} does not have FluidAudio pin`)
          }
          resolvedVersions.set(pkg, fluidPin.state.version)
        } catch (e) {
          console.error(`Error reading Package.resolved for ${pkg}: ${e.message}`)
          process.exit(1)
        }
      } else if (content.includes('FluidInference/FluidAudio')) {
        const fromMatch = content.match(/\.package\s*\(\s*url\s*:\s*"https:\/\/github\.com\/FluidInference\/FluidAudio\.git"[^)]*from\s*:/s)
        if (fromMatch) {
          console.error(`❌ Package ${pkg}: FluidAudio must use exact: version, not from: (ticket #286)`)
          process.exit(1)
        }
      }
    } catch (e) {
      if (!e.message.includes('ENOENT')) {
        console.error(`Error processing ${pkg}: ${e.message}`)
        process.exit(1)
      }
    }
  }

  if (versions.size === 0) {
    return
  }

  const uniqueVersions = new Set(versions.values())
  if (uniqueVersions.size > 1) {
    const versionStr = Array.from(uniqueVersions).join(', ')
    console.error(`❌ Multiple FluidAudio versions found: ${versionStr}`)
    process.exit(1)
  }

  const uniqueResolvedVersions = new Set(resolvedVersions.values())
  if (uniqueResolvedVersions.size > 1) {
    const versionStr = Array.from(uniqueResolvedVersions).join(', ')
    console.error(`❌ Package.resolved files have mismatched FluidAudio versions: ${versionStr}`)
    process.exit(1)
  }

  const manifestVer = Array.from(versions.values())[0]
  const resolvedVer = Array.from(resolvedVersions.values())[0]

  if (manifestVer !== resolvedVer) {
    console.error(`❌ FluidAudio version mismatch: Package.swift pins ${manifestVer} but Package.resolved pins ${resolvedVer}`)
    process.exit(1)
  }

  console.log(`✓ FluidAudio ${manifestVer} pinned consistently across all packages`)
} catch (e) {
  console.error(`Fatal error: ${e.message}`)
  process.exit(1)
}
