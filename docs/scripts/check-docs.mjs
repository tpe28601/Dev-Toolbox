// 文件通用檢查：用語、連結、圖片、README 範本。不含任何公司關鍵字（那一份用 check-private.ps1）。
// --submodules-warn：子 repo 的 README 問題只警告。主 repo 的子模組指標還沒更新時，CI 看到的是舊 README。
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { dirname, join, relative } from 'node:path'
import { docsDir, rootDir, submodules } from './repos.mjs'

const submodulesWarn = process.argv.includes('--submodules-warn')
const site = 'https://tpe28601.github.io/Dev-Toolbox/'
const sections = ['功能', '需求', '安裝與更新', '快速開始', '文件', '資料存放位置', '開發與測試', '授權']
const maxReadmeLines = 80
const banned = [
  [/測試機|目標機/, '請改用 SUT'],
  [/這次審查|這次實測|本次快照|資料為虛構|只測 loopback|證據界線|已依原始碼核對|專案作者驗證/, '寫給審查者的說明']
]
const todoFile = join(docsDir, 'shots-todo.md')
const shotsTodo = existsSync(todoFile) ? readFileSync(todoFile, 'utf8') : ''
const errors = []
const warnings = []
const rel = (file) => relative(rootDir, file).replaceAll('\\', '/')

function walk(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name)
    if (entry.isDirectory()) {
      return ['node_modules', '.vitepress', 'superpowers', '_generated', 'public', 'deploy', 'scripts'].includes(entry.name) ? [] : walk(path)
    }
    return entry.name.endsWith('.md') ? [path] : []
  })
}

const withoutFences = (text) => text.replace(/^```[\s\S]*?^```/gm, (block) => block.replace(/[^\n]/g, ''))
// 和 VitePress 預設的標題錨點規則相同
const slug = (title) => title.normalize('NFKD').replace(/[\u0300-\u036F]/g, '').replace(/[\u0000-\u001f]/g, '')
  .replace(/[\s~`!@#$%^&*()\-_+=[\]{}|\\;:"'“”‘’<>,.?/]+/g, '-').replace(/-{2,}/g, '-').replace(/^-+|-+$/g, '')
  .replace(/^(\d)/, '_$1').toLowerCase()

function anchors(file) {
  return [...withoutFences(readFileSync(file, 'utf8')).matchAll(/^#{1,6}\s+(.+?)\s*$/gm)].map(([, title]) => {
    const custom = title.match(/\{#([^}]+)\}$/)
    return custom ? custom[1] : slug(title.replace(/`|\*\*/g, '').replace(/\[([^\]]*)\]\([^)]*\)/g, '$1'))
  })
}

function resolvePage(from, path) {
  const base = path === '' ? from : path.startsWith('/') ? join(docsDir, path) : join(dirname(from), path)
  return [base, `${base}.md`, join(base, 'index.md')].find((p) => p.endsWith('.md') && existsSync(p))
}

function checkSiteLink(file, target, report) {
  const [path, hash] = decodeURI(target).split('#')
  const page = resolvePage(file, path.replace(/\.html$/, ''))
  if (!page) report(`壞連結：${target}`)
  else if (hash && !anchors(page).includes(hash)) report(`找不到錨點：${target}`)
}

function checkFile(file, { readme = false, report }) {
  const text = withoutFences(readFileSync(file, 'utf8').replace(/^\uFEFF/, ''))
  text.split('\n').forEach((line, i) => {
    for (const [pattern, reason] of banned) {
      const hit = line.match(pattern)
      if (hit) report(`第 ${i + 1} 行「${hit[0]}」：${reason}`)
    }
  })
  const targets = [...text.matchAll(/(!?)\[[^\]]*\]\(([^)\s]+)[^)]*\)/g)].map(([, image, target]) => ({ image: !!image, target }))
  targets.push(...[...text.matchAll(/^\s*(?:- )?(?:link|src): (\S+)/gm)].map(([, target]) => ({ image: target.endsWith('.svg'), target })))
  for (const [, shot] of text.matchAll(/<Shot\s+file="([^"]+)"/g)) {
    if (!existsSync(join(docsDir, 'public', 'shots', shot)) && !shotsTodo.includes(shot)) report(`缺圖：shots/${shot}（還沒拍的要列在 docs/shots-todo.md）`)
  }
  for (const { image, target } of targets) {
    if (target.startsWith(site)) {
      const path = target.slice(site.length - 1)
      if (image) { if (!existsSync(join(docsDir, 'public', path))) report(`缺圖：${target}`) }
      else checkSiteLink(join(docsDir, 'index.md'), path, report)
    } else if (/^(https?:|mailto:)/.test(target)) continue
    else if (image) {
      const path = target.startsWith('/') ? join(docsDir, 'public', target) : join(dirname(file), target)
      if (!existsSync(path)) report(`缺圖：${target}`)
    } else if (readme) {
      if (!target.startsWith('#') && !existsSync(join(dirname(file), decodeURI(target.split('#')[0])))) report(`壞連結：${target}`)
    } else checkSiteLink(file, target, report)
  }
  return text
}

function checkReadme(file, report) {
  if (!existsSync(file)) return report('找不到 README.md')
  const text = checkFile(file, { readme: true, report })
  const found = [...text.matchAll(/^## (.+?)\s*$/gm)].map(([, title]) => title)
  if (found.join('|') !== sections.join('|')) report(`二級標題應為：${sections.join('、')}；目前是：${found.join('、')}`)
  const lines = readFileSync(file, 'utf8').trimEnd().split('\n').length
  if (lines > maxReadmeLines) report(`共 ${lines} 行，上限 ${maxReadmeLines} 行`)
}

const docs = walk(docsDir)
for (const file of docs) checkFile(file, { report: (message) => errors.push(`${rel(file)}：${message}`) })
const rootReadme = join(rootDir, 'README.md')
checkReadme(rootReadme, (message) => errors.push(`README.md：${message}`))
for (const { path, dir } of submodules()) {
  checkReadme(join(dir, 'README.md'), (message) => (submodulesWarn ? warnings : errors).push(`${path}/README.md：${message}`))
}

for (const message of warnings) console.warn(`警告 ${message}`)
for (const message of errors) console.error(`錯誤 ${message}`)
console.log(`檢查 ${docs.length} 頁文件和 ${submodules().length + 1} 份 README：${errors.length} 個錯誤，${warnings.length} 個警告`)
process.exit(errors.length ? 1 : 0)
