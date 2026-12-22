// Экранная часть: показывает картинки и видео в чате, в карточке инструмента и под ответом.
// Формат и доступные модули описаны в пакете @deepseek-ai/dsh-client-modules.
window.__ModuleLoader__.load({ id: 'dsh-ru-media', factory: (require) => {
  const { createElement: h, useEffect, useState } = require('react')

  const TITLES = {
    generate_image: ['Рисую картинку…', 'Картинка'],
    edit_image: ['Меняю картинку…', 'Изменённая картинка'],
    animate_image: ['Делаю видео, это займёт минуту-две…', 'Видео'],
  }
  const TYPES = { png: 'image/png', jpg: 'image/jpeg', webp: 'image/webp', gif: 'image/gif', mp4: 'video/mp4' }

  const styles = {
    row: { display: 'flex', flexDirection: 'column', gap: 8, margin: '4px 0', minWidth: 0 },
    title: { color: 'var(--dsw-alias-label-secondary)', fontSize: 14, lineHeight: '22px' },
    error: { color: 'var(--dsw-alias-state-error-primary, #d33)', fontSize: 13, lineHeight: '20px', whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' },
    grid: { display: 'flex', flexWrap: 'wrap', gap: 8 },
    item: { margin: 0, maxWidth: '100%' },
    media: { display: 'block', maxWidth: '100%', maxHeight: 420, borderRadius: 12 },
    button: { display: 'block', padding: 0, border: 0, background: 'none', cursor: 'zoom-in', maxWidth: '100%' },
    path: { padding: 0, border: 0, background: 'none', cursor: 'pointer', font: 'inherit', fontSize: 12, lineHeight: '20px', color: 'var(--dsw-alias-label-tertiary)', textAlign: 'left', overflowWrap: 'anywhere' },
  }

  const fileName = path => path.split(/[\\/]/).pop()

  /** Готовые файлы из записи о вызове. Записи приходят из журнала, поэтому форма проверяется. */
  function filesOf(meta) {
    if (meta?.source !== 'dsh-ru-media' || !Array.isArray(meta.files)) return []
    return meta.files.filter(path => typeof path === 'string' && TYPES[path.split('.').pop()])
  }

  // Собирает файлы одного ответа: когда ответ готов, приложение сворачивает карточки
  // инструментов, и без этого картинки пропадали бы из виду.
  const turnMedia = {
    kind: 'ruMedia',
    match(event) {
      if (event.type === 'turn/start') return { id: String(event.data.turn), role: 'start' }
      if (event.type === 'tool/result' && filesOf(event.data.meta).length > 0) return { id: String(event.data.turn), role: 'update' }
      return null
    },
    start: (_context, match) => ({ turn: match.event.data.turn, files: [] }),
    update: (context, match) => match.event.type === 'tool/result'
      ? { ...context.state, files: [...new Set([...context.state.files, ...filesOf(match.event.data.meta)])] }
      : context.state,
    buildLocationData(context, scope, previous) {
      if (scope !== 'turn' || context.state === undefined) return null
      const { turn, files } = context.state
      if (previous?.kind === 'turn' && previous.turn === turn && previous.key === 'ruMedia' && previous.value === files) return previous
      return { kind: 'turn', turn, key: 'ruMedia', value: files }
    },
  }

  function Media({ path, sessionId, readFile, openFile }) {
    const [state, setState] = useState({})
    useEffect(() => {
      const abort = new AbortController()
      let url
      setState({})
      readFile(sessionId, path, abort.signal).then((data) => {
        if (abort.signal.aborted) return
        url = URL.createObjectURL(new Blob([data], { type: TYPES[path.split('.').pop()] }))
        setState({ url })
      }).catch(() => { if (!abort.signal.aborted) setState({ failed: true }) })
      return () => { abort.abort(); if (url) URL.revokeObjectURL(url) }
    }, [path, sessionId, readFile])

    const video = path.endsWith('.mp4')
    const name = fileName(path)
    return h('figure', { style: styles.item },
      state.failed && h('div', { style: styles.error }, 'Файл не открылся: возможно, его переместили или удалили.'),
      state.url && (video
        ? h('video', { src: state.url, controls: true, playsInline: true, preload: 'metadata', style: styles.media })
        : h('button', { type: 'button', style: styles.button, title: 'Открыть', onClick: () => openFile(path) },
          h('img', { src: state.url, alt: name, style: styles.media }))),
      h('button', { type: 'button', style: styles.path, title: path, onClick: () => openFile(path) }, name))
  }

  function Gallery({ files, ...props }) {
    return h('div', { style: styles.grid }, files.map(path => h(Media, { key: path, path, ...props })))
  }

  function TurnMedia({ turn, sessionId, readFile, openFile }) {
    const files = turn.data.get('ruMedia') ?? []
    return files.length === 0 ? null : h('div', { style: styles.row }, h(Gallery, { files, sessionId, readFile, openFile }))
  }

  function MediaRow({ toolName, phase, block, sessionId, readFile, openFile }) {
    const [running, done] = TITLES[toolName]
    if (phase !== 'result') return h('div', { style: styles.row }, h('div', { style: styles.title }, running))
    const files = filesOf(block.meta)
    if (files.length === 0) {
      const text = (block.content ?? []).filter(part => part?.type === 'text').map(part => part.text).join('\n')
      return h('div', { style: styles.row },
        h('div', { style: styles.title }, block.isError ? `${done}: не получилось` : done),
        h('div', { style: block.isError ? styles.error : styles.title }, text))
    }
    return h('div', { style: styles.row },
      h('div', { style: styles.title }, done),
      h(Gallery, { files, sessionId, readFile, openFile }))
  }

  return {
    name: 'dsh-ru-media',
    inject: ['slots', 'uiConversation', 'remote', 'remote.workspaceFiles'],
    apply(ctx) {
      const readFile = async (sessionId, path, signal) => {
        const result = await ctx.remote.workspaceFiles.readBytes(sessionId, path, {}, signal)
        if (!result.ok) throw result.error
        return result.value.data
      }
      const inject = sessionId => ({ sessionId, readFile })
      ctx.uiConversation.events.register(turnMedia)
      ctx.slots.inject('conversation.chat.turnTail', () => ctx.slots.register(
        { name: 'conversation.chat.turnTail', id: 'dsh-ru-media', inject }, TurnMedia))
      for (const key of Object.keys(TITLES)) {
        ctx.slots.inject('tool.call.toolview', () => ctx.slots.register(
          { name: 'tool.call.toolview', key, inject }, MediaRow))
      }
    },
  }
} })
