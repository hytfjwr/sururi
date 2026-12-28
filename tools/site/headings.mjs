// Prints the characters of all headings of the site, as CSS and pyftsubset write them.
import { readFileSync } from 'node:fs'

export function headings() {
  const text = ['site/index.html', 'site/en/index.html', 'site/licenses.html'].flatMap(f =>
    [...readFileSync(f, 'utf8').matchAll(/<h[12][^>]*>(.*?)<\/h[12]>/gs)].map(m => m[1].replace(/<[^>]*>/g, ''))).join('')
  return [...new Set(text)].map(c => c.codePointAt(0)).sort((a, b) => a - b)
}
if (process.argv[1]?.endsWith('headings.mjs')) console.log(headings().map(c => 'U+' + c.toString(16).toUpperCase().padStart(4, '0')).join(','))
