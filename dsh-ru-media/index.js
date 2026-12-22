// Инструменты агента: нарисовать картинку, изменить картинку, оживить картинку.
// Запросы идут в OpenUncensored с тем же ключом, что и у чат-моделей. Готовые файлы
// сохраняются в папку media рабочей папки беседы, показом в чате занимается client.js.
import { existsSync } from 'node:fs'
import { mkdir, readFile, stat, writeFile } from 'node:fs/promises'
import { homedir } from 'node:os'
import { basename, join, resolve } from 'node:path'
import { setTimeout as sleep } from 'node:timers/promises'

export const name = 'dsh-ru-media'
export const inject = ['tools', 'attachments', 'workingDirectory']

const API = 'https://api.openuncensored.com/v1'
const KEY = 'OPENUNCENSORED_API_KEY'
const MAX_INPUT_BYTES = 20 * 1024 * 1024
const REQUEST_MS = 5 * 60_000
const VIDEO_MS = 15 * 60_000
const POLL_MS = 5_000

const IMAGE_MODELS = ['z-image-turbo', 'qwen-image-3-uncensored']
const COUNTS = [1, 2, 3, 4]
const SECONDS = [4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
const SIZES = ['1024x1024', '1536x1024', '1024x1536', '1792x1024', '1024x1792']
const EDIT_MODEL = 'seedream-v5-5-edit'
const VIDEO_MODEL = 'minimax-h3-chili-image-to-video'

const COST = 'Every call spends the user\'s prepaid credit, so call it only when the user asks for this kind of result, '
  + 'and make one attempt: if the result looks wrong or broken, tell the user and ask before trying again.'
const RULES = 'The provider forbids sexual content involving minors, and images of real people made without their consent.'
const SHOWN = 'The result is saved to a file and shown to the user in the chat automatically: '
  + 'do not call `present` or `read_image` for it, just describe it briefly.'

/** Определить формат картинки по первым байтам: расширению файла доверять нельзя. */
export function imageType(data) {
  const ascii = (from, to) => data.subarray(from, to).toString('latin1')
  if (ascii(1, 4) === 'PNG' && data[0] === 0x89) return { mediaType: 'image/png', ext: 'png' }
  if (data[0] === 0xff && data[1] === 0xd8 && data[2] === 0xff) return { mediaType: 'image/jpeg', ext: 'jpg' }
  if (ascii(0, 4) === 'RIFF' && ascii(8, 12) === 'WEBP') return { mediaType: 'image/webp', ext: 'webp' }
  if (ascii(0, 4) === 'GIF8') return { mediaType: 'image/gif', ext: 'gif' }
  return undefined
}

/** Проверить описание: реестр инструментов передаёт аргументы модели как есть. */
function text(value) {
  if (typeof value !== 'string' || !value.trim()) throw new Error('prompt must be a non-empty string')
  if (value.length > 4000) throw new Error('prompt must be at most 4000 characters')
  return value
}

/** Взять значение из списка допустимых или значение по умолчанию. */
function pick(field, value, allowed, fallback) {
  if (value === undefined || value === null) return fallback
  if (!allowed.includes(value)) throw new Error(`${field} must be one of: ${allowed.join(', ')}`)
  return value
}

/** Прочитать картинку с диска. Всё, что не картинка, наружу не отправляется. */
async function readImage(path, cwd, signal) {
  if (typeof path !== 'string' || !path) throw new Error('an image path must be a non-empty string')
  const full = resolve(cwd, path)
  const info = await stat(full).catch(() => undefined)
  if (!info?.isFile()) throw new Error(`No image file at ${full}`)
  if (info.size > MAX_INPUT_BYTES) throw new Error(`${full} is larger than 20 MB`)
  const data = await readFile(full, { signal })
  const type = imageType(data)
  if (!type) throw new Error(`${full} is not a PNG, JPEG, WebP or GIF image`)
  return `data:${type.mediaType};base64,${data.toString('base64')}`
}

/** Сохранить файл, не перезаписывая существующие. */
async function save(dir, prefix, ext, data) {
  await mkdir(dir, { recursive: true })
  const stamp = new Date().toISOString().slice(0, 19).replace(/\D/g, '')
  for (let n = 1; ; n += 1) {
    const path = join(dir, `${prefix}-${stamp}-${n}.${ext}`)
    try {
      await writeFile(path, data, { flag: 'wx' })
      return path
    } catch (error) {
      if (error.code !== 'EEXIST') throw error
    }
  }
}

export function apply(ctx, config = {}) {
  const base = config?.baseURL ?? API

  /** Запрос к OpenUncensored. Ключ читается заново каждый раз, чтобы замена в настройках действовала сразу. */
  async function request(path, { body, signal, timeout = REQUEST_MS, raw = false } = {}) {
    const key = (await ctx.get('credentials')?.resolve(KEY))?.value ?? process.env[KEY]
    if (!key) {
      throw new Error('The OpenUncensored API key is missing. Ask the user to add it in the app: Настройки → Модели → OpenUncensored → Редактировать.')
    }
    const response = await fetch(`${base}${path}`, {
      method: body ? 'POST' : 'GET',
      headers: { authorization: `Bearer ${key}`, ...body ? { 'content-type': 'application/json' } : {} },
      body: body && JSON.stringify(body),
      signal: AbortSignal.any([signal, AbortSignal.timeout(timeout)]),
    })
    if (response.ok) return raw ? Buffer.from(await response.arrayBuffer()) : response.json()
    const text = await response.text()
    let message = text.slice(0, 300)
    try { message = JSON.parse(text).error?.message ?? message } catch { /* ответ не в JSON */ }
    if (response.status === 402) message += ' The user can top up at https://openuncensored.com/credits.'
    throw Object.assign(new Error(`OpenUncensored answered ${response.status}: ${message}`), { status: response.status })
  }

  /** Рабочая папка беседы. Если её нет на этом компьютере, файлы идут в домашнюю папку. */
  async function folder(exec) {
    const cwd = exec.agent && await ctx.workingDirectory.ensure(exec.agent, exec.signal)
    return cwd && existsSync(cwd) ? cwd : homedir()
  }

  async function finishImages(answer, model, cwd) {
    const files = []
    const images = []
    for (const item of answer.data ?? []) {
      const data = Buffer.from(item.b64_json ?? '', 'base64')
      const type = imageType(data)
      if (!type) continue
      const path = await save(join(cwd, 'media'), 'image', type.ext, data)
      files.push(path)
      // Копия для показа в чате. Файл уже сохранён, поэтому её отказ не считается ошибкой.
      try {
        images.push({ ...await ctx.attachments.saveImage({ data, mediaType: type.mediaType, name: basename(path) }) })
      } catch (error) {
        ctx.logger?.(name).warn(error)
      }
    }
    if (files.length === 0) throw new Error('OpenUncensored returned no image')
    return { kind: 'image', model, files, images }
  }

  const output = {
    schema: {
      type: 'object',
      properties: {
        kind: { type: 'string' },
        model: { type: 'string' },
        files: { type: 'array', items: { type: 'string' } },
        images: { type: 'array', items: { type: 'object', additionalProperties: true } },
      },
      required: ['kind', 'model', 'files', 'images'],
      additionalProperties: false,
    },
    render: (_args, value) => [
      { type: 'text', text: `Saved and shown to the user:\n${value.files.join('\n')}` },
      ...value.images.map(attachment => ({ type: 'image', attachment })),
    ],
    presentationMeta: (_args, value) => ({ source: name, model: value.model, files: value.files }),
  }

  const prompt = (description) => ({ type: 'string', description: `${description} Up to 4000 characters.` })
  const size = { type: 'string', enum: SIZES, description: 'Width x height. Defaults to 1024x1024.' }

  ctx.tools.register({
    name: 'generate_image',
    description: `Draw a new image from a text description. ${SHOWN} ${COST} ${RULES}`,
    parameters: {
      type: 'object',
      properties: {
        prompt: prompt('What to draw, in detail: subject, setting, style, light. English works best.'),
        model: {
          type: 'string',
          enum: IMAGE_MODELS,
          description: 'z-image-turbo (default): fast and photorealistic, about $0.01 per image. '
            + 'qwen-image-3-uncensored: more detail, about $0.04 per image; use it when the user asks for high quality.',
        },
        size,
        count: { type: 'integer', enum: COUNTS, description: 'How many variants. Defaults to 1.' },
      },
      required: ['prompt'],
      additionalProperties: false,
    },
    output,
    timeoutMs: REQUEST_MS,
    isConcurrencySafe: () => true,
    async execute(args, exec) {
      const model = pick('model', args.model, IMAGE_MODELS, IMAGE_MODELS[0])
      const body = {
        model,
        prompt: text(args.prompt),
        size: pick('size', args.size, SIZES, SIZES[0]),
        n: pick('count', args.count, COUNTS, 1),
        response_format: 'b64_json',
      }
      const cwd = await folder(exec)
      const answer = await request('/images/generations', { signal: exec.signal, body })
      return finishImages(answer, model, cwd)
    },
  })

  ctx.tools.register({
    name: 'edit_image',
    description: 'Change an existing image, or make a new one that keeps the subject of the reference images. '
      + `Costs about $0.03 plus $0.01 per reference image. ${SHOWN} ${COST} ${RULES}`,
    parameters: {
      type: 'object',
      properties: {
        prompt: prompt('What to change and what to keep. English works best.'),
        images: {
          type: 'array', items: { type: 'string' },
          description: 'Paths of 1 to 10 image files: files in the workspace, earlier results, or the saved path of an image attached by the user.',
        },
        size: { ...size, description: 'Width x height. By default the provider picks it.' },
      },
      required: ['prompt', 'images'],
      additionalProperties: false,
    },
    output,
    timeoutMs: REQUEST_MS,
    isConcurrencySafe: () => true,
    async execute(args, exec) {
      const body = {
        model: EDIT_MODEL,
        prompt: text(args.prompt),
        size: pick('size', args.size, SIZES, 'auto'),
        n: 1,
        response_format: 'b64_json',
      }
      if (!Array.isArray(args.images) || args.images.length < 1 || args.images.length > 10) {
        throw new Error('images must list 1 to 10 file paths')
      }
      const cwd = await folder(exec)
      body.images = await Promise.all(args.images.map(path => readImage(path, cwd, exec.signal)))
      const answer = await request('/images/edits', { signal: exec.signal, body })
      return finishImages(answer, EDIT_MODEL, cwd)
    },
  })

  ctx.tools.register({
    name: 'animate_image',
    description: 'Turn one image into a short 768p video clip with sound; the image becomes the first frame. '
      + 'To make a video from text alone, draw the first frame with generate_image and then animate it. '
      + 'Costs about $0.13 for 4 seconds, $0.17 for 5, $0.40 for 10, $0.69 for 15, and usually takes one or two minutes. '
      + `${SHOWN} ${COST} ${RULES}`,
    parameters: {
      type: 'object',
      properties: {
        prompt: prompt('What happens in the clip: motion, camera, sounds. English works best.'),
        image: { type: 'string', description: 'Path of the image file to animate.' },
        seconds: { type: 'integer', enum: SECONDS, description: 'Clip length. Defaults to 5.' },
      },
      required: ['prompt', 'image'],
      additionalProperties: false,
    },
    output,
    timeoutMs: VIDEO_MS,
    isConcurrencySafe: () => true,
    async execute(args, exec) {
      const body = { model: VIDEO_MODEL, prompt: text(args.prompt), seconds: pick('seconds', args.seconds, SECONDS, 5) }
      const cwd = await folder(exec)
      body.image = await readImage(args.image, cwd, exec.signal)
      let job = await request('/videos', { signal: exec.signal, body })
      const { id } = job
      // Ролик уже заказан, поэтому разовый сбой связи при ожидании не должен его потерять.
      for (let failures = 0; job.status !== 'completed';) {
        if (job.status === 'failed') throw new Error(`The video failed and was not charged: ${job.error?.message ?? 'no reason given'}`)
        await sleep(POLL_MS, undefined, { signal: exec.signal })
        try {
          job = await request(`/videos/${encodeURIComponent(id)}`, { signal: exec.signal, timeout: 30_000 })
          failures = 0
        } catch (error) {
          if (exec.signal.aborted || (error.status >= 400 && error.status < 500 && error.status !== 429) || ++failures >= 5) throw error
        }
      }
      const data = await request(`/videos/${encodeURIComponent(id)}/content`, { signal: exec.signal, raw: true })
      const path = await save(join(cwd, 'media'), 'video', 'mp4', data)
      return { kind: 'video', model: VIDEO_MODEL, files: [path], images: [] }
    },
  })
}
