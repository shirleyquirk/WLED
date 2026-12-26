// The rig's public address. Claude's requests come in over HTTPS, and the rig,
// which sits behind a home router, keeps a WebSocket open to here to get them.
//
// Two settings, both hashes, so nothing kept here opens anything:
//   CLAUDE_KEY_SHA256  of the key in Claude's connector settings
//   RIG_KEY_SHA256     of the key in the rig
import { DurableObject } from 'cloudflare:workers'

const maxBody = 8192                  // the rig has little memory
const waitMs = 230_000                // Claude gives up on a tool after 240 s

async function holds(request, wantedHash) {
  const [, key] = /^Bearer (\S{32,200})$/i.exec(request.headers.get('Authorization') ?? '') ?? []
  if (!key || !/^[0-9a-f]{64}$/.test(wantedHash ?? '')) return false
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key))
  return [...new Uint8Array(d)].map(b => b.toString(16).padStart(2, '0')).join('') === wantedHash
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url)
    const wanted = pathname === '/rig' ? env.RIG_KEY_SHA256 : env.CLAUDE_KEY_SHA256
    // The key comes first, so a stranger learns nothing about what is here.
    if (!await holds(request, wanted?.trim().toLowerCase()))
      return new Response(null, { status: 401, headers: { 'WWW-Authenticate': 'Bearer' } })
    const relay = env.RELAY.get(env.RELAY.idFromName('rig'))
    if (pathname === '/rig') {
      if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') return new Response(null, { status: 426 })
      return relay.fetch(request)
    }
    if (pathname !== '/mcp') return new Response(null, { status: 404 })
    const origin = request.headers.get('Origin')
    if (origin && !['https://claude.ai', 'https://claude.com'].includes(origin)) return new Response(null, { status: 403 })
    if (request.method !== 'POST') return new Response(null, { status: 405, headers: { Allow: 'POST' } })
    if (!(Number(request.headers.get('Content-Length')) <= maxBody)) return new Response(null, { status: 413 })
    return relay.fetch(request)
  }
}

export class Relay extends DurableObject {
  waiting = new Map()                 // request number -> resolve
  next = 1

  async fetch(request) {
    if (new URL(request.url).pathname === '/rig') {
      for (const old of this.ctx.getWebSockets()) old.close(1012, 'replaced')
      const [client, server] = Object.values(new WebSocketPair())
      this.ctx.acceptWebSocket(server)
      return new Response(null, { status: 101, webSocket: client })
    }
    const body = await request.text()
    if (new TextEncoder().encode(body).length > maxBody) return new Response(null, { status: 413 })
    const rig = this.ctx.getWebSockets().filter(s => s.readyState === WebSocket.OPEN).at(-1)
    if (!rig) return new Response('the rig is not connected', { status: 503 })
    const n = this.next++
    const answer = new Promise(resolve => {
      const timer = setTimeout(() => resolve({ status: 504, body: 'the rig did not answer' }), waitMs)
      this.waiting.set(n, a => { clearTimeout(timer); resolve(a) })
    })
    // The rig checks Claude's key again, so taking over this Worker's settings
    // isn't enough to use the rig.
    // Both ways, a message is one line of JSON and then the body as it is.
    rig.send(JSON.stringify({ n, key: request.headers.get('Authorization').slice(7) }) + '\n' + body)
    const { status, body: text } = await answer
    this.waiting.delete(n)
    return new Response(text || null, { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } })
  }

  webSocketMessage(socket, text) {
    const cut = text.indexOf('\n')
    const { n, status } = JSON.parse(text.slice(0, cut))
    const body = text.slice(cut + 1)
    this.waiting.get(n)?.({ status, body })
  }

  webSocketClose(socket) { this.lost() }
  webSocketError(socket) { this.lost() }

  lost() {
    if (this.ctx.getWebSockets().some(s => s.readyState === WebSocket.OPEN)) return
    for (const resolve of this.waiting.values()) resolve({ status: 503, body: 'the rig disconnected' })
  }
}
