// Drives the scroll motion on the home and Versions pages in Chrome (#169): the demo starts by itself and stops when it
// scrolls away, sections rise in, the 1-2-3 steps light up, the theme sample plays and can be paused, test scores grow
// as bars that match their numbers, headline numbers count up to the real value, and the version switcher's highlight
// slides. Then the same pages with Reduce Motion and with no JavaScript, where nothing may stay hidden or move.
// Saves screenshots for the PR.
//   cd site && python3 -m http.server 8744 --bind 127.0.0.1 &
//   node scripts/check-site-motion.mjs <screenshot-dir>
// Needs playwright-core (any install; MARVIN's dashboard has one) and Google Chrome. Not run in CI.
import os from 'os'
import path from 'path'
let chromium
try { ({ chromium } = await import('playwright-core')) } catch {
  ({ chromium } = await import(path.join(os.homedir(), '.agents/dashboard/node_modules/playwright-core/index.mjs')))
}
const BASE = process.env.SITE_URL || 'http://127.0.0.1:8744/'
const OUT = process.argv[2] || '.'
const fails = []
const ok = (c, m) => { if (!c) fails.push(m) }
const browser = await chromium.launch({ channel: 'chrome' })
const wait = (p, ms) => p.waitForTimeout(ms)
const state = (p) => p.getAttribute('[data-demo]', 'data-state')

// Scroll the way a person does, a screen at a time, so every observer fires on the way down.
async function scrollThrough(p, step = 350, pause = 120) {
  const h = await p.evaluate(() => document.documentElement.scrollHeight)
  for (let y = 0; y <= h; y += step) { await p.evaluate((y) => scrollTo(0, y), y); await wait(p, pause) }
  await wait(p, 1200)
}
// Anything that is meant to be read but still invisible, or still moved off its place.
const hiddenText = (p) => p.evaluate(() => [...document.querySelectorAll('main h2, main h3, main p, main li, main .card, main td, main figure')]
  .filter((e) => e.getClientRects().length && !e.closest('[hidden]') && !e.closest('.phone, .tablet, .duo, .duo-stage, .duo-steps')) // the demo phone has its own screens; the iPad's and Duo's top halves are upside down on purpose; the Duo's steps take turns as you scroll
  .filter((e) => { for (let n = e; n && n !== document.body; n = n.parentElement) { const s = getComputedStyle(n); if (+s.opacity < 0.99 || (s.transform !== 'none' && s.transform !== 'matrix(1, 0, 0, 1, 0, 0)' && !n.closest('.phone'))) return true } return false })
  .map((e) => e.tagName + ':' + (e.textContent || '').trim().slice(0, 40)))

// Every bar is full grown and matches its number; the winner in each row is the best number in it.
async function checkBars(p, tag, minBars, minRows) {
  const bars = await p.$$eval('[data-bar]', (cells) => cells.filter((c) => c.getClientRects().length).map((c) => {
    const bar = c.querySelector('.bar-fill'); if (!bar) return { text: c.textContent, err: 'no bar' }
    const want = +c.dataset.bar, got = bar.getBoundingClientRect().width / bar.parentElement.getBoundingClientRect().width
    return { text: c.textContent.trim(), want, got, win: c.classList.contains('win') }
  }))
  ok(bars.length >= minBars, `${tag}: every score has a bar (${bars.length})`)
  for (const b of bars) ok(!b.err && Math.abs(b.got - b.want) < 0.02, `${tag}: bar for "${b.text}" is ${b.got?.toFixed(3)}, should be ${b.want}`)
  // The winner in each row is the best number in it: the lowest error rate, the highest translation score.
  const rows = await p.$$eval('table[data-bars]', (ts) => ts.filter((t) => t.getClientRects().length).flatMap((t) => [...t.tBodies[0].rows].map((r) => {
    const cells = [...r.querySelectorAll('[data-bar]')]; if (cells.length < 2) return null
    const vals = cells.map((c) => parseFloat(c.textContent)); const lower = t.dataset.better === 'lower'
    const best = lower ? Math.min(...vals) : Math.max(...vals)
    return { row: r.cells[0].textContent, ok: cells.every((c, i) => c.classList.contains('win') === (vals[i] === best)) }
  })).filter(Boolean))
  for (const r of rows) ok(r.ok, `${tag}: winner marked wrong in "${r.row}"`)
  ok(rows.length >= minRows, `${tag}: comparison rows found (${rows.length})`)
}

try {
  for (const [w, h, scheme] of [[1280, 900, 'light'], [390, 800, 'dark']]) {
    const tag = `${w}-${scheme}`
    const ctx = await browser.newContext({ viewport: { width: w, height: h }, colorScheme: scheme, deviceScaleFactor: 2, isMobile: w < 500, hasTouch: w < 500 })
    const p = await ctx.newPage()
    const errors = []
    p.on('pageerror', (e) => errors.push(e.message))

    // ── home: the demo starts by itself once it is in view ──────────────────────
    await p.goto(BASE)
    await p.waitForSelector('[data-demo][data-ready]')
    await p.locator('[data-demo]').scrollIntoViewIfNeeded()
    await wait(p, 3000)
    ok((await state(p)) === 'running', `${tag}: demo starts by itself in view (state ${await state(p)})`)
    ok((await p.locator('[data-captions] .d-line').count()) >= 1, `${tag}: captions arrive without a tap`)
    await p.screenshot({ path: `${OUT}/motion-home-demo-${tag}.png` })
    // It stops when it scrolls away, without pulling the page back to it.
    await p.evaluate(() => scrollTo(0, document.getElementById('faq').offsetTop))
    await wait(p, 800)
    const y = await p.evaluate(() => scrollY)
    ok((await state(p)) === 'paused', `${tag}: demo stops when scrolled away (state ${await state(p)})`)
    ok(Math.abs(y - await p.evaluate(() => document.getElementById('faq').offsetTop)) < 5, `${tag}: stopping did not scroll the page back to the demo`)
    await p.evaluate(() => scrollTo(0, 0))
    await p.locator('[data-demo]').scrollIntoViewIfNeeded()
    await wait(p, 2500)
    ok((await state(p)) === 'running', `${tag}: demo carries on when it comes back into view`)

    // ── sections rise in; steps light up; theme sample plays ────────────────────
    await p.evaluate(() => scrollTo(0, 0)); await wait(p, 300)
    ok(await p.locator('[data-reveal]').count() >= 10, `${tag}: sections below the first screen are set to rise in (${await p.locator('[data-reveal]').count()})`)
    await p.evaluate(() => document.getElementById('how').scrollIntoView({ block: 'start', behavior: 'instant' }))
    await wait(p, 900)
    await p.screenshot({ path: `${OUT}/motion-home-steps-start-${tag}.png` })
    await scrollThrough(p)
    ok((await hiddenText(p)).length === 0, `${tag}: home text still hidden or moved after scrolling: ${(await hiddenText(p)).slice(0, 4).join(' | ')}`)
    ok((await p.locator('.steps .step-n.lit').count()) === 3, `${tag}: all three steps lit after scrolling past (${await p.locator('.steps .step-n.lit').count()})`)
    const fill = await p.evaluate(() => +getComputedStyle(document.querySelector('.steps') || document.body).getPropertyValue('--fill'))
    ok(fill > 0.99, `${tag}: the steps line is full (--fill ${fill})`)
    await p.evaluate(() => document.getElementById('how').scrollIntoView({ block: 'start', behavior: 'instant' }))
    await wait(p, 600)
    await p.screenshot({ path: `${OUT}/motion-home-steps-lit-${tag}.png` })

    await p.evaluate(() => document.querySelector('[data-sample]').scrollIntoView({ block: 'center', behavior: 'instant' }))
    const seen = new Set(), fonts = new Set()
    for (let i = 0; i < 24; i++) {
      seen.add(await p.locator('[data-sample]').evaluate((e) => getComputedStyle(e).getPropertyValue('--s-bg').trim()))
      fonts.add(await p.locator('[data-sample] .sample-text').evaluate((e) => getComputedStyle(e).fontFamily))
      if (i === 6) await p.screenshot({ path: `${OUT}/motion-home-sample-${tag}.png` })
      await wait(p, 500)
    }
    ok(seen.size === 6, `${tag}: the sample shows all six themes (${seen.size})`)
    ok(fonts.size === 6, `${tag}: the sample shows all six letterings (${fonts.size})`)
    const label = await p.locator('[data-sample-name]').innerText()
    ok(label.includes('·'), `${tag}: the sample names its theme and lettering ("${label}")`)
    // It played one full turn and stopped; Play runs it again and Pause stops it.
    ok((await p.locator('[data-sample-play]').innerText()) === 'Play', `${tag}: after one turn the button offers Play ("${await p.locator('[data-sample-play]').innerText()}")`)
    await p.click('[data-sample-play]'); await wait(p, 200)
    ok((await p.locator('[data-sample-play]').innerText()) === 'Pause', `${tag}: while playing the button offers Pause`)
    await wait(p, 1700)
    await p.click('[data-sample-play]'); await wait(p, 100)
    const a = await p.locator('[data-sample]').evaluate((e) => getComputedStyle(e).getPropertyValue('--s-bg').trim()); await wait(p, 3500)
    ok(a === await p.locator('[data-sample]').evaluate((e) => getComputedStyle(e).getPropertyValue('--s-bg').trim()), `${tag}: Pause stops the sample`)
    // Home: the test results (#182) grow as bars too, with the better engine marked in each row.
    await scrollThrough(p)
    await checkBars(p, `${tag} home`, 2 + 3 * 2, 4)
    const sw = await p.evaluate(() => document.documentElement.scrollWidth)
    ok(sw <= w, `${tag}: home has no sideways scroll (scrollWidth ${sw})`)

    // ── Versions: switcher slides, scores grow as bars, numbers count up ────────
    await p.goto(BASE + 'versions.html')
    await wait(p, 400)
    const pillOn = async (label) => p.evaluate((label) => {
      const pill = document.querySelector('.version-nav .pill'); const a = [...document.querySelectorAll('.version-nav a')].find((x) => x.textContent === label)
      if (!pill) return 'no pill'
      const r = pill.getBoundingClientRect(), s = a.getBoundingClientRect()
      return Math.abs(r.left - s.left) < 2 && Math.abs(r.width - s.width) < 2 ? 'ok' : `pill ${r.left},${r.width} vs ${s.left},${s.width}`
    }, label)
    ok((await pillOn('1.0')) === 'ok', `${tag}: highlight sits on 1.0, the default (${await pillOn('1.0')})`)
    await p.click('.version-nav a:text-is("1.2")')
    await wait(p, 120)
    ok((await pillOn('1.2')) !== 'ok', `${tag}: highlight slides (is not already on 1.2 after 120 ms)`)
    await wait(p, 700)
    ok((await pillOn('1.2')) === 'ok', `${tag}: highlight ends on 1.2 (${await pillOn('1.2')})`)
    await p.click('.version-nav a:text-is("1.1")')
    await wait(p, 700)
    await p.screenshot({ path: `${OUT}/motion-versions-switch-${tag}.png` })
    await scrollThrough(p)
    ok((await hiddenText(p)).length === 0, `${tag}: Versions text still hidden or moved after scrolling: ${(await hiddenText(p)).slice(0, 4).join(' | ')}`)
    await checkBars(p, `${tag} versions 1.1`, 3 * 2, 3)
    // Translation is in 1.2 (ADR 0034): its bars and numbers grow there.
    await p.evaluate(() => scrollTo({ top: 0, behavior: 'instant' }))
    await p.click('.version-nav a:text-is("1.2")')
    await wait(p, 700)
    await scrollThrough(p)
    ok((await hiddenText(p)).length === 0, `${tag}: Versions 1.2 text still hidden or moved after scrolling: ${(await hiddenText(p)).slice(0, 4).join(' | ')}`)
    await checkBars(p, `${tag} versions 1.2`, 6 * 3 + 19, 6)
    const counts = await p.$$eval('[data-count]', (es) => es.map((e) => ({ shown: e.textContent, real: e.dataset.count, sr: e.previousElementSibling?.textContent })))
    ok(counts.length >= 4, `${tag}: headline numbers present (${counts.length})`)
    for (const c of counts) ok(c.shown === c.real && c.sr === c.real, `${tag}: number counted to "${c.shown}", should be "${c.real}" (screen reader "${c.sr}")`)
    await p.evaluate(() => document.getElementById('translation').scrollIntoView({ behavior: 'instant' }))
    await wait(p, 500)
    await p.screenshot({ path: `${OUT}/motion-versions-translation-${tag}.png` })
    await p.click('.version-nav a:text-is("1.1")')
    await wait(p, 700)
    await p.evaluate(() => document.getElementById('languages').scrollIntoView({ behavior: 'instant' }))
    await wait(p, 500)
    await p.screenshot({ path: `${OUT}/motion-versions-languages-${tag}.png` })
    const sw2 = await p.evaluate(() => document.documentElement.scrollWidth)
    ok(sw2 <= w, `${tag}: Versions has no sideways scroll (scrollWidth ${sw2})`)
    // Mid-motion screenshot: a fresh load of #engine, caught while the bars grow.
    await p.goto(BASE + 'versions.html#languages'); await wait(p, 350)
    await p.screenshot({ path: `${OUT}/motion-versions-bars-growing-${tag}.png` })
    ok(errors.length === 0, `${tag}: no page errors (${errors.join('; ')})`)
    await ctx.close()
  }

  // ── Feature tabs (#235; device tabs in #184): captions, translation, calls swap the top of the page ─────────
  for (const [w, scheme] of [[1280, 'light'], [390, 'dark']]) {
    const tag = `${w}-${scheme} features`
    const dc = await browser.newContext({ viewport: { width: w, height: 844 }, colorScheme: scheme, isMobile: w < 500, hasTouch: w < 500 })
    const dp = await dc.newPage()
    const errors = []; dp.on('pageerror', (e) => errors.push(e.message))
    const shown = () => dp.$$eval('[data-feature]', (ps) => ps.filter((x) => x.getClientRects().length).map((x) => x.dataset.feature).join(','))
    const selected = () => dp.$$eval('[role="tab"][aria-selected="true"]', (ts) => ts.map((t) => t.dataset.tab).join(','))
    await dp.goto(BASE); await wait(dp, 300)
    ok((await shown()) === 'captions' && (await selected()) === 'captions', `${tag}: captions shows first (${await shown()})`)
    await dp.click('[role="tab"][data-tab="calls"]'); await wait(dp, 120)
    const pillOnTab = () => dp.evaluate(() => {
      const pill = document.querySelector('[data-features] .pill'), t = document.querySelector('[data-features] [aria-selected="true"]')
      if (!pill) return 'no pill'
      const r = pill.getBoundingClientRect(), s = t.getBoundingClientRect()
      return Math.abs(r.left - s.left) < 2 && Math.abs(r.width - s.width) < 2 ? 'ok' : `pill ${r.left},${r.width} vs ${s.left},${s.width}`
    })
    ok((await pillOnTab()) !== 'ok', `${tag}: the pill slides to calls (is not there yet after 120 ms)`)
    await wait(dp, 600)
    ok((await pillOnTab()) === 'ok', `${tag}: the pill ends on calls (${await pillOnTab()})`)
    ok((await shown()) === 'calls' && (await selected()) === 'calls', `${tag}: the calls tab shows only the calls part (${await shown()})`)
    ok(new URL(dp.url()).hash === '#calls', `${tag}: the address says #calls (${dp.url()})`)
    await dp.keyboard.press('ArrowLeft'); await wait(dp, 100)
    ok((await shown()) === 'translation' && await dp.evaluate(() => document.activeElement?.dataset.tab) === 'translation', `${tag}: ← moves to translation and focuses it`)
    await dp.keyboard.press('ArrowRight'); await dp.keyboard.press('ArrowRight'); await wait(dp, 100)
    ok((await shown()) === 'captions', `${tag}: → wraps round to captions (${await shown()})`)
    ok(!new URL(dp.url()).hash, `${tag}: captions has a plain address (${dp.url()})`)
    for (const [hash, want, address] of [['translation', 'translation', '#translation'], ['calls', 'calls', '#calls'], ['ipad', 'translation', '#translation'], ['mac', 'calls', '#calls'], ['iphone', 'captions', '']]) {
      await dp.goto(BASE + '#' + hash); await wait(dp, 300)
      ok((await shown()) === want, `${tag}: a link to #${hash} opens ${want} (${await shown()})`)
      ok(new URL(dp.url()).hash === address, `${tag}: #${hash} ends at the address "${address}" (${dp.url()})`)
      ok(await dp.evaluate(() => scrollY) === 0, `${tag}: #${hash} opens at the top of the page, not scrolled`)
      const sw = await dp.evaluate(() => document.documentElement.scrollWidth)
      ok(sw <= w, `${tag}: ${want} has no sideways scroll (scrollWidth ${sw})`)
    }
    for (const [id, want] of [['how', 'captions'], ['ipad-screen', 'translation'], ['ipad-languages', 'translation'], ['mac-ring', 'calls']]) {
      await dp.goto(BASE + '#' + id); await wait(dp, 300)
      ok((await shown()) === want, `${tag}: an old link into #${id} opens ${want} (${await shown()})`)
    }
    await dp.goto(BASE + '#calls'); await wait(dp, 200)
    await dp.goto(BASE + '#faq'); await wait(dp, 300)
    ok((await shown()) === 'calls', `${tag}: a link to a shared part (#faq) keeps the feature you're on`)
    await dp.goto('about:blank'); await dp.goto(BASE + '#faq'); await wait(dp, 300)
    ok((await shown()) === 'captions', `${tag}: a fresh load of a shared part (#faq) starts on captions`)
    // iPad: both halves fill line by line, each in its own language; the button turns the iPad round.
    // (#258 parity: the app's own split, live, the ticket-counter conversation from DemoMode.faceToFaceScript)
    await dp.goto(BASE + '#translation'); await dp.locator('[data-tablet]').scrollIntoViewIfNeeded(); await wait(dp, 6500)
    const halfText = (who) => dp.$eval(`[data-dx="pad"] [data-half="${who}"] [data-caps]`, (c) => [...c.children].map((b) => (b.querySelector('.dx-tx') ? (b.querySelector('.dx-tx .dx-mark') ? 'T:' : 'unmarked:') + [...b.querySelector('.dx-tx').childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join('') : b.textContent)))
    const you = await halfText('you'), them = await halfText('them')
    ok(you.length >= 3 && them.length >= 3, `${tag}: the conversation plays on both halves (${you.length}, ${them.length})`)
    ok(you[0] === 'T:Hi, good afternoon. How can I help you?' && them[0] === 'Hola, buenas tardes. ¿En qué le puedo ayudar?', `${tag}: their words come to you translated and marked (${you[0]} / ${them[0]})`)
    ok(you[1] === 'I need the train to the airport.' && them[1] === 'T:Necesito el tren al aeropuerto.', `${tag}: your words go to them translated and marked (${you[1]} / ${them[1]})`)
    await wait(dp, 8000)
    ok(await dp.getAttribute('[data-flip]', 'aria-pressed') === 'true', `${tag}: at the end it turns once to show their side`)
    await dp.click('[data-flip]'); await wait(dp, 1100)
    const t = await dp.$eval('.tablet', (e) => getComputedStyle(e).transform)
    ok(t === 'none' || t === 'matrix(1, 0, 0, 1, 0, 0)', `${tag}: "See your side" turns it back (${t})`)
    ok((await dp.textContent('[data-flip]')).includes('their side'), `${tag}: the button then offers their side`)
    await dp.goto(BASE + '#calls'); await dp.locator('[data-mac]').scrollIntoViewIfNeeded(); await wait(dp, 7500)
    const pop = await dp.$$eval('[data-pop-lines] .pop-line', (ls) => ls.map((l) => l.textContent))
    ok(pop.length === 3 && pop[2] === 'Speaker 2Hi Grandpa! We miss you.', `${tag}: the Mac window captions the call, newest three lines (${pop.join(' | ')})`)
    // The iPhone Duo (#258) follows the scroll: folded, opening, open with Face to face offered, split; and back.
    await dp.goto(BASE + '#translation'); await wait(dp, 300)
    const duoAt = async (p) => {
      await dp.evaluate((p) => { const t = document.querySelector('.duo-track'); scrollTo({ top: t.getBoundingClientRect().top + scrollY + p * (t.offsetHeight - innerHeight), behavior: 'instant' }) }, p)
      await wait(dp, 250)
      return dp.evaluate(() => {
        const s = document.querySelector('[data-duo-stage]'), r = s.getBoundingClientRect()
        const shown = [...document.querySelectorAll('.duo-steps li')].map((li) => +getComputedStyle(li).opacity)
        return { state: s.dataset.state, onScreen: r.top >= -1 && r.bottom <= innerHeight + 1, step: shown.indexOf(Math.max(...shown)) + 1, sw: document.documentElement.scrollWidth,
          land: +getComputedStyle(document.querySelector('.duo-base .duo-land')).opacity,
          lit: +getComputedStyle(document.querySelector('.duo-base .duo-pic')).opacity,
          lines: document.querySelector('.duo-back [data-dx="outer"] [data-caps]').textContent,
          you: document.querySelector('.duo-base [data-half="you"]').hasAttribute('data-picked'),
          them: document.querySelector('.duo-base [data-half="them"]').hasAttribute('data-picked'),
          talk: document.querySelector('.duo-base [data-half="you"] [data-caps]').textContent }
      })
    }
    const seen = []
    for (const p of [0, 0.25, 0.45, 0.7, 1, 0.45, 0.25, 0]) seen.push(await duoAt(p))
    ok(seen.map((x) => x.state).join() === 'folded,opening,open,choosing,split,open,opening,folded', `${tag}: the Duo unfolds as you scroll down and folds back up (${seen.map((x) => x.state)})`)
    ok(seen.every((x) => x.onScreen), `${tag}: the Duo stays on screen while it plays`)
    ok(seen.map((x) => x.step).join() === '1,2,2,3,3,2,2,1', `${tag}: the step's words follow the Duo (${seen.map((x) => x.step)})`)
    ok(seen[1].land === 0 && seen[1].lit === 0 && seen[2].land === 1 && seen[3].lit === 1 && seen[4].lit === 1,
      `${tag}: the inner screen lights only once the Duo is open: landscape, then upright (${seen.map((x) => `${x.land}/${x.lit}`)})`)
    ok(!seen[3].them && seen[4].you && seen[4].them && !seen[5].you && !seen[5].them,`${tag}: each half picks its language on the way down, and goes back to its list on the way up`)
    // The screens are live, like the other demos: the captions move on their own while the Duo is in view.
    await duoAt(0.05); const before = (await duoAt(0.05)).lines; await wait(dp, 2500); const after = (await duoAt(0.05)).lines
    ok(before && after && before !== after, `${tag}: the folded screen's captions type in live`)
    await duoAt(1); await wait(dp, 3000); const t1 = (await duoAt(1)).talk; await wait(dp, 2000); const t2 = (await duoAt(1)).talk
    ok(t1 && t2 && t1 !== t2, `${tag}: the split's two halves fill with the conversation`)
    ok(seen.every((x) => x.sw <= w), `${tag}: the Duo never makes the page scroll sideways (${seen.map((x) => x.sw)})`)
    // The iPad's translation results grow as bars, the best translator marked in each row.
    await dp.goto(BASE + '#translation'); await scrollThrough(dp); await wait(dp, 800)
    await checkBars(dp, `${tag} iPad`, 18, 6)
    ok(errors.length === 0, `${tag}: no page errors (${errors.join('; ')})`)
    await dc.close()
  }

  // ── Reduce Motion: everything in place at once, nothing plays by itself ───────
  const rm = await browser.newContext({ viewport: { width: 1280, height: 900 }, reducedMotion: 'reduce' })
  const rp = await rm.newPage()
  await rp.goto(BASE); await rp.waitForSelector('[data-demo][data-ready]'); await wait(rp, 3000)
  ok((await state(rp)) === 'idle', `reduced motion: the demo waits for a tap (state ${await state(rp)})`)
  ok((await hiddenText(rp)).length === 0, `reduced motion: home text hidden or moved without scrolling: ${(await hiddenText(rp)).slice(0, 4).join(' | ')}`)
  ok(await rp.locator('[data-reveal]').count() === 0, 'reduced motion: nothing is set to rise in')
  const s0 = await rp.locator('[data-sample]').evaluate((e) => getComputedStyle(e).getPropertyValue('--s-bg').trim())
  await rp.evaluate(() => document.querySelector('[data-sample]').scrollIntoView({ behavior: 'instant' })); await wait(rp, 3000)
  ok(s0 === await rp.locator('[data-sample]').evaluate((e) => getComputedStyle(e).getPropertyValue('--s-bg').trim()), 'reduced motion: the sample does not play by itself')
  await rp.goto(BASE + 'versions.html#v1-1'); await wait(rp, 200)
  ok((await hiddenText(rp)).length === 0, `reduced motion: Versions text hidden or moved: ${(await hiddenText(rp)).slice(0, 4).join(' | ')}`)
  const grown = await rp.$$eval('[data-bar] .bar-fill', (bs) => bs.every((b) => getComputedStyle(b).transform === 'none' || getComputedStyle(b).transform === 'matrix(1, 0, 0, 1, 0, 0)'))
  ok(grown, 'reduced motion: bars are full at once')
  const counted = await rp.$$eval('[data-count]', (es) => es.every((e) => e.textContent === e.dataset.count))
  ok(counted, 'reduced motion: numbers show their real value at once')
  await rp.screenshot({ path: `${OUT}/motion-versions-reduced.png` })
  await rp.goto(BASE + '#translation'); await wait(rp, 300)
  ok(await rp.$eval('.t-still', (e) => !e.hidden && e.complete && e.naturalWidth > 0) && await rp.$eval('[data-dx="pad"]', (e) => e.hidden), 'reduced motion: the iPad shows the app\'s own face to face as a still')
  ok(await rp.$eval('.tablet', (e) => !e.hasAttribute('data-turned')), 'reduced motion: the iPad does not turn by itself')
  ok(await rp.$eval('[data-duo-stage]', (e) => e.hidden) && await rp.$eval('[data-duo-stills]', (e) => !e.hidden && e.getClientRects().length > 0), 'reduced motion: the Duo shows as two still pictures, no scroll animation')
  ok(await rp.$eval('.duo-section', (e) => !e.classList.contains('is-scrolling')), 'reduced motion: the Duo section is not stretched for scrolling')
  await rm.close()

  // ── No JavaScript: every word and number shows ───────────────────────────────
  const nj = await browser.newContext({ viewport: { width: 1280, height: 900 }, javaScriptEnabled: false })
  const np = await nj.newPage()
  for (const page of ['', 'versions.html']) {
    await np.goto(BASE + page)
    ok((await hiddenText(np)).length === 0, `no JavaScript: ${page || 'home'} text hidden: ${(await hiddenText(np)).slice(0, 4).join(' | ')}`)
  }
  await np.goto(BASE)
  ok(await np.$$eval('[data-feature]', (ps) => ps.filter((x) => x.getClientRects().length).length) === 3, 'no JavaScript: every feature shows, one after the other')
  await nj.close()
} finally {
  await browser.close()
}
if (fails.filter(Boolean).length) { console.error('MOTION CHECK FAILED:\n- ' + fails.filter(Boolean).join('\n- ')); process.exit(1) }
console.log('motion check: ok')
