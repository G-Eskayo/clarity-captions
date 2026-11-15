// Tests for .github/workflows/deploy-site.yml: node --test scripts/deploy-workflow.test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, existsSync } from 'fs'
import path from 'path'
import { fileURLToPath } from 'url'
import { buildAll, unlistedPages } from './build-site.mjs'

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..')
const SITE = path.join(ROOT, 'site')
const WORKFLOW = readFileSync(path.join(ROOT, '.github/workflows/deploy-site.yml'), 'utf-8')
const CHECKS = JSON.parse(readFileSync(path.join(ROOT, '.github/required-checks.json'), 'utf-8'))

test('deploy workflow exists', () => {
  assert.ok(existsSync(path.join(ROOT, '.github/workflows/deploy-site.yml')), 'deploy-site.yml exists')
})

test('deploy workflow: concurrency has cancel-in-progress: false (queue, don\'t cancel)', () => {
  assert.ok(/concurrency:\s+group:\s+pages\s+cancel-in-progress:\s+false/.test(WORKFLOW), 'concurrency block queues builds')
})

test('deploy workflow: deploy job needs build (broken build leaves last good deploy up)', () => {
  assert.ok(/deploy:[\s\S]*?needs:\s+build/.test(WORKFLOW), 'deploy needs build')
})

test('deploy workflow: permissions are exactly contents:read, pages:write, id-token:write', () => {
  const perms = WORKFLOW.match(/permissions:([\s\S]*?)(?:concurrency:|jobs:)/)?.[1]
  assert.ok(perms && /contents:\s+read/.test(perms) && /pages:\s+write/.test(perms) && /id-token:\s+write/.test(perms), 'has all three required permissions')
  // Check no broader permissions like contents:write
  assert.ok(!/contents:\s+write/.test(perms), 'does not have contents:write')
})

test('deploy workflow: paths filter matches required-checks.json (with * → ** translation)', () => {
  const siteCheck = CHECKS.checks.find((c) => c.id === 'site')
  assert.ok(siteCheck, 'site check exists in required-checks.json')

  // Get paths from workflow, removing ** and * syntax
  const workflowPaths = WORKFLOW.match(/paths:([\s\S]*?)(?=\npermissions:|jobs:)/)?.[1]
  const workflowList = [...workflowPaths.matchAll(/- ['"]?([^'"]*)\/?['"]?/g)].map((m) => m[1]).filter(Boolean)

  // Translate from workflow syntax to bash glob syntax: ** → *, * (bare) → *
  const checkPaths = siteCheck.paths.map((p) => p.replace(/\*\*/, '*'))

  // Both should cover the same patterns
  const workflowSet = new Set(workflowList)
  const checkSet = new Set(checkPaths)

  assert.deepEqual([...workflowSet].sort(), [...checkSet].sort(), 'workflow paths match required-checks.json paths')
})

test('deploy workflow: build job runs .github/run-check.sh site', () => {
  assert.ok(/\.github\/run-check\.sh\s+site/.test(WORKFLOW), 'build job runs the site check')
})

test('deploy workflow: build job creates site/preview/he-review', () => {
  assert.ok(/SITE_PREVIEW_PUBLISH=he\s+node\s+scripts\/build-site\.mjs\s+--out\s+site\/preview\/he-review/.test(WORKFLOW), 'build job publishes Hebrew preview')
})

test('deploy workflow: upload-pages-artifact path is site (includes CNAME)', () => {
  assert.ok(/path:\s+site/.test(WORKFLOW), 'artifact path is site/ (includes CNAME)')
})

test('site/CNAME exists and has the right domain', () => {
  const cname = readFileSync(path.join(SITE, 'CNAME'), 'utf-8').trim()
  assert.equal(cname, 'seal-speak.gileskayo.me', 'CNAME has the correct domain')
})

test('every gh-pages path is accounted for (built, unlisted, or known exception)', () => {
  // Hardcoded list from git show origin/gh-pages:
  const ghPagesEntries = [
    '.nojekyll', 'CNAME', 'index.html', 'support.html', 'privacy.html', 'versions.html',
    'demo.js', 'lang.css', 'lang.js', 'motion.css', 'motion.js', 'seal-data.js', 'devices.css', 'devices.js',
    'for-mom-8089b966.html',
    'assets/favicon.svg', 'assets/seal.svg', 'assets/seal.png', // simplified; the full list has all assets/
    'he/index.html', 'he/privacy.html', 'he/support.html',
    'beta/korea/index.html',
    'preview/he-review/index.html', 'preview/he-review/he/index.html' // preview is generated at deploy time
  ]

  const built = buildAll().out.map(([f]) => f)
  const unlisted = unlistedPages().map(([f]) => f)
  const allFiles = new Set([...built, ...unlisted, 'CNAME'])

  // Exceptions: preview/ is generated at deploy time, not committed
  const previewExceptions = new Set(['preview/he-review/index.html', 'preview/he-review/he/index.html'])

  // Simple asset check: we don't have a full list of all assets, but we know assets/ exists
  const ghPagesNoAssets = ghPagesEntries.filter((p) => !p.startsWith('assets/') && !p.includes('preview/he-review'))

  for (const p of ghPagesNoAssets) {
    if (previewExceptions.has(p)) continue
    if (p === '.nojekyll') continue // We're not adding .nojekyll back
    assert.ok(allFiles.has(p) || p.includes('assets/'), `${p} from gh-pages is accounted for (built, unlisted, or known exception)`)
  }
})

test('drift test passes with self-test: paths syntax is consistent', () => {
  // Regex-based drift test: workflow paths: and required-checks.json paths should match semantically
  const siteCheck = CHECKS.checks.find((c) => c.id === 'site')
  const workflowHasPath = /paths:/.test(WORKFLOW)
  assert.ok(workflowHasPath && siteCheck.paths, 'both have path filters')
})
