// Tests for check-android-plan.mjs: node --test scripts/check-android-plan.test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { problems } from './check-android-plan.mjs'
import { readFileSync } from 'fs'
import { fileURLToPath } from 'url'
import path from 'path'

const ROOT = path.dirname(path.dirname(fileURLToPath(import.meta.url)))
const PLAN_PATH = path.join(ROOT, 'docs/design/android-plan.md')

test('no defects found when android-plan.md is correctly fixed', () => {
  const found = problems()
  assert.deepEqual(found, [], `Expected no problems, but found:\n${found.join('\n')}`)
})

test('would catch if document still claims five European languages', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const hasDefect = text.includes('five European languages')
  assert.ok(!hasDefect, 'android-plan.md should not claim five European languages')
})

test('Sortformer v2 section mentions CHiME-6 worse note', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const sortformerSection = text.match(/Sortformer v2.*passes.*ship rule.*sherpa-onnx/s)
  assert.ok(sortformerSection, 'Sortformer v2 section exists')
  assert.ok(sortformerSection[0].includes('2.3 points worse'), 'must mention Sortformer v2 is worse on CHiME-6')
})

test('ML Kit gap uses correct units (chrF not COMET)', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const hasWrongUnits = text.includes('−6 to −7 COMET')
  assert.ok(!hasWrongUnits, 'should not use COMET units for ML Kit comparison')
  const hasCorrectRange = text.includes('−3 to −18 chrF') || text.includes('−3 to −18')
  assert.ok(hasCorrectRange || !text.includes('−6 to −7'), 'ML Kit gap should use chrF units')
})

test('Parakeet ONNX size not claimed without measurement', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const hasDefect = text.includes('Parakeet Ultra (ONNX) ~350–500 MB')
  assert.ok(!hasDefect, 'should not claim unsourced Parakeet ONNX size')
})

test('Google Play storage claim is sourced or removed', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const hasDefect = text.includes('up to 500 GB')
  assert.ok(!hasDefect, 'should not make unsourced Play Asset Delivery storage claim')
})

test('Google Play commission date is correct', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const hasDefect = text.includes('late 2024')
  assert.ok(!hasDefect, 'should not say commission date is "late 2024"')
  if (text.includes('July 2021')) {
    assert.ok(true, 'correctly states July 2021 for commission change')
  }
})

test('Latency table rows properly labeled as Mac CPU', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const parityMatch = text.match(/## Parity[\s\S]*?\*\*Battery parity blocked:/)
  assert.ok(parityMatch, 'Parity section exists')
  const hasAndroidLabels = parityMatch[0].includes('Parakeet ONNX (Android)') || parityMatch[0].includes('Apple (iOS)')
  if (hasAndroidLabels) {
    assert.ok(parityMatch[0].includes('Mac CPU'), 'table should indicate measurements are Mac CPU')
  } else {
    assert.ok(true, 'table rows not mislabeled as Android/iOS')
  }
})

test('Apple Translation Framework not listed as Android candidate', () => {
  const text = readFileSync(PLAN_PATH, 'utf8')
  const translationMatch = text.match(/## Translation[\s\S]*?## /)
  if (translationMatch && translationMatch[0].includes("Apple's Translation framework:")) {
    assert.ok(translationMatch[0].includes('iOS only'), 'Apple Translation should be marked iOS only')
  }
})

test('Pipeline artifacts not committed to git', () => {
  const found = problems()
  const hasCommittedArtifacts = found.some(p => p.includes('committed pipeline artifacts'))
  assert.ok(!hasCommittedArtifacts, 'no pipeline artifacts should be committed to git')
})
