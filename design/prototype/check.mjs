// Run against isolated scratch state. Never send test decisions to the LAN host.
import {spawn} from 'node:child_process'
import {mkdtemp, readFile, rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {resolve} from 'node:path'
import {setTimeout as wait} from 'node:timers/promises'
import assert from 'node:assert/strict'

const cwd=await mkdtemp(tmpdir()+'/cheers-review-')
const addr='127.0.0.1:18977'
const origin='http://'+addr
const server=spawn(resolve('target/debug/cheers-review'),[],{
  cwd, env:{LISTEN:addr,ROUND:resolve('rounds/01')},stdio:['ignore','ignore','inherit']
})
try {
  for(let i=0; i<50; i++){
    assert.equal(server.exitCode,null)
    if(await fetch(origin+'/round').catch(()=>null))break
    await wait(40)
  }
  const authorization='Bearer '+await readFile(cwd+'/state/key','utf8')
  const headers={origin,authorization}
  const vote={round:'01',favorite:'A',heard:['A'],action:'approve',notes:'Private comment',reactions:{}}
  const post=async (changes={},h=headers)=>(await fetch(origin+'/review',{
    method:'POST',headers:h,body:JSON.stringify({...vote,...changes})
  })).status
  assert.equal(await post({}, {origin}),403)
  assert.equal(await post({}, {authorization,origin:'https://example.com'}),403)
  assert.equal(await post({round:'00'}),409)
  assert.equal(await post({favorite:null}),422)
  assert.equal(await post({favorite:'B'}),422)
  assert.equal(await post({notes:'x'.repeat(9000)}),413)
  assert.deepEqual((await Promise.all([post(),post()])).sort(),[201,409])
  assert.equal(await post({action:'revise'}),409)
  assert.deepEqual(JSON.parse(await readFile(cwd+'/state/01.json')),vote)
  assert.equal((await (await fetch(origin+'/round')).json()).decision,null)
  const state=await (await fetch(origin+'/round',{headers})).json()
  assert.deepEqual(state.decision,{favorite:'A',action:'approve'})
  assert.equal(JSON.stringify(state).includes(vote.notes),false)
  console.log('Review validation, privacy and duplicate submission checks passed.')
}finally{
  server.kill()
  await rm(cwd,{recursive:true,force:true})
}
