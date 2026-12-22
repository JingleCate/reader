import assert from 'node:assert/strict'
import {createReadStream, createWriteStream} from 'node:fs'
import {mkdtemp, rm, open, stat} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {once} from 'node:events'
import {pathToFileURL} from 'node:url'
import {createHash} from 'node:crypto'
import {performance} from 'node:perf_hooks'

// A byte anchor can be used with the unchanged original even after reflow.
async function index(path, block) {
  const entries = []
  const hash = createHash('sha256')
  let offset = 0, head = Buffer.alloc(0), overflow = false
  for await (const data of createReadStream(path, {highWaterMark:block})) {
    hash.update(data)
    let pos = 0
    while (pos < data.length) {
      const nl = data.indexOf(10, pos)
      const end = nl < 0 ? data.length : nl
      if (head.length + end - pos > 300) overflow = true
      if (!overflow) head = Buffer.concat([head, data.subarray(pos,end)])
      if (nl < 0) break
      const title = head.toString('utf8').trim()
      if (!overflow && /^第[一二三四五六七八九十百千万零〇两0-9]+章(\s|$)/u.test(title))
        entries.push({title, start:offset+nl+1})
      head = Buffer.alloc(0)
      overflow = false
      pos = nl+1
    }
    offset += data.length
  }
  return {entries, id:hash.digest('hex')}
}

const folder = await mkdtemp(join(tmpdir(),'reader-check-'))
try {
  const path = join(folder,'novel.txt')
  const stream = createWriteStream(path)
  for(let n=1; n<=10000; n++){
    const s = '第'+n+'章 夜航\r\n'+'锚点'+n+'。'+ '湖畔的路灯亮了，远处传来汽笛。'.repeat(70)+'\n'
    if (!stream.write(s)) await once(stream,'drain')
  }
  stream.end()
  await once(stream,'finish')
  const start = performance.now()
  const a = await index(path,65536)
  const ms = Math.round(performance.now()-start)
  assert.equal(a.entries.length,10000)
  assert.deepEqual(await index(path,4093),a)
  const f = await open(path)
  try {
    for(const n of [1,73,4999,9999,10000]) {
      const at = JSON.parse(JSON.stringify(a.entries[n-1]))
      const buf = Buffer.alloc(64)
      await f.read(buf,0,64,at.start)
      assert.ok(buf.toString().startsWith('锚点'+n+'。'))
    }
  } finally {await f.close()}
  console.log('TXT bytes=%d chapters=%d first index+hash=%dms, 2 block sizes, 5 restores OK',(await stat(path)).size,a.entries.length,ms)
} finally {await rm(folder,{recursive:true,force:true})}

const cfi = await import(pathToFileURL(process.argv[2] || '.cache/epubcfi.mjs'))
for(let n=0;n<10000;n++){
  const p = 'epubcfi(/6/'+(2*n+2)+'!/4/2/1:'+n+')'
  const parsed = cfi.parse(JSON.parse(JSON.stringify({p})).p)
  assert.equal(cfi.fake.toIndex(parsed[0]),n)
  assert.equal(parsed[1].at(-1).offset,n)
  assert.equal(cfi.compare(p,parsed),0)
  assert.equal(cfi.compare(p,p.replace(':'+n+')',':'+(n+1)+')')),-1)
}
console.log('Anx EPUB CFI 10000 parse/order checks OK (no DOM rendering)')
