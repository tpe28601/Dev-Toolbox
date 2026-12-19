// 建置前讀 Hub 與各官方工具的 tool.json，產生版本對照表（_generated/versions.md，不進 git）。
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { docsDir, pages, rootDir, submodules } from './repos.mjs'

const readTool = (dir) => JSON.parse(readFileSync(join(dir, 'tool.json'), 'utf8').replace(/^\uFEFF/, ''))
const runtimeNames = { python: 'Python', powershell: 'Windows PowerShell', exe: 'Windows' }
const row = (tool, page, url) =>
  `| [${tool.name}](${page}) | ${tool.version} | ${runtimeNames[tool.runtime.kind]} ${tool.runtime.min ?? ''} 以上 | ${tool.web?.defaultPort ?? '—'} | [Releases](${url}/releases) · [CHANGELOG](${url}/blob/main/CHANGELOG.md) |`

const tools = submodules().map(({ path, url, dir }) => {
  if (!existsSync(join(dir, 'tool.json'))) {
    console.error(`找不到 ${path}/tool.json，請先執行 git submodule update --init`)
    process.exit(1)
  }
  return { tool: readTool(dir), url }
})

const order = Object.keys(pages)
for (const { tool } of tools) {
  if (!order.includes(tool.id)) {
    console.error(`${tool.id} 沒有對應的文件頁，請補進 scripts/repos.mjs`)
    process.exit(1)
  }
}
tools.sort((a, b) => order.indexOf(a.tool.id) - order.indexOf(b.tool.id))

const lines = [
  '| 工具 | 版本 | 執行環境 | 預設 port | 下載與變更 |',
  '| --- | --- | --- | --- | --- |',
  row(readTool(rootDir), '/start', 'https://github.com/tpe28601/Dev-Toolbox'),
  ...tools.map(({ tool, url }) => row(tool, pages[tool.id], url))
]
mkdirSync(join(docsDir, '_generated'), { recursive: true })
writeFileSync(join(docsDir, '_generated', 'versions.md'), lines.join('\n') + '\n')
console.log(`版本對照表：Hub 和 ${tools.length} 個工具`)
