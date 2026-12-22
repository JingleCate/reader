// Loopback-only transport test. Not an authenticated LAN service.
import {createServer} from 'node:http'
import {once} from 'node:events'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
const hash = bytes=>createHash('sha256').update(bytes).digest('hex')
const original = Buffer.from('第一章 风起\n湖面很安静。\n'.repeat(70000))
const id = hash(original)
const metadata = {id,title:'夜航',length:original.length,position:{source:'Windows',byte:21}}
let transferred=0
const source = createServer((req,res)=>{
  if(req.url==='/shelf') return res.end(JSON.stringify([metadata]))
  if(req.url!=='/books/'+id) return res.writeHead(404).end()
  const offset = Number(req.headers.range?.match(/^bytes=(\d+)-$/)?.[1]??0)
  if(offset>=original.length) return res.writeHead(416).end()
  if(offset) res.writeHead(206,{'Content-Range':'bytes '+offset+'-'+(original.length-1)+'/'+original.length})
  transferred+=original.length-offset
  res.end(original.subarray(offset))
})
source.listen(0,'127.0.0.1')
await once(source,'listening')
const url='http://127.0.0.1:'+source.address().port
const local = new Map()
async function finish(book,partial){
  const res=await fetch(url+'/books/'+book.id,{headers:{Range:'bytes='+partial.length+'-'}})
  assert.equal(res.status,partial.length?206:200)
  const bytes=Buffer.concat([partial,Buffer.from(await res.arrayBuffer())])
  if(bytes.length!==book.length||hash(bytes)!==book.id) throw Error('corrupt')
  local.set(book.id,bytes)
}
try {
  const [book]=await (await fetch(url+'/shelf')).json()
  assert.deepEqual(book,metadata)
  assert.equal(transferred,0)
  assert.equal(local.size,0)
  await finish(book,Buffer.alloc(0))
  assert.equal(transferred,original.length)
  assert.deepEqual(local.get(id),original)
  local.delete(id)
  assert.equal(hash(original),id)
  const partial=original.subarray(0,65536)
  await assert.rejects(finish(book,Buffer.alloc(partial.length)),/corrupt/)
  assert.equal(local.size,0)
  const before=transferred
  await finish(book,partial)
  assert.equal(transferred-before,original.length-partial.length)
  assert.deepEqual(local.get(id),original)
  console.log('Loopback: metadata only, on demand, evict, reject corrupt, resume OK')
} finally {
  source.close()
  source.closeAllConnections()
  await once(source,'close')
}
assert.deepEqual(local.get(id),original)
await assert.rejects(fetch(url+'/shelf'))
console.log('Offline copy readable; source unavailable OK')
