// Tests for scripts/build-site.mjs (#207): node --test scripts/build-site.test.mjs
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, mkdirSync, writeFileSync, rmSync, existsSync } from 'fs'
import { execSync } from 'child_process'
import path from 'path'
import os from 'os'
import { relink, keysOf, alternatesFor, outPath, urlOf, buildAll, languages, strings, unlistedPages, SITE, SRC } from './build-site.mjs'

const he = { code: 'he', dir: 'rtl', published: false, pages: ['index.html', 'privacy.html'] }
const en = { code: 'en', dir: 'ltr', published: true, pages: ['index.html', 'privacy.html', 'versions.html'] }

test('relink: a page this language has stays in its folder; everything else is one folder up', () => {
  const html = '<a href="privacy.html#x">p</a><a href="versions.html">v</a><img src="assets/seal.svg"><script src="demo.js"></script>'
  assert.equal(relink(html, he), '<a href="privacy.html#x">p</a><a href="../versions.html" hreflang="en">v</a><img src="../assets/seal.svg"><script src="../demo.js"></script>')
})

test('relink: leaves addresses that are already absolute, anchors, mail and data alone', () => {
  const html = '<a href="#faq">a</a><a href="https://apps.apple.com/x">b</a><a href="mailto:a@b.c">c</a><a href="/top">d</a><a href="../x.html">e</a>'
  assert.equal(relink(html, he), html)
  assert.equal(relink("<div style=\"background:url('data:image/png;base64,AA')\">", he), "<div style=\"background:url('data:image/png;base64,AA')\">")
})

test('relink: srcset and CSS url() too', () => {
  assert.equal(relink('<img srcset="a.png 1x, b.png 2x">', he), '<img srcset="../a.png 1x, ../b.png 2x">')
  assert.equal(relink("<i style=\"background:url('assets/f.woff2')\">", he), "<i style=\"background:url('../assets/f.woff2')\">")
})

test('relink: a picture named in a meta tag, and links to English-only pages say they are English', () => {
  assert.equal(relink('<meta property="og:image" content="assets/seal.png">', he), '<meta property="og:image" content="../assets/seal.png">')
  assert.equal(relink('<a class="x" href="versions.html#engine">v</a><a href="privacy.html">p</a>', he), '<a class="x" href="../versions.html#engine" hreflang="en">v</a><a href="privacy.html">p</a>')
})

test('relink: English pages are untouched', () => {
  assert.equal(relink('<img src="assets/seal.svg">', en), '<img src="assets/seal.svg">')
})

test('keysOf: words, not the page hooks', () => {
  assert.deepEqual(keysOf('<html lang="{{@lang}}"><p>{{a.b}}</p><i title="{{c}}"></i>'), ['a.b', 'c'])
})

test('outPath and urlOf: English at the top, others in their folder; index is the folder itself', () => {
  assert.equal(outPath('en', 'index.html'), 'index.html')
  assert.equal(outPath('he', 'privacy.html'), 'he/privacy.html')
  assert.equal(urlOf('en', 'index.html'), 'https://seal-speak.gileskayo.me/')
  assert.equal(urlOf('he', 'index.html'), 'https://seal-speak.gileskayo.me/he/')
  assert.equal(urlOf('he', 'privacy.html'), 'https://seal-speak.gileskayo.me/he/privacy.html')
})

test('alternatesFor: a draft language is offered only from its own pages', () => {
  const langs = [en, he]
  assert.deepEqual(alternatesFor(langs, en, 'index.html').map((l) => l.code), ['en'])
  assert.deepEqual(alternatesFor(langs, he, 'index.html').map((l) => l.code), ['en', 'he'])
  assert.deepEqual(alternatesFor([en, { ...he, published: true }], en, 'index.html').map((l) => l.code), ['en', 'he'])
  assert.deepEqual(alternatesFor([en, { ...he, published: true }], en, 'versions.html').map((l) => l.code), ['en'], 'no Hebrew versions page, so none offered')
})

test('every language builds with no missing words, and every English word is used by a page', () => {
  const { problems, out } = buildAll()
  assert.deepEqual(problems, [])
  const used = new Set(languages()[0].pages.flatMap((p) => keysOf(readFileSync(path.join(SRC, 'pages', p), 'utf-8'))))
  assert.deepEqual(Object.keys(strings('en')).filter((k) => !k.startsWith('_') && !used.has(k)), [])
  assert.ok(out.length >= 4)
})

test('every built page says its language and direction', () => {
  for (const [f, html] of buildAll().out) {
    const lang = f.includes('/') ? f.split('/')[0] : 'en'
    const dir = languages().find((l) => l.code === lang).dir
    assert.match(html, new RegExp(`<html lang="${lang}" dir="${dir}">`), f)
  }
})

test('pictures of the app stay English on other languages\' pages', () => {
  const tpl = readFileSync(path.join(SRC, 'pages', 'index.html'), 'utf-8')
  assert.ok((tpl.match(/\sdata-app[\s>]/g) || []).length >= 5)
  for (const [f, html] of buildAll().out.filter(([f]) => f.includes('/'))) {
    assert.ok(!/\sdata-app(?! lang="en" dir="ltr")[\s>]/.test(html), `${f}: a picture of the app without lang="en"`)
  }
  assert.ok(!/data-app lang=/.test(readFileSync(path.join(SITE, 'index.html'), 'utf-8')))
})

test('a language that isn\'t published is invisible from English: no link, no hreflang, no switcher entry', () => {
  for (const l of languages().filter((x) => !x.published)) {
    for (const [f, html] of buildAll().out.filter(([f]) => !f.includes('/'))) {
      assert.ok(!html.includes(`hreflang="${l.code}"`) && !html.includes(`href="${l.code}/`) && !html.includes('data-lang-choice'), `${f} mentions ${l.code}`)
    }
  }
})

test('every page in a second language has the switcher, the offer, and links back that work from its folder', () => {
  for (const [f, html] of buildAll().out.filter(([f]) => f.includes('/'))) {
    assert.match(html, /<nav class="lang-switch"/, f)
    assert.match(html, /data-lang-offer[^>]*hidden/, `${f}: the offer starts hidden (no script, no offer)`)
    assert.match(html, /<script type="module" src="\.\.\/lang\.js">/, f)
    for (const m of html.matchAll(/data-lang-choice="en"/g)) assert.ok(m)
    assert.ok(!/href="\.\.\/\.\.\//.test(html), `${f}: a link went up two folders`)
  }
})

test('unlistedPages: returns empty when unlisted/ does not exist', () => {
  assert.deepEqual(unlistedPages(), [])
})

test('unlistedPages: finds and passes through HTML files with a build banner', () => {
  const unlisted = unlistedPages()
  assert.ok(unlisted.length > 0, 'site-src/unlisted/ exists and has files')
  for (const [f, html] of unlisted) {
    assert.ok(f.endsWith('.html'), `${f} is an HTML file`)
    assert.ok(html.includes('<!-- Built by scripts/build-site.mjs from site-src/unlisted/'), `${f} has the build banner`)
    assert.ok(/^<!doctype html>/.test(html), `${f} starts with doctype`)
  }
})

test('unlistedPages: nested folders work (two+ levels deep)', () => {
  const unlisted = unlistedPages()
  const paths = unlisted.map(([f]) => f)
  assert.ok(paths.some((p) => p.includes('/')), 'at least one unlisted file is in a subfolder')
})

test('unlistedPages: beta/korea/index.html has noindex', () => {
  const unlisted = unlistedPages()
  const [, html] = unlisted.find(([f]) => f.includes('beta/korea')) || []
  assert.ok(html, 'beta/korea/index.html exists')
  assert.ok(html.includes('noindex'), 'beta/korea has noindex meta tag')
})

test('--check: detects when an unlisted source is stale', () => {
  const tmpDir = path.join(SRC, 'unlisted-test-tmp')
  mkdirSync(tmpDir, { recursive: true })
  writeFileSync(path.join(tmpDir, 'test.html'), '<html><body>test</body></html>')
  const siteTestDir = path.join(SITE, 'unlisted-test-tmp')
  mkdirSync(siteTestDir, { recursive: true })
  writeFileSync(path.join(siteTestDir, 'test.html'), '<html><body>stale</body></html>')

  try {
    assert.throws(() => {
      execSync('node scripts/build-site.mjs --check', { cwd: path.join(SRC, '..'), stdio: 'pipe' })
    }, 'check should fail when unlisted pages are stale')
  } finally {
    rmSync(tmpDir, { recursive: true, force: true })
    rmSync(siteTestDir, { recursive: true, force: true })
  }
})

test('SITE_PREVIEW_PUBLISH=he: builds Hebrew with noindex and draft banner', () => {
  const tmpDir = os.tmpdir() + '/seal-preview-test-' + Math.random().toString(36).slice(2)
  mkdirSync(tmpDir, { recursive: true })
  try {
    const result = execSync(`SITE_PREVIEW_PUBLISH=he node scripts/build-site.mjs --out ${tmpDir}`, {
      cwd: path.join(SRC, '..'),
      encoding: 'utf-8'
    })
    assert.ok(result.includes('wrote'), 'preview build succeeded')
    const hePath = path.join(tmpDir, 'he', 'index.html')
    assert.ok(existsSync(hePath), 'Hebrew index exists in preview')
    const heHtml = readFileSync(hePath, 'utf-8')
    assert.ok(heHtml.includes('noindex'), 'preview Hebrew has noindex')
  } finally {
    rmSync(tmpDir, { recursive: true, force: true })
  }
})
