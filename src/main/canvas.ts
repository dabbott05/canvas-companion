// Minimal Canvas REST API client: auth, pagination, rate-limit retries, readable errors.

export type ParamValue = string | number | boolean | Array<string | number> | undefined
export type Params = Record<string, ParamValue>

export class CanvasError extends Error {
  readonly status?: number

  constructor(message: string, status?: number) {
    super(message)
    this.name = 'CanvasError'
    this.status = status
  }
}

const LOCAL_HOSTS = new Set(['localhost', '127.0.0.1', '[::1]'])

/** Turns "school.instructure.com" or a pasted Canvas link into "https://school.instructure.com". */
export function normalizeBaseUrl(input: string): string {
  const trimmed = input.trim()
  if (!trimmed) throw new CanvasError('Enter your Canvas address, like school.instructure.com.')
  const withScheme = /^[a-z][a-z0-9+.-]*:\/\//i.test(trimmed) ? trimmed : `https://${trimmed}`
  let url: URL
  try {
    url = new URL(withScheme)
  } catch {
    throw new CanvasError(`"${trimmed}" doesn't look like a web address.`)
  }
  if (url.protocol === 'http:' && !LOCAL_HOSTS.has(url.hostname)) {
    throw new CanvasError('Use an https:// address so your token is sent securely.')
  }
  if (url.protocol !== 'https:' && url.protocol !== 'http:') {
    throw new CanvasError(`"${trimmed}" isn't a web address.`)
  }
  return url.origin
}

export function buildUrl(base: string, path: string, params?: Params): string {
  const url = new URL(path, base)
  for (const [key, value] of Object.entries(params ?? {})) {
    if (value === undefined) continue
    if (Array.isArray(value)) for (const item of value) url.searchParams.append(key, String(item))
    else url.searchParams.append(key, String(value))
  }
  return url.toString()
}

/** Reads the rel="next" URL out of Canvas's Link header. */
export function nextLink(header: string | null): string | null {
  if (!header) return null
  for (const part of header.split(',')) {
    const match = part.match(/<([^>]+)>\s*;\s*rel="?next"?/)
    if (match) return match[1]
  }
  return null
}

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

export class CanvasClient {
  readonly baseUrl: string
  readonly #token: string

  constructor(baseUrl: string, token: string) {
    this.baseUrl = normalizeBaseUrl(baseUrl)
    this.#token = token.trim()
    if (!this.#token) throw new CanvasError('Paste your Canvas access token.')
  }

  async get<T>(path: string, params?: Params): Promise<T> {
    const res = await this.#fetch(buildUrl(this.baseUrl, path, params))
    return (await res.json()) as T
  }

  /** Fetches every page of a list endpoint. */
  async getAll<T>(path: string, params?: Params, maxPages = 25): Promise<T[]> {
    const items: T[] = []
    let url: string | null = buildUrl(this.baseUrl, path, { per_page: 100, ...params })
    for (let page = 0; url && page < maxPages; page++) {
      const res = await this.#fetch(url)
      const body: unknown = await res.json()
      if (!Array.isArray(body)) throw new CanvasError(`Canvas sent something unexpected for ${path}.`)
      items.push(...(body as T[]))
      const next = nextLink(res.headers.get('link'))
      // Only follow pagination links on the same Canvas site, so the token never goes elsewhere.
      const resolved = next ? new URL(next, this.baseUrl) : null
      url = resolved && resolved.origin === this.baseUrl ? resolved.toString() : null
    }
    return items
  }

  async #fetch(url: string): Promise<Response> {
    for (let attempt = 0; ; attempt++) {
      let res: Response
      try {
        res = await fetch(url, {
          headers: { Authorization: `Bearer ${this.#token}`, Accept: 'application/json' },
          signal: AbortSignal.timeout(20_000)
        })
      } catch {
        throw new CanvasError(
          `Couldn't reach ${this.baseUrl}. Check the address and your internet connection.`
        )
      }
      if (res.ok) return res

      const text = await res.text().catch(() => '')
      // Canvas throttles with a 403 whose body says "Rate Limit Exceeded"; back off and retry.
      if (res.status === 403 && /rate limit/i.test(text) && attempt < 4) {
        await sleep(400 * 2 ** attempt)
        continue
      }
      throw errorFor(res.status, text, new URL(url).pathname)
    }
  }
}

function canvasMessage(text: string): string | null {
  try {
    const body = JSON.parse(text) as { errors?: Array<{ message?: string }> | { message?: string } }
    const errors = Array.isArray(body.errors) ? body.errors : body.errors ? [body.errors] : []
    return errors.find((e) => e.message)?.message ?? null
  } catch {
    return null
  }
}

function errorFor(status: number, text: string, path: string): CanvasError {
  if (status === 401) {
    return new CanvasError(
      'Canvas rejected the access token. It may have expired or been deleted. Make a new one in Canvas under Account → Settings → Approved Integrations.',
      401
    )
  }
  if (status === 403) return new CanvasError(`Canvas didn't allow access to ${path}.`, 403)
  if (status === 404) return new CanvasError(`Canvas couldn't find ${path}.`, 404)
  const detail = canvasMessage(text)
  return new CanvasError(`Canvas returned an error (${status})${detail ? `: ${detail}` : ''}.`, status)
}
