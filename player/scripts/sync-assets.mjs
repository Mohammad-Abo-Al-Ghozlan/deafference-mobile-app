/**
 * Copies the binary assets the player needs from the web repo's public/asl into
 * assets/player/asl, and writes assets/player/asl/ASSETS.json with each file's size and sha256
 * so a changed asset shows up in review. Run after the web repo updates its avatar, library,
 * recognizer or Holistic build.
 *
 *   WEB_REPO=../Deafference-my-vision-fatima npm run sync-assets
 */
import { createHash } from 'node:crypto'
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { dirname, join, relative, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const playerDir = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const repoDir = resolve(playerDir, '..')
const webRepo = resolve(process.env.WEB_REPO ?? join(repoDir, '..', 'Deafference-my-vision-fatima'))
const source = join(webRepo, 'public', 'asl')
const target = join(repoDir, 'assets', 'player', 'asl')

const FILES = [
  'models/deafference-avatar-web.glb',
  'sign-library/sign-library.json',
  'sign-library/sign-library.bin.gz',
  'sign-library/rig.json',
  'recognizer/recognizer.json',
  'recognizer/weights.bin',
]
const HOLISTIC = 'mediapipe/0.5.1675471629'
// Parity fixture exported with the same recognizer weights; used by npm run smoke, never bundled.
const PARITY = ['tests/asl/fixtures/recognizer-parity.json.gz', join(playerDir, 'fixtures', 'recognizer-parity.json.gz')]

if (!existsSync(source)) {
  console.error(`WEB_REPO has no public/asl: ${webRepo}`)
  process.exit(1)
}

rmSync(target, { recursive: true, force: true })
for (const file of FILES) {
  mkdirSync(dirname(join(target, file)), { recursive: true })
  cpSync(join(source, file), join(target, file))
}
cpSync(join(source, HOLISTIC), join(target, HOLISTIC), { recursive: true })
mkdirSync(dirname(PARITY[1]), { recursive: true })
cpSync(join(webRepo, PARITY[0]), PARITY[1])

const walk = (dir) => readdirSync(dir).flatMap((name) => (statSync(join(dir, name)).isDirectory() ? walk(join(dir, name)) : [join(dir, name)]))
const manifest = walk(target)
  .filter((path) => !path.endsWith('ASSETS.json'))
  .sort()
  .map((path) => ({ path: relative(target, path).split('\\').join('/'), bytes: statSync(path).size, sha256: createHash('sha256').update(readFileSync(path)).digest('hex') }))
writeFileSync(join(target, 'ASSETS.json'), `${JSON.stringify({ source: 'web repo public/asl', files: manifest }, null, 2)}\n`)
console.log(`Synced ${manifest.length} files (${(manifest.reduce((s, f) => s + f.bytes, 0) / 1e6).toFixed(1)} MB) -> ${target}`)
