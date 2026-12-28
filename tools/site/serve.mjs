// Shows build/site at http://127.0.0.1:4179/sururi/, only to this Mac, under the path it has on GitHub Pages.
import { createReadStream, statSync } from 'node:fs'
import { createServer } from 'node:http'
import { extname, join, normalize } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createGzip } from 'node:zlib'

export const BASE = '/sururi/'
const TYPES = {
  '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.json': 'application/json',
  '.svg': 'image/svg+xml', '.txt': 'text/plain; charset=utf-8', '.png': 'image/png', '.woff2': 'font/woff2', '.gz': 'application/gzip',
}

/// Port 0 takes any that is free.
export const serve = (port, root = 'build/site') => createServer((request, response) => {
  try {
    const path = normalize(decodeURIComponent(new URL(request.url, 'http://localhost').pathname))
    if (!path.startsWith(BASE)) return response.writeHead(302, { location: BASE }).end()
    let file = join(root, path.slice(BASE.length))
    if (statSync(file).isDirectory()) file = join(file, 'index.html')
    const type = TYPES[extname(file)] ?? 'application/octet-stream', isText = /text|json|svg/.test(type), size = statSync(file).size
    response.writeHead(200, { 'content-type': type, 'cache-control': 'no-store', ...(isText ? { 'content-encoding': 'gzip' } : { 'content-length': size }) })
    const stream = createReadStream(file)
    ;(isText ? stream.pipe(createGzip()) : stream).pipe(response)
  } catch { response.writeHead(404).end('Not found') }
}).listen(port, '127.0.0.1')

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = +(process.env.PORT ?? 4179)
  serve(port).on('listening', () => console.log(`http://127.0.0.1:${port}${BASE}  (Control-C ends)`))
}
