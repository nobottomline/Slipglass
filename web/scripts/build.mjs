// Builds the two WKWebView pages as classic scripts. WebKit refuses ES modules
// on file URLs, so nothing here may emit type="module".
import { build } from 'esbuild'
import { execFile } from 'node:child_process'
import { copyFile, cp, mkdir, readFile, rm, stat, writeFile } from 'node:fs/promises'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { promisify } from 'node:util'

const web = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const modules = resolve(web, '../node_modules')
const dist = join(web, 'dist')
const run = promisify(execFile)

await rm(dist, { recursive: true, force: true })
await mkdir(dist, { recursive: true })

const [result] = await Promise.all([
  build({
    entryPoints: { panel: join(web, 'src/panel/main.tsx'), settings: join(web, 'src/settings/main.tsx') },
    outdir: dist,
    bundle: true,
    format: 'iife',
    target: 'safari18',
    jsx: 'automatic',
    minify: true,
    legalComments: 'none',
    define: { 'process.env.NODE_ENV': '"production"' },
    metafile: true,
    logLevel: 'warning',
  }),
  run(join(modules, '.bin/tailwindcss'), [
    '--input', join(web, 'src/styles/ui.css'), '--output', join(dist, 'ui.css'), '--minify',
  ], { cwd: web }),
  copyFile(join(web, 'html/panel.html'), join(dist, 'panel.html')),
  copyFile(join(web, 'html/settings.html'), join(dist, 'settings.html')),
  copyFile(join(modules, 'katex/dist/katex.min.css'), join(dist, 'katex.min.css')),
  // Safari picks the first supported source, always woff2.
  cp(join(modules, 'katex/dist/fonts'), join(dist, 'fonts'), {
    recursive: true,
    filter: path => !/\.(ttf|woff)$/.test(path),
  }),
])

// Every package that reached a bundle ships with its license text.
const packages = [...new Set(Object.keys(result.metafile.inputs)
  .map(path => path.match(/.*node_modules\/((?:@[^/]+\/)?[^/]+)\//)?.[1])
  .filter(Boolean))].sort()
const notices = await Promise.all(packages.map(async name => {
  const root = join(modules, name)
  const { version, license } = JSON.parse(await readFile(join(root, 'package.json'), 'utf8'))
  for (const file of ['LICENSE', 'LICENSE.md', 'license', 'LICENSE.txt']) {
    try { return `${name} ${version}\n\n${(await readFile(join(root, file), 'utf8')).trim()}` } catch {}
  }
  return `${name} ${version}\n\n${license} license.`
}))
await writeFile(join(dist, 'THIRD-PARTY-NOTICES.txt'), notices.join('\n\n' + '-'.repeat(72) + '\n\n') + '\n')

for (const page of ['panel.html', 'settings.html']) {
  const html = await readFile(join(dist, page), 'utf8')
  if (html.includes('type="module"') || !html.includes("default-src 'none'; script-src 'self'")) {
    throw new Error(`${page} would not load in WKWebView`)
  }
}
for (const name of ['panel.html', 'panel.js', 'settings.html', 'settings.js', 'ui.css', 'katex.min.css']) {
  const { size } = await stat(join(dist, name))
  console.log(name.padEnd(16), (size / 1024).toFixed(1).padStart(7), 'KB')
}
