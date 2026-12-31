// node cli.js <clone> <label> <case>
// Runs the real command line with --delete against a small local server that acts as Elasticsearch
// (20 documents, 200 for Ctrl+C) and as an S3 that refuses the upload. Prints how many documents
// are neither in the input nor in the output afterwards.
const http = require('http')
const { spawn } = require('child_process')
const [, , clone, label, kase] = process.argv

const N = kase === 'ctrl-c' ? 200 : 20
const source = new Map(Array.from({ length: N }, (_, i) => [String(i), { n: i }]))
const output = new Set()
let pages = []
let log = ''
let killed = false

const server = http.createServer((req, res) => {
  let body = ''
  req.on('data', d => { body += d })
  req.on('end', () => {
    const { pathname } = new URL(req.url, 'http://x')
    if (pathname.startsWith('/bucket')) {
      res.statusCode = 403
      return res.end('<Error><Code>AccessDenied</Code><Message>denied</Message></Error>')
    }
    res.setHeader('content-type', 'application/json')
    if (pathname === '/') return res.end(JSON.stringify({ version: { number: '8.17.0' } }))
    if (req.method === 'DELETE') {
      source.delete(pathname.split('/').pop())
      return res.end('{}')
    }
    if (pathname.includes('_refresh')) return res.end('{}')
    if (pathname.includes('_bulk')) {
      const ids = body.trim().split('\n').filter((_, i) => i % 2 === 0).map(l => JSON.parse(l).index._id)
      return setTimeout(() => {
        ids.forEach(id => output.add(id))
        res.end(JSON.stringify({ items: ids.map(_id => ({ index: { _id, _index: 'new', status: 201 } })) }))
      }, 300)
    }
    if (!pathname.includes('scroll')) {
      const all = [...source].map(([_id, _source], i) => ({ _index: 'old', _id, _source, _seq_no: i, _primary_term: 1 }))
      pages = []
      while (all.length) pages.push(all.splice(0, 5))
    }
    res.end(JSON.stringify({ _scroll_id: 'x', hits: { total: { value: N }, hits: pages.shift() || [] } }))
  })
})

server.listen(0, '127.0.0.1', () => {
  const host = `http://127.0.0.1:${server.address().port}`
  const target = {
    'missing-folder': '/nonexistent/dir/x.json',
    'disk-full': '/dev/full',
    's3-refused': 's3://bucket/k.json',
    'ctrl-c': `${host}/new`
  }[kase]
  const s3 = kase === 's3-refused'
    ? [`--s3Endpoint=${host}`, '--s3ForcePathStyle=true', '--s3AccessKeyId=a', '--s3SecretAccessKey=b', '--s3Region=us-east-1', '--retryAttempts=1']
    : []
  const child = spawn('node', [`${clone}/bin/elasticdump`, `--input=${host}/old`, `--output=${target}`,
    '--delete=true', '--limit=5', '--overwrite=true', ...s3], { env: { ...process.env, NODE_NO_WARNINGS: '1' } })
  child.stdout.on('data', d => { log += d })
  child.stderr.on('data', d => { log += d })
  const timer = setTimeout(() => { killed = true; child.kill('SIGKILL') }, 60000)
  if (kase === 'ctrl-c') setTimeout(() => child.kill('SIGINT'), 2500)
  child.on('close', (code, signal) => {
    clearTimeout(timer)
    const lost = Array.from({ length: N }, (_, i) => String(i)).filter(id => !source.has(id) && !output.has(id)).length
    const complete = log.includes('dump complete') ? ', "dump complete"' : ''
    const error = (log.match(/ENOENT|ENOSPC|denied/) || ['none'])[0]
    console.log(`RESULT ${label} ${kase}: lost=${lost} of ${N}, input=${source.size}, output=${output.size}, exit=${code ?? signal}, error=${error}${complete}${killed ? ', KILLED AFTER 60 s' : ''}`)
    server.close()
    server.closeAllConnections()
  })
})
