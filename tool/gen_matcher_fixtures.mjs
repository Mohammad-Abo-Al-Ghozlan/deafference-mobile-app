/**
 * Generates test/fixtures/matcher_parity.json from the WEB matcher itself
 * (src/components/site/phrase-library.ts), so the Dart port is checked against the source of
 * truth, not against a hand-written expectation. Run whenever the web matcher changes:
 *
 *   WEB_REPO=../Deafference-my-vision-fatima node tool/gen_matcher_fixtures.mjs
 *
 * The fixture holds normalize() cases, raw dice/coverage/score pairs, and full matchPhrase()
 * results (best phrase + per-phrase best scores for ranking) over the demo phrases plus
 * deterministic noisy variants (typos, dropped/swapped words, case, punctuation, Unicode forms).
 */
import { mkdtempSync, readFileSync, rmSync, writeFileSync, mkdirSync } from 'node:fs'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const repoDir = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const webRepo = resolve(process.env.WEB_REPO ?? join(repoDir, '..', 'Deafference-my-vision-fatima'))
const source = join(webRepo, 'src', 'components', 'site', 'phrase-library.ts')
const out = join(repoDir, 'test', 'fixtures', 'matcher_parity.json')
const esbuild = createRequire(join(repoDir, 'player', 'package.json'))('esbuild')

// Expose the module-private helpers for the fixture only; the matcher code itself is untouched.
const ts = `${readFileSync(source, 'utf8')}\nexport { dice, wordCoverage, STOPWORDS }\n`
const { code } = await esbuild.transform(ts, { loader: 'ts', format: 'esm', target: 'node20' })
const dir = mkdtempSync(join(tmpdir(), 'dfx-matcher-'))
const modulePath = join(dir, 'phrase-library.mjs')
writeFileSync(modulePath, code)
const lib = await import(pathToFileURL(modulePath).href)
rmSync(dir, { recursive: true, force: true })

// ── deterministic noise ─────────────────────────────────────────────────────────────────────────
function mulberry32(seed) {
  return () => {
    seed |= 0
    seed = (seed + 0x6d2b79f5) | 0
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}
const rand = mulberry32(20261126)
const pick = (xs) => xs[Math.floor(rand() * xs.length)]
const LATIN = 'abcdefghijklmnopqrstuvwxyz'
const ARABIC = 'ابتثجحخدذرزسشصضطظعغفقكلمنهوي'
function typo(text, alphabet) {
  const chars = [...text]
  const letters = chars.map((c, i) => (/\p{L}/u.test(c) ? i : -1)).filter((i) => i >= 0)
  if (!letters.length) return text
  const i = pick(letters)
  const op = Math.floor(rand() * 3)
  if (op === 0) chars[i] = pick([...alphabet])
  else if (op === 1) chars.splice(i, 1)
  else chars.splice(i, 0, pick([...alphabet]))
  return chars.join('')
}
function dropWord(text) {
  const words = text.split(' ')
  if (words.length < 3) return text
  words.splice(Math.floor(rand() * words.length), 1)
  return words.join(' ')
}
function swapWords(text) {
  const words = text.split(' ')
  if (words.length < 2) return text
  const i = Math.floor(rand() * (words.length - 1))
  ;[words[i], words[i + 1]] = [words[i + 1], words[i]]
  return words.join(' ')
}
const shout = (text) => text.toUpperCase()
const punctuate = (text) => `${pick(['', '¿', '"', '('])}${text}${pick(['?', '!', '...', '؟', '.', ')', ' ،'])}`

// ── inputs ──────────────────────────────────────────────────────────────────────────────────────
const handwritten = {
  en: [
    '', '   ', '?!', '...', 'please', 'please you your', 'a', 'it is',
    "Your appointment is at three o'clock", 'your appointment is at 3', 'appointment at 3', 'APPOINTMENT AT THREE',
    'your appointment is at three o’clock', 'appointment', 'what time is my appointment', 'the appointment time is three',
    'Where does it hurt?', 'where is the pain', 'were does it hurt', 'where hurts', 'pain', 'show me where it hurts please',
    'Please take a seat, the doctor will see you soon', 'please sit down', 'sit down', 'the doctor will see you', 'doctor soon',
    'Do you have any allergies?', 'any allergies', 'are you allergic to anything', 'allergic', 'alergies',
    'Please show me your ID card', 'id please', 'can i see your id', 'ID', 'show id card', 'identification please',
    'Take this medicine twice a day', 'two times a day', 'twice daily', 'medicine', 'take it twice a day after food',
    'Your gate has changed', 'gate change', 'the gate has changed to b12', 'gate', 'which gate',
    'Do you need an interpreter?', 'interpreter', 'would you like an interpreter', 'need interpreter', 'sign language interpreter',
    'We are calling an ambulance', 'call an ambulance', 'ambulance is coming', 'ambulance', 'call the police',
    'Thank you, have a nice day', 'thanks', 'thank you', 'thank you very much', 'thankyou', 'have a nice day',
    'hello', 'good morning', 'how are you', 'the weather is nice today', 'I would like to open a bank account',
    'where is the pharmacy', 'take a seat', 'your', 'the the the', 'appointment appointment appointment',
    'ｔｈａｎｋ ｙｏｕ', 'thank you', 'ﬁve', 'gate​change', 'café', 'café', 'naïve interpreter',
    'APPOINTMENT ② O’CLOCK', 'thank-you', 'thank_you', "o'clock", 'id-card', '3 o clock appointment',
    'appointment at ٣', 'medicine ٢ times', 'gate #12', 'gate №5', 'ambulance™', 'x² y³', '½ dose medicine',
  ],
  ar: [
    '', 'من فضلك', 'هل', 'في',
    'موعدك عند الساعة الثالثة', 'موعدك الساعة الثالثة', 'مَوْعِدُكَ عِنْدَ السَّاعَةِ الثَّالِثَةِ', 'موعد', 'الساعه الثالثه',
    'أين تشعر بالألم؟', 'اين تشعر بالالم', 'إين الألم', 'أين الألم', 'ألم', 'وين الألم',
    'تفضّل بالجلوس، سيراك الطبيب قريبًا', 'تفضل بالجلوس', 'اجلس من فضلك', 'الطبيب قريبا', 'سيراك الطبيب',
    'هل لديك أي حساسية؟', 'حساسيه', 'هل عندك حساسية', 'حساسية',
    'من فضلك أرني بطاقة هويتك', 'بطاقة الهوية', 'ارني هويتك', 'الهوية من فضلك',
    'تناول هذا الدواء مرتين في اليوم', 'الدواء مرتين يوميا', 'مرتين في اليوم', 'دواء',
    'تغيّرت بوابتك', 'تغيرت البوابة', 'البوابة', 'بوابتك تغيرت',
    'هل تحتاج إلى مترجم؟', 'هل تحتاج الى مترجم', 'مترجم', 'تحتاج مترجم لغة إشارة',
    'نحن نتصل بالإسعاف', 'اتصل بالإسعاف', 'الاسعاف', 'إسعاف',
    'شكرًا لك، يومك سعيد', 'شكرا', 'شكراً جزيلاً', 'شكــــرا', 'يومك سعيد',
    'مرحبا', 'كيف حالك', 'أريد فتح حساب بنكي',
    'ﺷﻜﺮﺍ', 'ﻻ', 'أين الألم', 'آ', 'ؤَ', 'شك‍را', 'موعدك ٣', 'موعدك ۳',
    'thank you', 'شكرا thank you', 'هل لديك أي حساسيّة؟؟', 'مستشفى', 'صيدلية',
  ],
}

const variants = { en: [], ar: [] }
for (const phrase of lib.PHRASES) {
  for (const locale of ['en', 'ar']) {
    const bases = [phrase[locale], ...(phrase.aliases?.[locale] ?? [])]
    const alphabet = locale === 'en' ? LATIN : ARABIC
    for (const base of bases) {
      variants[locale].push(base, typo(base, alphabet), typo(typo(base, alphabet), alphabet), dropWord(base), swapWords(base), punctuate(base))
      if (locale === 'en') variants[locale].push(shout(base), punctuate(typo(base, alphabet)))
    }
  }
}

// ── evaluate the web matcher ────────────────────────────────────────────────────────────────────
const unique = (xs) => [...new Set(xs)]
const phrases = lib.PHRASES.map((p) => ({ id: p.id, text: { en: p.en, ar: p.ar }, aliases: { en: p.aliases?.en ?? [], ar: p.aliases?.ar ?? [] } }))

function perPhrase(input, locale) {
  const query = lib.normalize(input)
  if (!query) return []
  return lib.PHRASES.map((p) => {
    const candidates = [p[locale], ...(p.aliases?.[locale] ?? [])].map(lib.normalize)
    let best = 0
    for (const c of candidates) best = Math.max(best, Math.max(lib.dice(query, c), 0.9 * lib.wordCoverage(query, c)))
    return best
  })
}

const match = []
for (const locale of ['en', 'ar']) {
  for (const input of unique([...handwritten[locale], ...variants[locale]])) {
    const r = lib.matchPhrase(input, locale)
    match.push({ locale, input, best: r ? { id: r.phrase.id, score: r.score } : null, scores: perPhrase(input, locale) })
  }
}

const normalizeInputs = unique([...handwritten.en, ...handwritten.ar, ...lib.PHRASES.flatMap((p) => [p.en, p.ar, ...(p.aliases?.en ?? []), ...(p.aliases?.ar ?? [])])])
const normalize = normalizeInputs.map((input) => ({ input, output: lib.normalize(input) }))

const pairs = []
for (let i = 0; i < 200; i += 1) {
  const locale = rand() < 0.5 ? 'en' : 'ar'
  const a = lib.normalize(pick([...handwritten[locale], ...variants[locale]]))
  const p = pick(lib.PHRASES)
  const b = lib.normalize(pick([p[locale], ...(p.aliases?.[locale] ?? [])]))
  pairs.push({ a, b, dice: lib.dice(a, b), coverage: lib.wordCoverage(a, b) })
}

const fixture = {
  generatedFrom: 'src/components/site/phrase-library.ts',
  note: 'Generated by tool/gen_matcher_fixtures.mjs. Do not edit by hand.',
  threshold: lib.MATCH_THRESHOLD,
  stopwords: [...lib.STOPWORDS],
  phrases,
  normalize,
  pairs,
  match,
}
mkdirSync(dirname(out), { recursive: true })
writeFileSync(out, `${JSON.stringify(fixture, null, 1)}\n`)
console.log(`${out}: ${normalize.length} normalize, ${pairs.length} pairs, ${match.length} match cases`)
