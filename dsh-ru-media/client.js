// Экранная часть: выбор модели рядом с чат-моделью и показ картинок и видео в чате,
// в карточке инструмента и под ответом.
// Формат и доступные модули описаны в пакете @deepseek-ai/dsh-client-modules.
window.__ModuleLoader__.load({ id: 'dsh-ru-media', factory: (require) => {
  const { createElement: h, useEffect, useState, useSyncExternalStore } = require('react')
  const { Menu, Tooltip, IconCheckOutlineRegular, IconChevronDownOutlineRegular } = require('@deepseek-ai/dsh-client-ui-primitives')

  const NAMES = {
    'z-image-turbo': 'Z-Image Turbo',
    'seedream-v5-5-edit': 'Seedream 5.5',
    'minimax-h3-chili-image-to-video': 'MiniMax H3 Chili',
  }
  // Выбирать можно только рисование: правку умеет один Seedream, видео один MiniMax.
  const DRAW_NOTES = {
    'z-image-turbo': 'Alibaba, быстрая, $0.01 за картинку',
    'seedream-v5-5-edit': 'ByteDance, мощнее, около $0.04 за картинку',
  }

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
    picker: { display: 'inline-flex', alignItems: 'center', gap: 6, padding: 0, border: 0, background: 'none', cursor: 'pointer', height: 28, font: 'inherit', fontSize: 13, lineHeight: '20px', color: 'var(--dsw-alias-label-secondary)', whiteSpace: 'nowrap' },
    option: { display: 'flex', flexDirection: 'column', padding: '2px 0', whiteSpace: 'normal' },
    only: { display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, width: '100%' },
    note: { fontSize: 12, lineHeight: '18px', color: 'var(--dsw-alias-label-tertiary)' },
    path: { padding: 0, border: 0, background: 'none', cursor: 'pointer', font: 'inherit', fontSize: 12, lineHeight: '20px', color: 'var(--dsw-alias-label-tertiary)', textAlign: 'left', overflowWrap: 'anywhere' },
  }

  // В окне обычной ширины полное имя вытеснило бы имя чат-модели, поэтому там короткое и без стрелки,
  // а в узком остаётся один значок.
  // Если тесно и так, приложение прячет имена обеих моделей через свою переменную.
  const SHORT_NAMES = { 'z-image-turbo': 'Z-Image', 'seedream-v5-5-edit': 'Seedream' }
  const PICKER_CSS = '.dsh-ru-media-full { display: var(--dsh-composer-model-text-display, inline) }'
    + '.dsh-ru-media-full + .dsh-ru-media-short { display: none }'
    + '@container (max-width: 750px) { .dsh-ru-media-full, .dsh-ru-media-short ~ svg { display: none }'
    + ' .dsh-ru-media-full + .dsh-ru-media-short { display: var(--dsh-composer-model-text-display, inline) } }'
    + '@container (max-width: 692px) { .dsh-ru-media-full + .dsh-ru-media-short { display: none } .dsh-ru-media-short ~ svg { display: inline } }'

  const fileName = path => path.split(/[\\/]/).pop()

  /** Готовые файлы из записи о вызове. Записи приходят из журнала, поэтому форма проверяется. */
  function filesOf(meta) {
    if (meta?.source !== 'dsh-ru-media' || !Array.isArray(meta.files)) return []
    const model = NAMES[meta.model] ?? String(meta.model ?? '')
    return meta.files.filter(path => typeof path === 'string' && TYPES[path.split('.').pop()]).map(path => ({ path, model }))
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
      ? { ...context.state, files: [...context.state.files, ...filesOf(match.event.data.meta)] }
      : context.state,
    buildLocationData(context, scope, previous) {
      if (scope !== 'turn' || context.state === undefined) return null
      const { turn, files } = context.state
      if (previous?.kind === 'turn' && previous.turn === turn && previous.key === 'ruMedia' && previous.value === files) return previous
      return { kind: 'turn', turn, key: 'ruMedia', value: files }
    },
  }

  function Media({ path, model, sessionId, readFile, openFile }) {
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
      h('button', { type: 'button', style: styles.path, title: path, onClick: () => openFile(path) }, model ? `${model} · ${name}` : name))
  }

  function Gallery({ files, ...props }) {
    return h('div', { style: styles.grid }, files.map(file => h(Media, { key: file.path, ...file, ...props })))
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

  function option(name, note) {
    return h('span', { style: styles.option }, name, h('span', { style: styles.note }, note))
  }

  /** Единственная модель для своего дела: отмечена всегда, нажатие просто закрывает меню. */
  function only(name, note) {
    return h('span', { style: styles.only }, option(name, note), h(IconCheckOutlineRegular, { size: 14 }))
  }

  /** Кнопка рядом с чат-моделью: чем рисовать, чем менять картинки и чем делать видео. */
  function ModelPicker({ subscribe, getModel, saveModel }) {
    const model = useSyncExternalStore(subscribe, getModel)
    const [open, setOpen] = useState(false)
    const [failed, setFailed] = useState(false)
    const select = async (id) => {
      setOpen(false)
      if (DRAW_NOTES[id]) setFailed(!await saveModel(id))
    }
    return h(Menu, {
      open,
      onClose: () => setOpen(false),
      selectedId: model,
      onSelect: select,
      align: 'end',
      side: 'top',
      portal: true,
      autoFocus: true,
      items: [
        { type: 'label', id: 'draw', text: 'Нарисовать с нуля' },
        ...Object.entries(DRAW_NOTES).map(([id, note]) => ({ id, label: option(NAMES[id], note) })),
        { type: 'separator', id: 'edit-line' },
        { type: 'label', id: 'edit', text: 'Изменить готовую картинку' },
        { id: 'edit-model', label: only('Seedream 5.5 Edit', 'ByteDance, около $0.04 за картинку') },
        { type: 'separator', id: 'video-line' },
        { type: 'label', id: 'video', text: 'Сделать видео из картинки' },
        { id: 'video-model', label: only('MiniMax H3 Chili', 'MiniMax, со звуком, $0.17 за 5 секунд') },
      ],
      anchor: h(Tooltip, { label: failed ? 'Выбор не сохранился, попробуйте ещё раз' : `Картинки и видео: ${NAMES[model]}`, side: 'top', delayMs: 500, portal: true },
        h('button', {
          type: 'button',
          style: failed ? { ...styles.picker, color: styles.error.color } : styles.picker,
          'aria-haspopup': 'menu',
          'aria-expanded': open,
          'aria-label': `Модель для картинок и видео: ${NAMES[model]}`,
          onClick: () => setOpen(!open),
        },
        h('svg', { width: 16, height: 16, viewBox: '0 0 16 16', fill: 'none', stroke: 'currentColor', strokeWidth: 1.2, strokeLinejoin: 'round', 'aria-hidden': true },
          h('rect', { x: 1.8, y: 2.6, width: 12.4, height: 10.8, rx: 2.4 }),
          h('circle', { cx: 5.4, cy: 6.2, r: 1.1 }),
          h('path', { d: 'M2.2 11.6 6 8.6l2.4 1.9 2.4-2.6 3.2 3' })),
        h('style', null, PICKER_CSS),
        h('span', { className: 'dsh-ru-media-full' }, NAMES[model]),
        h('span', { className: 'dsh-ru-media-short' }, SHORT_NAMES[model]),
        h(IconChevronDownOutlineRegular, { size: 12 }))),
    })
  }

  // Таймер охватывает весь ход, включая вызовы инструментов. Блоки рассуждений
  // у модели отдельные. Остальной перевод берём из встроенного русского пакета.
  function registerRussianLabels(ctx) {
    const id = 'ru-x-dsh'
    ctx.effect(() => ctx.locale.addLanguage({ id, label: 'Русский (DSH RU)', fallback: 'ru' }))
    ctx.effect(() => ctx.locale.register('chat', id, {
      'chat.deepDiving': 'Выполняю задачу',
      'chat.deepDivingFor': 'Выполняю задачу · {duration}',
      'message.think': 'Рассуждение',
    }))
    ctx.effect(() => ctx.locale.register('model', id, {
      'menu.effort': 'Рассуждения',
      'trigger.ariaEffort': 'Модель {model}, рассуждения {effort}',
    }))
  }

  return {
    name: 'dsh-ru-media',
    inject: ['locale', 'slots', 'uiConversation', 'remote', 'remote.workspaceFiles', 'remote.settings'],
    apply(ctx, config) {
      registerRussianLabels(ctx)
      const picker = {
        subscribe: listener => config.imageModel.subscribe(listener),
        getModel: () => NAMES[config.imageModel.getSnapshot()] ? config.imageModel.getSnapshot() : 'z-image-turbo',
        // Имя раздела настроек совпадает с id плагина в cordis.patch.yml.
        saveModel: async imageModel => (await ctx.remote.settings.update('ru-media', { imageModel }, undefined)).ok,
      }
      ctx.slots.inject('conversation.input.right', () => ctx.slots.register(
        { name: 'conversation.input.right', id: 'dsh-ru-media', inject: () => picker }, ModelPicker))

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
