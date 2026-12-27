// One interaction, up to five versions. ?variant=B selects without playing.
const $ = id => document.getElementById(id)
const url = new URL(location.href)
const key = url.hash.slice(1)
const headers = key ? {Authorization:'Bearer '+key} : {}
const get = async path => {
  const response = await fetch(path, {headers})
  if (!response.ok) throw Error(path)
  return response
}
let round, current, favorite, authorized, closed, context, source, sequence = 0, busy = false
const clips = new Map(), heard = new Set(), keep = new Set()
const wait = ms => new Promise(resolve => setTimeout(resolve, ms))
const reduced = matchMedia('(prefers-reduced-motion: reduce)')
const find = id => round.sounds.find(s => s.id === id)
const label = id => id+' · '+find(id).name
function setURL(id) {
  url.searchParams.set('variant',id)
  history.replaceState(null,'',url)
}
function select(id) {
  current = id
  setURL(id)
  $('selected').textContent = label(id)
  for(const [key,clip] of clips){
    clip.el.classList.toggle('selected',key===id)
    clip.el.querySelector('.play').setAttribute('aria-pressed',key===id)
  }
}
function update(){
  $('progress').textContent = heard.size+'/'+clips.size+' heard'
  $('review').disabled = !heard.size || !authorized
  for(const [id,{el}] of clips){
    el.querySelector('.heart').setAttribute('aria-pressed',keep.has(id))
    el.querySelector('.heart').disabled = closed
  }
  $('help').textContent = keep.size ? keep.size+' shortlisted' : 'Tap the heart to shortlist.'
}
function stop(){
  sequence++
  if(source) {source.stop();source=null}
  document.querySelectorAll('.sounding').forEach(el=>el.classList.remove('sounding'))
  $('repeat').lastChild.textContent=' Play 3 times'
}
async function play(id,count=1) {
  stop()
  const serial = sequence
  select(id)
  const clip = clips.get(id)
  if (authorized && !closed) $('status').textContent=''
  try {
    if (context.state!=='running') await context.resume()
    if (serial!==sequence) return
    if (count>1) $('repeat').lastChild.textContent=' Stop'
    for(let n=0;n<count;n++){
      if(serial!==sequence || document.hidden) break
      const node=context.createBufferSource()
      source=node
      node.buffer=clip.buffer
      node.connect(context.destination)
      node.start()
      clip.el.classList.add('sounding')
      heard.add(id)
      update()
      await wait(Math.max(220,clip.buffer.duration*1000))
      if(serial!==sequence) return
      clip.el.classList.remove('sounding')
      if(n+1<count) await wait(260)
    }
    if(serial===sequence) stop()
  } catch {
    $('status').textContent='Playback paused. Tap the sound again to resume.'
  }
}
function waveform(buffer) {
  const data=buffer.getChannelData(0)
  const peaks=Array.from({length:60},(_,i)=>{
    const start=Math.floor(i*data.length/60),end=Math.floor((i+1)*data.length/60)
    return data.subarray(start,end).reduce((v,x)=>Math.max(v,Math.abs(x)),0)
  })
  const max=Math.max(...peaks,0.001)
  return peaks.map((p,i)=>{
    const h=1+17*Math.sqrt(p/max)
    return 'M'+(i*3+1)+' '+(19-h)+'v'+(2*h)
  }).join('')
}
function track({id,name},buffer){
  const el=document.createElement('div')
  el.className='track'
  el.innerHTML='<button class="play"><i></i><b></b><span></span><svg class="wave" viewBox="0 0 180 38" preserveAspectRatio="none" aria-hidden="true"><path stroke="currentColor" stroke-width="1.6"/></svg><small></small></button><button class="heart"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 21 3 12C-3 4 7 0 12 6 17 0 27 4 21 12Z"/></svg></button>'
  el.querySelector('b').textContent=id
  el.querySelector('span').textContent=name
  el.querySelector('small').textContent=Math.round(buffer.duration*1000)+' ms'
  el.querySelector('.wave path').setAttribute('d',waveform(buffer))
  const button=el.querySelector('.play'), heart=el.querySelector('.heart')
  button.setAttribute('aria-label','Play '+label(id))
  button.onclick=()=>play(id)
  heart.setAttribute('aria-label','Shortlist '+name)
  heart.onclick=()=>{
    if(!heard.has(id)){
      $('status').textContent='Play '+name+' first.'
      return
    }
    if(keep.has(id)){ keep.delete(id); if(favorite===id)favorite=null }
    else keep.add(id)
    $('status').textContent=''
    update()
  }
  $('tracks').append(el)
  clips.set(id,{el,buffer})
}

const queue=[
  ['Codex','Mac mini','now','Build passed','All 48 tests passed. The latest build is ready to try.'],
  ['Terminal','Omarchy','3m','Backup complete','Your home directory was backed up to the server.'],
  ['GitHub','Mac mini','8m','Review requested','The new notification layout is ready for review.'],
  ['Music','Studio','12m','Export finished','The final mix is ready in your project folder.']
]
function mock(){
  let active
  queue.forEach(([source,device,time,message,body])=>{
    const el=document.createElement('button')
    el.className='row'
    el.innerHTML='<span class="meta">'+source+' <small>'+device+'</small><time>'+time+'</time></span><span class="title">'+message+'</span>'
    el.onclick=async()=>{
      if(active)return
      active=el
      el.classList.add('lit')
      play(current)
      $('source').textContent=source+' · '+device
      $('message').textContent=message
      $('body').textContent=body
      if(!reduced.matches)await wait(70)
      $('list').inert=true
      $('detail').inert=false
      $('detail').parentElement.classList.add('open')
      $('back').focus({preventScroll:true})
    }
    $('rows').append(el)
  })
  $('back').onclick=()=>{
    $('detail').parentElement.classList.remove('open')
    $('detail').inert=true
    $('list').inert=false
    active.classList.remove('lit')
    active.focus({preventScroll:true})
    active=null
  }
  const count=()=>{$('list').querySelector('sup').textContent=matchMedia('(max-width:850px)').matches?'02':'04'}; count(); addEventListener('resize',count)
}
function choose(id){
  favorite=id
  for(const el of $('choices').children)el.setAttribute('aria-pressed',el.value===(id||''))
  $('approve').disabled=!id
  $('approve').textContent=id?'Sign off on '+label(id):'Sign off on a sound'
}
$('review').onclick=()=>{
  stop()
  $('choices').replaceChildren()
  for(const id of [...clips.keys(),null]){
    const button=document.createElement('button')
    button.value=id||''
    button.textContent=id?label(id)+(keep.has(id)?' ♥':''):'None yet'
    button.disabled=!!id&&!heard.has(id)
    button.onclick=()=>choose(id)
    $('choices').append(button)
  }
  choose(favorite|| (keep.size===1?[...keep][0]:null))
  $('form').showModal()
}
$('approve').onclick=()=>{
  $('finalTitle').textContent='Choose '+label(favorite)+'?'
  $('confirm').showModal()
}
$('cancel').onclick=()=>$('confirm').close()
for(const b of document.querySelectorAll('.close'))b.onclick=()=>b.closest('dialog').close()
function finish(decision){
  closed=true
  for(const d of document.querySelectorAll('dialog[open]'))d.close()
  $('review').hidden=$('help').hidden=true
  $('status').textContent=decision.action==='approve'
    ? 'Signed off on '+label(decision.favorite)+'. Review complete.'
    : 'Feedback saved for round '+round.id+'. The next round will appear here when ready.'
  update()
}
async function submit(action){
  if(busy||closed)return
  busy=true
  $('send').disabled=$('sign').disabled=true
  $('warning').textContent=''
  const body={action,round:round.id,notes:$('notes').value.trim(),favorite,heard:[...heard],
    reactions:Object.fromEntries([...keep].map(id=>[id,'keep']))}
  try{
    const r=await fetch('/review',{method:'POST',headers:{...headers,'Content-Type':'application/json'},body:JSON.stringify(body)})
    if(r.status===409){await refresh();if(!closed&&!$('warning').textContent)throw Error('Review changed');return}
    if(!r.ok)throw Error('Submission failed')
    finish(body)
  }catch{
    $('confirm').close()
    $('warning').textContent='Couldn’t confirm delivery. Your notes are still here. Check Wi-Fi and try again.'
  }finally{
    busy=false
    $('send').disabled=$('sign').disabled=false
  }
}
$('send').onclick=()=>submit('revise')
$('sign').onclick=()=>submit('approve')
$('phone').onclick=async()=>{
  try{
    if(!$('code').src)$('code').src=URL.createObjectURL(await (await get('/qr')).blob())
    $('mobile').showModal()
  }catch{$('status').textContent='Couldn’t load the code. Check your Wi-Fi.'}
}
$('repeat').onclick=()=>$('repeat').textContent.trim()==='Stop'?stop():play(current,3)
document.addEventListener('keydown',e=>{
  if(!current||document.querySelector('dialog[open]')||e.metaKey||e.altKey||e.ctrlKey||e.repeat)return
  if(e.key==='Escape'&&$('list').inert){$('back').click();return}
  if(e.code==='Space'&&e.target===document.body){e.preventDefault();play(current)}
  if(!['ArrowLeft','ArrowRight'].includes(e.key))return
  e.preventDefault()
  const ids=[...clips.keys()]
  play(ids[(ids.indexOf(current)+(e.key==='ArrowLeft'?-1:1)+ids.length)%ids.length])
})
async function refresh(){
  if(document.hidden||!current)return
  const data=await (await get('/round')).json()
  if(data.round.id!==round.id){
    if(!$('form').open)location.reload()
    else $('warning').textContent='A new round is ready. Copy your notes before refreshing.'
  }else if(!closed && data.decision)finish(data.decision)
}
document.addEventListener('visibilitychange',()=>document.hidden?stop():refresh().catch(()=>{}))
async function init(){
  const data=await (await get('/round')).json()
  round=data.round
  authorized=data.authorized
  $('phone').hidden=!authorized
  $('title').textContent=round.title
  $('question').textContent=round.prompt
  $('number').textContent=round.id
  context=new (window.AudioContext||window.webkitAudioContext)()
  const buffers=await Promise.all(round.sounds.map(async s=>{
    const wav=await (await get('/'+round.id+'/'+s.id+'.wav')).arrayBuffer()
    return context.decodeAudioData(wav)
  }))
  round.sounds.forEach((s,i)=>track(s,buffers[i]))
  select(find(url.searchParams.get('variant'))?.id||round.sounds[0].id)
  mock()
  $('instruction').textContent='Play a sound below, then tap a notification to try it.'
  $('repeat').disabled=false
  if(!authorized)$('status').textContent='Preview only. Use the private review link to give feedback.'
  update()
  if(data.decision)finish(data.decision)
  setInterval(()=>refresh().catch(()=>{}),30000)
}
init().catch(()=>{$('instruction').textContent='Couldn’t load the previews. Check your Wi-Fi and refresh.'})
