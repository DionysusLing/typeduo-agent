# 网页一次写入正文与格式

仅适用于采用本版 Agent 的可信页面。页面拥有者需引入 [atomic.js](atomic.js)。旧版 TypeDuo 1 接口并不启用此功能。旧版 1.1.113 Agent 仍可能分步写入，测试前先核对客户端版本。

## 接入

由页面在用户明确选择接收非敏感草稿后准备一个空白编辑器和一个专用的单行接收框。接收框放在表单和编辑器外，禁用自动填充，不要绑定保存、提交、遥测或输入记录。接收框临时包含可还原的正文和格式。页面必须自行判断用户授权、当前文稿、输入法组合状态以及是否允许编辑。禁止用页面传来的消息代替授权。

```js
import { armAtomic } from './atomic.js'

// view 为 Quill 2 实例或 ProseMirror EditorView
const field = view.root?.classList?.contains('ql-editor') ? view.root : view.dom
field.id = 'draft' // 保留或设置唯一、稳定的编辑器 ID
const port = document.createElement('input')
port.autocomplete = 'off'
document.querySelector('#receiver').append(port)
port.focus()
const release = armAtomic(port, view, () =>
  session.approvedFor(field) && !session.composing && !session.readOnly
)
if (!release) port.remove()
// 页面撤销授权或切换文稿时，调用 release?.() 并移除 port
```

示例中的 session 由宿主提供。编辑器 ID 须以英文字母开头，可带数字、下划线和短横线，最多 64 字符。使用安全顶层页面，保持接收框可见且聚焦，接收框不得预设 ID 或限制长度。每次准备仅在 60 秒内有效，失焦或页面离开时撤销。只在明确授权时准备，避免抢走其他控件的焦点。

Agent 核对网址、空编辑区与专用接收框，把正文和按 UTF-16 计数的格式范围一次交付。接收框标识用于关联本次操作，不能认证网站。页面复核授权并派发可取消的 beforeinput。Quill 调用一次 setContents，ProseMirror 派发一次文档事务。文字按字面插入。编辑器自身的模型更新才是保存来源。网站应避免在接收框、beforeinput、选区变化或页面重绘时额外保存。

## 验收

测试页见 [editor.js](../Tests/Web/editor.js)，真机回归见 [Tests](../Tests/README.md)。检查模型变化一次、保存一次、首版文字和格式均正确。未接入时 atomicEditorRequired 表示未派发。结果未知仅查原回执，禁止再发。重开匹配只能证明读取当时的内容。网站仍须自行处理其他写入者、保存失败和版本冲突。
