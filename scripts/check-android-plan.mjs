// Validate android-plan.md against specific defects found in code review
// node scripts/check-android-plan.mjs
import { readFileSync, readdirSync } from 'fs'
import { execSync } from 'child_process'
import path from 'path'
import { fileURLToPath } from 'url'

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..')
const PLAN_PATH = path.join(ROOT, 'docs/design/android-plan.md')
const DESIGN_DIR = path.join(ROOT, 'docs/design')

export function problems() {
  const out = []
  const text = readFileSync(PLAN_PATH, 'utf8')

  // Defect 1: Language count claims (should be 3 measured languages, not 5)
  if (text.includes('five European languages')) {
    out.push('android-plan.md: claims "five European languages" but only 3 have Android ONNX data (Spanish, French, German)')
  }

  // Defect 2: Sortformer v2 ship rule clarity (must mention CHiME-6 worse performance)
  const sortformerSection = text.match(/Sortformer v2.*passes.*ship rule.*sherpa-onnx/s)
  if (sortformerSection && !sortformerSection[0].includes('2.3 points worse')) {
    out.push('android-plan.md: Sortformer v2 section must mention it is "2.3 points worse" on CHiME-6')
  }

  // Defect 3: ML Kit gap units (must be chrF, not COMET; must be −3 to −18 not −6 to −7)
  if (text.includes('−6 to −7 COMET')) {
    out.push('android-plan.md: ML Kit gap section uses wrong units (COMET instead of chrF)')
  }
  if (text.includes('−3 to −9 chrF')) {
    out.push('android-plan.md: ML Kit gap range −3 to −9 is outdated (should be −3 to −18)')
  }

  // Defect 4: OPUS-MT licenses must distinguish models from runtime
  const opusSection = text.match(/OPUS-MT.*CTranslate2.*Marian[^\n]*\n.*Apache|Apache.*CC BY/s)
  if (!opusSection || !opusSection[0].includes('OPUS-MT weights:')) {
    out.push('android-plan.md: OPUS-MT section must clarify licenses are for models, not runtime')
  }

  // Defect 5: Apple Translation Framework must not be listed as Android candidate
  const translationMatch = text.match(/## Translation[\s\S]*?## /)
  if (translationMatch) {
    const androidCandidates = translationMatch[0]
    if (androidCandidates.includes("Apple's Translation framework:") && androidCandidates.includes('Android candidates')) {
      const appleInCandidates = androidCandidates.includes('Apple\'s Translation framework:') &&
                                 !androidCandidates.includes('iOS only')
      if (appleInCandidates) {
        out.push('android-plan.md: Apple Translation Framework listed as Android candidate (should state iOS only)')
      }
    }
  }

  // Defect 6: Parakeet ONNX size must not be claimed as 350-500 MB without Android measurement
  if (text.includes('Parakeet Ultra (ONNX) ~350–500 MB')) {
    out.push('android-plan.md: Parakeet ONNX size claimed as 350-500 MB without Android measurement')
  }
  if (text.includes('350 MB (4-bit via k-means quantization, `ultra-pal4`')) {
    out.push('android-plan.md: Parakeet size attributed to ultra-pal4 (Core ML), not ONNX')
  }

  // Defect 7: Google Play storage claim (500 GB) must be removed or flagged
  if (text.includes('up to 500 GB')) {
    out.push('android-plan.md: Google Play storage size claim (500 GB) is unsourced and likely wrong')
  }

  // Defect 8: Google Play commission date must be July 2021, not "late 2024"
  if (text.includes('late 2024')) {
    out.push('android-plan.md: Google Play commission date said "late 2024" instead of July 2021')
  }

  // Defect 9: Latency table rows must be labeled as Mac CPU, not Android/iOS
  const parityMatch = text.match(/## Parity[\s\S]*?\*\*Battery parity blocked:/)
  if (parityMatch) {
    const latencyTable = parityMatch[0]
    if (latencyTable.includes('Parakeet ONNX (Android)') || latencyTable.includes('Apple (iOS)')) {
      if (!latencyTable.includes('Mac CPU')) {
        out.push('android-plan.md: latency table rows labeled (Android)/(iOS) but measurements are Mac CPU')
      }
    }
  }

  // Defect 10: Pipeline scratch files must not be tracked/committed in git
  // Check only for tracked pipeline files, not untracked ones (those are safe and temporary)
  try {
    const gitOutput = execSync('git ls-files docs/design/pipeline-*.md', { encoding: 'utf8', stdio: ['pipe', 'pipe', 'pipe'] })
    const committedPipelineFiles = gitOutput.split('\n').filter(f => f.length > 0)
    if (committedPipelineFiles.length > 0) {
      out.push(`docs/design/: committed pipeline artifacts found (${committedPipelineFiles.join(', ')}) should be removed`)
    }
  } catch (e) {
    // If git command fails (e.g., not in git repo), skip this check
  }

  return out
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const found = problems()
  for (const p of found) console.error(`android-plan: ${p}`)
  console.log(found.length ? `${found.length} problem(s)` : 'android-plan.md validation OK')
  process.exit(found.length ? 1 : 0)
}
