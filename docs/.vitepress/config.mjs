import { defineConfig } from 'vitepress'

const nav = [
  { text: '快速開始', link: '/start' },
  { text: '工具索引', link: '/tools' },
  { text: '版本對照', link: '/versions' },
  { text: 'README 規格', link: '/format' }
]

const guide = [
  { text: '安裝 Hub', link: '/start' },
  { text: '第一次啟動', link: '/guide/first-run' },
  { text: '更新工具', link: '/guide/update' },
  { text: '資料位置', link: '/guide/data' },
  { text: '常見問題', link: '/guide/faq' },
  { text: '名詞表', link: '/guide/glossary' }
]

const tools = [
  {
    text: 'KVM Scope',
    link: '/kvm-scope/',
    collapsed: true,
    items: [
      { text: '硬體與連線', link: '/kvm-scope/hardware' },
      { text: '控制列與鍵鼠', link: '/kvm-scope/control' },
      { text: 'HID 設定', link: '/kvm-scope/hid' },
      { text: '畫面解析與 BIOS 導航', link: '/kvm-scope/bios' },
      { text: 'OCR 與貼上文字', link: '/kvm-scope/ocr' },
      { text: '錄影與聲音', link: '/kvm-scope/recording' },
      { text: 'AI 操作（MCP）', link: '/kvm-scope/mcp' }
    ]
  },
  { text: 'Build Runner', link: '/build-runner' },
  { text: 'Code Flow', link: '/code-flow' },
  { text: 'Git Ref Manager', link: '/git-ref-manager' },
  { text: 'HLK Viewer', link: '/hlk-viewer' },
  { text: 'Script Editor', link: '/script-editor' },
  { text: 'Key Manager', link: '/key-manager' },
  { text: 'Agents Cfg Manager', link: '/cfg-manager' }
]

export default defineConfig({
  lang: 'zh-Hant-TW',
  title: 'Dev-Toolbox',
  description: 'Windows 開發工具指南',
  base: '/Dev-Toolbox/',
  // superpowers/ 是本機草稿，不進 repo 也不能被建置
  srcExclude: ['superpowers/**', 'deploy/**', 'scripts/**', '_generated/**', 'shots-todo.md'],
  head: [['link', { rel: 'icon', href: '/Dev-Toolbox/mark.svg', type: 'image/svg+xml' }]],
  themeConfig: {
    logo: '/mark.svg',
    nav,
    sidebar: [
      { text: '使用指南', items: guide },
      { text: '工具文件', items: tools }
    ],
    outline: { label: '本頁目錄' },
    sidebarMenuLabel: '選單',
    returnToTopLabel: '回到頂端',
    darkModeSwitchLabel: '深色模式',
    docFooter: { prev: '上一篇', next: '下一篇' },
    socialLinks: [{ icon: 'github', link: 'https://github.com/tpe28601/Dev-Toolbox' }],
    search: {
      provider: 'local',
      options: {
        translations: {
          button: { buttonText: '搜尋文件', buttonAriaLabel: '搜尋文件' },
          modal: {
            noResultsText: '查無結果',
            resetButtonTitle: '清除',
            footer: { selectText: '開啟', navigateText: '切換', closeText: '關閉' }
          }
        }
      }
    }
  }
})
