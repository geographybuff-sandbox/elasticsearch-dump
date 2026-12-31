// node --expose-gc memory.js <branch dir>: bytes that --delete keeps per document until a file or S3 dump ends.
// Uses the project's own JSON parser and getBatchToDelete() on 1,000,000 search hits with 20 character ids.
const path = require('path')
const dir = path.resolve(process.argv[2])
const Data = require(`${dir}/lib/transports/__es__/_data.js`)
const jsonParser = require(`${dir}/lib/jsonparser.js`)
const N = 1e6
const LIMIT = 100
for (const routing of [false, true]) {
  const parent = { options: { delete: true, type: 'data' } }
  const self = Object.create((Data.prototype && Data.prototype.getBatchToDelete) ? Data.prototype : Data)
  Object.assign(self, { parent, options: { type: 'input' }, ESversion: 8 })
  const kept = []
  global.gc()
  const before = process.memoryUsage().heapUsed
  for (let i = 0; i < N; i += LIMIT) {
    const hits = Array.from({ length: LIMIT }, (_, j) => ({
      _index: 'my-index-2026',
      _id: `id${String(i + j).padStart(18, '0')}`,
      ...(routing ? { _routing: `user-${String(i + j).padStart(10, '0')}` } : {}),
      _seq_no: i + j,
      _primary_term: 1,
      _source: { n: i + j, text: 'x'.repeat(200) }
    }))
    kept.push(self.getBatchToDelete(jsonParser.parse(JSON.stringify({ hits: { hits } }), parent).hits.hits))
  }
  global.gc()
  const bytes = (process.memoryUsage().heapUsed - before) / N
  if (kept.length !== N / LIMIT || !kept[0][0]._id) throw new Error('nothing was kept')
  console.log(`RESULT memory ${routing ? 'with' : 'without'} routing: ${bytes.toFixed(0)} bytes per document, ${(bytes * 1e7 / 1e9).toFixed(1)} GB for 10 million`)
}
