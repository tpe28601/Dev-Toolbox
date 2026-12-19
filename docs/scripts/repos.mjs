// 官方工具清單以 .gitmodules 為準：tools/ 底下還有未登記的本機工具，不能出現在公開文件。
import { readFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

export const docsDir = resolve(dirname(fileURLToPath(import.meta.url)), '..')
export const rootDir = resolve(docsDir, '..')

// 文件順序與對應頁面
export const pages = {
  'kvm-scope': '/kvm-scope/',
  'build-runner': '/build-runner',
  'code-flow': '/code-flow',
  'git-ref-manager': '/git-ref-manager',
  'hlk-viewer': '/hlk-viewer',
  'script-editor': '/script-editor',
  'key-manager': '/key-manager',
  'agents-cfg-manager': '/cfg-manager'
}

export function submodules() {
  const text = readFileSync(join(rootDir, '.gitmodules'), 'utf8')
  return [...text.matchAll(/path = (\S+)\s+url = (\S+?)(?:\.git)?\s/g)]
    .map(([, path, url]) => ({ path, url, dir: join(rootDir, path) }))
}
