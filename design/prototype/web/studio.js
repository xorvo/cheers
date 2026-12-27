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
const motion = name => 1000*parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--motion-'+name))
let active, preview, felt, octave, drop, drag, cancelUndo
const dismissing = () => round?.interaction==='dismiss'
const undoing = () => round?.interaction==='undo'
const revealing = () => round?.interaction==='reveal'
const selecting = () => round?.interaction==='selection'
const actionReview = () => round?.interaction==='action'
const filterReview = () => revealing() || selecting()
const swipeEnabled = () => dismissing() || undoing()
const rowMotion = []
function resetPreview(){
  for(const animation of rowMotion.splice(0)) animation.cancel()
  if(swipeEnabled()) updateCount()
  cancelUndo?.()
  if(!preview)return
  preview.cancel()
  preview=null
  $('rows').firstChild.classList.remove('lit')
}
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
  if(filterReview()) setChooser(false)
  $('actions').querySelector('.lit')?.classList.remove('lit')
  resetPreview()
  if(source) {source.stop();source=null}
  document.querySelectorAll('.sounding').forEach(el=>el.classList.remove('sounding'))
  $('repeat').lastChild.textContent=' Play 3 times'
}
function cue(buffer, delay=0){
  const node=context.createBufferSource()
  source=node
  node.buffer=buffer
  node.connect(context.destination)
  node.start(context.currentTime + delay/1000)
}
async function play(id,count=1,{row=null,distance=0,manualReveal=false,choice}={}) {
  stop()
  const serial = sequence
  const reference = round.interaction!=='open'
  const demo = !reference && round.previewDrawer && !row && !reduced.matches
  const opening = reference && row && !distance
  const pair = !row && $('withReference').checked
  if((demo || reference) && active && !actionReview()) closeDetail(false)
  if(!opening)select(id)
  const clip = clips.get(id)
  if (authorized && !closed) $('status').textContent=''
  try {
    // Unlock Web Audio inside the gesture, before waiting for the press highlight.
    const ready = context.state==='running' ? Promise.resolve() : context.resume()
    if(row && !distance) showDetail(row)
    await ready
    if (serial!==sequence) return
    if(opening){
      cue(felt)
      return
    }
    if(actionReview() && !active){
      cue(felt)
      await showDetail($('rows').firstChild,false)
      if(serial!==sequence || !active)return
      await wait(480)
      if(serial!==sequence || !active || document.hidden)return
    }
    if(selecting() && manualReveal){
      setChooser(true)
      cue(drop)
      return
    }
    if (count>1) $('repeat').lastChild.textContent=' Stop'
    for(let n=0;n<count;n++){
      if(serial!==sequence || document.hidden) break
      const press = reduced.matches ? 0 : motion('press')
      const target = row || $('rows').firstChild
      if(actionReview()){
        toggleAction()
      }else if(undoing()){
        if(row || pair){
          const lead = previewDismiss(target,distance)
          cue(octave,lead)
          if(lead)await wait(lead)
          if(serial!==sequence)return
          updateCount(1)
          const restore = await offerUndo(!!row)
          if(serial!==sequence || document.hidden)return
          if(!restore){stop();return}
        }
        restoreRow(target)
      }else if(selecting()){
        // Undefined previews alternate between Omarchy and All. Null is an explicit clear.
        const next = choice===undefined ? (filter ? null : {column:1,name:'Omarchy'}) : choice
        if(pair && choice===undefined){
          setChooser(true)
          cue(drop)
          await wait(500)
          if(serial!==sequence || document.hidden)return
          const option = [...$('filters').children].find(el=>el.dataset.name===(next?.name || 'All'))
          if(option && press){
            option.classList.add('lit')
            await wait(press)
            if(serial!==sequence || document.hidden)return
          }
        }
        applyFilter(next)
      }else if(pair){
        cue(felt)
        if(!reduced.matches)previewDetail(press)
        await wait(reduced.matches?620:press+motion('detail')+140+motion('rows')+80)
        if(serial!==sequence)return
        resetPreview()
      }
      if(demo) previewDetail(press)
      if(revealing()) setChooser(true)
      const delay = dismissing()
        ? previewDismiss(target,distance)
        : round.previewDrawer && !find(id).atPress ? press : 0
      cue(clip.buffer,delay)
      if(delay)await wait(delay)
      if(serial!==sequence)return
      if(dismissing())updateCount(1)
      clip.el.classList.add('sounding')
      heard.add(id)
      update()
      await wait(Math.max(220,clip.buffer.duration*1000))
      if(serial!==sequence) return
      clip.el.classList.remove('sounding')
      if(actionReview())lastAction.classList.remove('lit')
      if(revealing()){
        if(manualReveal)return
        await wait(Math.max(0,850-clip.buffer.duration*1000))
        if(serial!==sequence)return
        setChooser(false)
      }
      if(demo && preview){
        await preview.finished.catch(()=>{})
        if(serial!==sequence)return
        resetPreview()
      }
      if(dismissing()){
        await wait(Math.max(0,(row?940:570)-Math.max(220,clip.buffer.duration*1000)))
        if(serial!==sequence)return
        restoreRow(target)
        if(!reduced.matches)await wait(motion('release'))
        if(serial!==sequence)return
      }
      if(n+1<count) await wait(demo?140:260)
    }
    if(serial===sequence) stop()
  } catch {
    if(serial!==sequence)return
    stop()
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
function fillDetail(row){
  const [source,device,,message,body]=queue[row.dataset.index]
  $('source').textContent=source+' · '+device
  $('message').textContent=message
  $('body').textContent=body
}
// Waveform comparisons run without moving keyboard focus or leaving the list.
function previewDetail(press){
  const row=$('rows').firstChild
  row.classList.add('lit')
  fillDetail(row)
  const slide=motion('detail'), hold=140, back=motion('rows')
  const duration=slide+hold+back
  const off='translateX(101%)'
  preview=$('detail').animate([
    {transform:off,easing:'cubic-bezier(.2,.72,.16,1)'},
    {transform:'translateX(0)',offset:slide/duration},
    {transform:'translateX(0)',offset:(slide+hold)/duration,easing:'ease-in-out'},
    {transform:off}
  ],{delay:press,duration})
}
async function showDetail(row,focus=true,initial=false){
  active=row
  row.classList.add('lit')
  fillDetail(row)
  if(actionReview()){
    row.classList.add('read')
    renderActions()
  }
  if(!initial && !reduced.matches)await wait(motion('press'))
  if(active!==row)return
  $('list').inert=true
  $('detail').inert=false
  $('detail').parentElement.classList.add('open')
  if(focus)$('back').focus({preventScroll:true})
}
function closeDetail(focus=true){
  if(!active)return
  if(actionReview())stop()
  $('detail').parentElement.classList.remove('open')
  $('detail').inert=true
  $('list').inert=false
  active.classList.remove('lit')
  if(focus)active.focus({preventScroll:true})
  active=null
}
const compact=matchMedia('(max-width:850px)')
const visibleQueue=()=>compact.matches ? queue.slice(0,2) : queue
function updateCount(removed=0){
  const count = visibleQueue().length
  $('list').querySelector('sup').textContent=String(count-removed).padStart(2,'0')
}
// Waveforms simulate the drag. For a real swipe the finger already did that
// work, so the release and the start of the sound share the same moment.
function previewDismiss(row, distance){
  const lead = distance || reduced.matches ? 0 : 170
  const slide = reduced.matches ? 0 : motion('rows')
  const width = row.offsetWidth
  const start = distance || width*0.44
  const move = (element,frames,options) => {
    rowMotion.push(element.animate(frames,{...options,fill:'forwards'}))
  }
  if(lead)move(row,[{transform:'translateX(0)'},{transform:'translateX('+start+'px)'}],
    {duration:lead,easing:'ease-in'})
  move(row,[{transform:'translateX('+start+'px)'},{transform:'translateX(100%)'}],
    {delay:lead,duration:slide*0.69,easing:'ease-out'})
  const close = {delay:lead+slide*0.42,duration:slide,easing:'ease-in-out'}
  move(row,[{opacity:1},{opacity:0}],close)
  for(let next=row.nextElementSibling;next;next=next.nextElementSibling){
    move(next,[{transform:'translateY(0)'},{transform:'translateY(-'+row.offsetHeight+'px)'}],close)
  }
  return lead
}
function restoreRow(row){
  resetPreview()
  if(reduced.matches)return
  const options = {duration:motion(undoing()?'rows':'release'),easing:'ease-out'}
  rowMotion.push(row.animate([{opacity:0},{opacity:1}],options))
  for(let next=row.nextElementSibling;next;next=next.nextElementSibling){
    rowMotion.push(next.animate([{transform:'translateY(-'+row.offsetHeight+'px)'},{transform:'translateY(0)'}],options))
  }
}
// Real swipes wait for an explicit tap. Waveform comparisons simulate that tap.
function offerUndo(manual){
  return new Promise(resolve=>{
    const bar=$('undoBar'), button=$('undo')
    $('list').inert=true
    bar.hidden=false
    const press=manual || reduced.matches ? 0 : motion('press')
    const highlight=press && setTimeout(()=>button.classList.add('lit'),600-press)
    const timer=setTimeout(()=>finish(!manual),manual?motion('undo'):600)
    function finish(restore){
      clearTimeout(highlight)
      clearTimeout(timer)
      button.classList.remove('lit')
      button.onclick=cancelUndo=null
      bar.hidden=true
      $('list').inert=false
      resolve(restore)
    }
    button.onclick=()=>finish(true)
    cancelUndo=()=>finish(false)
  })
}
function swipe(row){
  let moved=false, tracking, snapBack
  row.addEventListener('pointerdown',e=>{
    if(!e.isPrimary || e.button!==0 || active || drag)return
    stop()
    snapBack?.cancel()
    moved=false
    drag=row
    tracking={id:e.pointerId,x:e.clientX,y:e.clientY,offset:0}
    row.setPointerCapture(e.pointerId)
  })
  row.addEventListener('pointermove',e=>{
    if(tracking?.id!==e.pointerId)return
    const dx=e.clientX-tracking.x, dy=e.clientY-tracking.y
    if(!moved && Math.hypot(dx,dy)<7)return
    moved=true
    if(Math.abs(dy)>Math.abs(dx) && !tracking.offset)tracking.vertical=true
    if(tracking.vertical)return
    tracking.offset=Math.min(row.offsetWidth,Math.max(0,dx))
    row.classList.add('dragging')
    row.classList.toggle('armed',tracking.offset>=row.offsetWidth*0.35)
    if(!tracking.anim){
      tracking.anim=row.animate([{transform:'translateX(0)'},{transform:'translateX(100%)'}],
        {duration:row.offsetWidth,fill:'both'})
      tracking.anim.pause()
    }
    tracking.anim.currentTime=tracking.offset
  })
  function end(e){
    if(tracking?.id!==e.pointerId)return
    const {offset,anim}=tracking
    anim?.cancel()
    tracking=null
    drag=null
    const commit=e.type==='pointerup' && row.classList.contains('armed')
    row.classList.remove('dragging','armed')
    if(commit)play(current,1,{row,distance:offset})
    else if(offset && !reduced.matches)snapBack=row.animate(
      [{transform:'translateX('+offset+'px)'},{transform:'translateX(0)'}],
      {duration:motion('release'),easing:'ease-out'})
  }
  for(const event of ['pointerup','pointercancel','lostpointercapture'])row.addEventListener(event,end)
  row.addEventListener('click',e=>{
    if(moved && e.detail!==0){e.preventDefault();e.stopImmediatePropagation()}
  },true)
}
let filter=null
function setChooser(open){
  const panel=$('filters')
  if(panel.hidden===!open)return
  panel.querySelector('.lit')?.classList.remove('lit')
  $('toggleFilters').setAttribute('aria-expanded',open)
  panel.hidden=!open
  $('rows').hidden=open
  const entering=open?panel:$('rows')
  if(open)panel.scrollTop=0
  if(!reduced.matches){
    const from=open ? {opacity:0,transform:'translateX(-12px)'} : {opacity:0}
    entering.animate([from,{opacity:1,transform:'none'}],{duration:motion(!open && selecting()?'selection':'rows'),easing:'ease-out'})
  }
}
function applyFilter(choice){
  const wasOpen=!$('filters').hidden
  setChooser(false)
  filter=choice
  renderFilters()
  if(selecting() && !reduced.matches){
    const options={duration:motion('selection'),easing:'ease-out'}
    $('toggleFilters').animate([{opacity:0.45},{opacity:1}],options)
    if(!wasOpen && !$('rows').getAnimations().length)$('rows').animate([{opacity:0},{opacity:1}],options)
  }
}
function chooseFilter(choice){
  const same=filter?.column===choice?.column && filter?.name===choice?.name
  if(selecting() && !same)play(current,1,{choice})
  else {
    stop()
    if(!same)applyFilter(choice)
  }
  $('toggleFilters').focus({preventScroll:true})
}
function renderFilters(){
  const items=visibleQueue()
  const matches=item=>!filter || item[filter.column]===filter.name
  const toggle=$('toggleFilters')
  toggle.firstChild.textContent=filter?.name || 'All'
  if(selecting())$('clearFilter').hidden=!filter
  toggle.querySelector('sup').textContent=String(items.filter(matches).length).padStart(2,'0')
  for(const row of $('rows').children)row.hidden=!matches(queue[row.dataset.index])
  const panel=$('filters')
  panel.replaceChildren()
  function option(choice,count){
    const button=document.createElement('button')
    const title=document.createElement('span'), total=document.createElement('small')
    title.textContent=choice?.name || 'All notifications'
    button.dataset.name=choice?.name || 'All'
    total.textContent=count
    button.setAttribute('aria-pressed',filter?.column===choice?.column && filter?.name===choice?.name)
    button.append(title,total)
    button.onclick=()=>chooseFilter(choice)
    panel.append(button)
  }
  option(null,items.length)
  for(const [column,title] of [[1,'Devices'],[0,'Sources']]){
    const label=document.createElement('div')
    label.className='label'
    label.textContent=title
    panel.append(label)
    for(const name of new Set(items.map(item=>item[column]))){
      option({name,column},items.filter(item=>item[column]===name).length)
    }
  }
}
function setupFilters(){
  const toggle=document.createElement('button')
  toggle.id='toggleFilters'
  toggle.setAttribute('aria-controls','filters')
  toggle.setAttribute('aria-expanded','false')
  toggle.append(...$('heading').childNodes)
  $('heading').append(toggle)
  if(selecting()){
    const clear=document.createElement('button')
    clear.id='clearFilter'
    clear.setAttribute('aria-label','Clear filter')
    clear.textContent='×'
    clear.onclick=()=>chooseFilter(null)
    $('heading').append(clear)
  }
  toggle.onclick=()=>$('filters').hidden ? play(current,1,{manualReveal:true}) : stop()
  renderFilters()
  compact.addEventListener('change',()=>{
    if(filter && !visibleQueue().some(item=>item[filter.column]===filter.name))filter=null
    renderFilters()
  })
}
// In-memory mock state only. Each sample notification has a distinct source.
let lastAction
function renderActions(){
  const source=queue[active.dataset.index][0]
  const labels={
    read:['Mark as read','Mark as unread'],
    muted:['Mute '+source,'Unmute '+source],
    saved:['Save','Unsave']
  }
  for(const button of $('actions').children){
    const name=button.dataset.action
    const enabled=active.classList.contains(name)
    button.classList.toggle('enabled',enabled)
    button.querySelector('span').textContent=labels[name][Number(enabled)]
  }
}
function toggleAction(){
  active.classList.toggle(lastAction.dataset.action)
  lastAction.classList.add('lit')
  renderActions()
}
function setupActions(){
  $('actions').hidden=false
  lastAction=$('actions').querySelector('[data-action=saved]')
  for(const button of $('actions').children){
    button.onclick=()=>{
      lastAction=button
      play(current)
    }
  }
  const screen=$('detail').parentElement
  screen.classList.add('initial')
  showDetail($('rows').firstChild,false,true)
  requestAnimationFrame(()=>requestAnimationFrame(()=>screen.classList.remove('initial')))
}
function mock(){
  queue.forEach(([source,device,time,message],index)=>{
    const el=document.createElement('button')
    el.className='row'
    el.dataset.index=index
    if(swipeEnabled())swipe(el)
    el.innerHTML='<span class="meta">'+source+' <small>'+device+'</small><time>'+time+'</time></span><span class="title">'+message+'</span>'
    el.onclick=()=>{if(!active)play(current,1,{row:el})}
    $('rows').append(el)
  })
  $('back').onclick=()=>closeDetail()
  if(filterReview())return setupFilters()
  if(actionReview())setupActions()
  updateCount()
  addEventListener('resize',()=>updateCount(cancelUndo?1:0))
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
    ? 'Signed off on '+label(decision.favorite)+' for this interaction.'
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
  if(e.key==='Escape'&&cancelUndo){stop();return}
  if(e.key==='Escape'&&!$('filters').hidden){stop();$('toggleFilters').focus({preventScroll:true});return}
  if(e.key==='Escape'&&active){$('back').click();return}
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
  if(actionReview()){
    document.body.classList.add('action')
    $('scope').textContent='This selects one sound for read, save and mute. Nothing ships from this demo.'
    document.querySelector('.hint').textContent='Try any command. Waveforms repeat the last command you tapped, starting with Save. Use All to try a different notification.'
  }
  if(filterReview())document.body.classList.add('reveal')
  if(selecting()){
    document.body.classList.add('selection')
    $('soundsLabel').hidden=true
    $('pair').hidden=false
    $('pair').lastChild.textContent='Play Drop first'
    $('withReference').checked=true
    $('scope').textContent='This ends the review for changing and clearing filters. Nothing ships from this demo.'
    document.querySelector('.hint').textContent='Opening filters plays Drop. Choose a device or source to hear the candidate. Clear with × to hear it again.'
    drop=await context.decodeAudioData(await (await get('/reveal.wav')).arrayBuffer())
  }
  if(revealing()){
    $('scope').textContent='This ends the review for revealing filters. Nothing ships from this demo.'
    document.querySelector('.hint').textContent='Tap the heading to open filters. Choosing a device or source is silent. Tap a notification to compare with Felt.'
  }
  if(round.interaction!=='open'){
    felt=await context.decodeAudioData(await (await get('/open.wav')).arrayBuffer())
  }
  if(swipeEnabled()){
    document.body.classList.add('dismiss')
    $('soundsLabel').hidden=true
    $('pair').hidden=false
    $('scope').textContent='This ends the '+(undoing()?'Undo':'dismissal')+' review. Nothing ships from this demo.'
    document.querySelector('.hint').textContent=undoing()
      ? 'Tap to hear Felt. Swipe right to hear Octave. Tap Undo to try the selected sound.'
      : 'Tap a row to open it with Felt. Swipe right to dismiss. Rows reset for the next try.'
    if(undoing()){
      $('pair').lastChild.textContent='Play Octave first'
      $('withReference').checked=true
      octave=await context.decodeAudioData(await (await get('/dismiss.wav')).arrayBuffer())
    }
  }
  const buffers=await Promise.all(round.sounds.map(async s=>{
    const wav=await (await get('/'+round.id+'/'+s.id+'.wav')).arrayBuffer()
    return context.decodeAudioData(wav)
  }))
  round.sounds.forEach((s,i)=>track(s,buffers[i]))
  select(find(url.searchParams.get('variant'))?.id||round.sounds[0].id)
  mock()
  $('instruction').textContent=actionReview()
    ? 'Tap an action. Each sound repeats your last action.'
    : selecting()
    ? 'Tap All, choose a filter, then tap × to clear it.'
    : revealing()
    ? 'Tap the heading or preview a sound below.'
    : undoing()
    ? 'Swipe right, then tap Undo. Or play a sound below.'
    : dismissing()
    ? 'Swipe a row right to dismiss. Tap it to hear Felt.'
    : round.previewDrawer && !reduced.matches
    ? 'Tap a sound to see it with the slide.' + (['02','03'].includes(round.id)?' C is unchanged.':'')
    : 'Play a sound below, then tap a notification to try it.'
  $('repeat').disabled=false
  if(!authorized)$('status').textContent='Preview only. Use the private review link to give feedback.'
  update()
  if(data.decision)finish(data.decision)
  setInterval(()=>refresh().catch(()=>{}),30000)
}
init().catch(()=>{$('instruction').textContent='Couldn’t load the previews. Check your Wi-Fi and refresh.'})
