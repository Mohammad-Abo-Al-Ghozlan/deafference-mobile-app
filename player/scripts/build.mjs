/**
 * Builds the WebView player into assets/player/ from this folder's sources and the web repo's
 * engine (src/lib/asl). The engine is snapshotted into player/.engine (gitignored) so the
 * bundle and `npm run typecheck` read the same files, and its commit lands in ENGINE_VERSION.
 *
 *   WEB_REPO=../Deafference-my-vision-fatima npm run build
 */
import { build } from 'esbuild'
import { execFileSync } from 'node:child_process'
import { cpSync, existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const playerDir = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const repoDir = resolve(playerDir, '..')
const outDir = join(repoDir, 'assets', 'player')
const webRepo = resolve(process.env.WEB_REPO ?? join(repoDir, '..', 'Deafference-my-vision-fatima'))
const engineDir = join(webRepo, 'src', 'lib', 'asl')

if (!existsSync(join(engineDir, 'motion', 'library', 'clips.ts'))) {
  console.error(`WEB_REPO does not contain the engine at src/lib/asl: ${webRepo}`)
  process.exit(1)
}

const engineCopy = join(playerDir, '.engine')
rmSync(engineCopy, { recursive: true, force: true })
cpSync(engineDir, engineCopy, { recursive: true })

let engineVersion = process.env.ENGINE_VERSION ?? 'unknown'
if (!process.env.ENGINE_VERSION) {
  try {
    const sha = execFileSync('git', ['-C', webRepo, 'rev-parse', '--short', 'HEAD'], { encoding: 'utf8' }).trim()
    const dirty = execFileSync('git', ['-C', webRepo, 'status', '--porcelain', '--', 'src/lib/asl'], { encoding: 'utf8' }).trim()
    engineVersion = dirty ? `${sha}-dirty` : sha
  } catch {
    console.warn('WEB_REPO is not a git checkout; ENGINE_VERSION is "unknown". Set ENGINE_VERSION to record it.')
  }
}
writeFileSync(join(playerDir, 'ENGINE_VERSION'), `${engineVersion}\n`)

mkdirSync(outDir, { recursive: true })
await build({
  entryPoints: [join(playerDir, 'src', 'main.ts')],
  tsconfig: join(playerDir, 'tsconfig.json'),
  bundle: true,
  format: 'iife',
  platform: 'browser',
  target: ['es2020', 'chrome90', 'safari16'],
  minify: true,
  sourcemap: false,
  legalComments: 'eof',
  outfile: join(outDir, 'player.js'),
  define: { __ENGINE_VERSION__: JSON.stringify(engineVersion) },
  logLevel: 'info',
})
cpSync(join(playerDir, 'index.html'), join(outDir, 'index.html'))
cpSync(join(playerDir, 'player.css'), join(outDir, 'player.css'))
console.log(`Player built with engine ${engineVersion} -> ${outDir}`)
