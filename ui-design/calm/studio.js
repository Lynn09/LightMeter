// Design study only. All optics and capture data below are illustrative.
function renderStudio(source){
  const board=document.querySelector('.board')
  document.querySelector('aside').textContent='每次测光独立保存 · 按画面和时间回看，卷名与张号均可留空 · 原型记录及导入图片仅在当前页面保留'
  const gates=[['135',36,24],['645',56,41.5],['6×6',56,56],['6×7',70,56],['4×5',120,96]]
  const devices=[['三摄 · 13 / 24 / 77',[13,24,77]],['双摄 · 13 / 26',[13,26]],['单摄 · 28',[28]],['三摄 · 14 / 24 / 120',[14,24,120]]]
  const lenses=[20,24,28,35,40,50,65,75,80,85,90,105,135,150,180,210]
  const list=(items,current)=>items.map((v,i)=>'<option value="'+i+'" '+(i===current?'selected':'')+'>'+v+'</option>').join('')
  const q=id=>board.querySelector('#'+id)
  const screen=(n,title,caption,top,content)=>`
    <section><div class="tag">0${n}<b>${title}</b>${caption}</div>
    <div class="phone lab"><div class="row status"><span>9:41</span><span>LightMeter　/　${n}</span></div>
    <div class="row top"><span class="film">${top}</span><small id="meta${n}"></small></div>
    ${content}<div class="home"></div></div></section>`

  board.innerHTML=screen(1,'带着模拟取景','METER','Portra 400',`
    <div class="mat" id="live"><canvas id="finder"></canvas><i class="target"></i><span class="note">模拟开启　·　中央点测光</span></div>
    <div class="details">
      <div class="row"><button id="gear"></button><span class="muted" id="glass"></span></div>
      <div class="settings" hidden>
        <div class="row"><span>模拟设备</span><select id="device" class="device" aria-label="模拟设备">${list(devices.map(d=>d[0]),0)}</select></div>
        <div class="inputs row"><label>胶片画幅<select id="gate">${list(gates.map(g=>g[0]),2)}</select></label>
        <label>实际焦距<select id="lens">${list(lenses.map(l=>l+' mm'),8)}</select></label></div>
        <div class="rail" id="cameras"></div>
        <div class="muted" id="hint"></div>
      </div>
      <div class="meter">
        <div class="row muted"><span>曝光补偿</span><span id="bias" class="mark"></span></div>
        <input type="range" min="-6" max="6" value="0" id="offset" aria-label="曝光补偿">
        <div class="readings"><label>光圈优先<select id="ap">${list(['f/2.8','f/4','f/5.6','f/8','f/11','f/16'],2)}</select></label>
        <div>建议快门<strong id="time"></strong></div></div>
      </div>
    </div>
    <div class="bottom"><button class="primary" id="capture">测光并拍照</button></div>`)+
    screen(2,'按读数拍胶片','EXPOSE','Portra 400',`
    <div class="mat"><canvas id="proof"></canvas><span class="note">已定格　·　手机模拟照已记录</span></div>
    <div class="details">
      <div class="row"><span id="fixed"></span><span class="muted" id="when"></span></div>
      <div class="transfer">请在胶片相机上设置</div>
      <div class="readings"><div>光圈<strong id="fstop"></strong></div><div>快门<strong id="speed"></strong></div></div>
      <div class="row muted"><span id="ev"></span><span>EI 400</span><span id="adjust"></span></div>
    </div>
    <div class="bottom"><button id="review">查看记录</button><button class="primary" id="advance">继续取景</button></div>`)+
    screen(3,'冲扫后对照','COMPARE','测光记录',`
    <div class="mat split" id="split"><canvas id="compare"></canvas><span class="note" id="left"></span><span class="note" id="right"></span></div>
    <div class="details">
      <div><div class="row muted"><span>手机模拟</span><span>胶片扫描</span></div>
      <input id="position" type="range" aria-label="对照位置" value="50"></div>
      <div id="record" class="readout"></div>
      <button id="notes" class="row"><span id="summary"></span><span class="mark">编辑</span></button>
      <div class="thumbs" id="frames"></div>
    </div><div class="bottom"><button id="nextScan" hidden></button><button class="primary" id="import">添加扫描图</button><input id="file" type="file" accept="image/*" multiple hidden>
      <dialog id="editor"><form id="form">
        <h3>胶卷备注</h3>
        <p>两项都可留空，张号按底片实际编号填写。</p>
        <label>卷名<input id="roll" list="rolls" maxlength="32" placeholder="如 秋日散步"></label><datalist id="rolls"></datalist>
        <label>底片张号<input id="index" maxlength="16" placeholder="如 12、12A 或 18–20"></label>
        <div class="row"><button type="button" id="cancel">取消</button><button class="primary">保存</button></div>
      </form></dialog></div>`)
  let manual=0,selected=0,current,panX=0,panY=0
  const frames=[]
  const raw=source.getContext('2d').getImageData(0,0,800,856)
  function tint(amount,example=false){
    const c=source.cloneNode(),ctx=c.getContext('2d'),img=ctx.createImageData(raw),p=img.data
    for(let i=0;i<p.length;i+=4){
      const a=amount/100
      p[i]=raw.data[i]*(1+.06*a)+a*(example?16:9)
      p[i+1]=raw.data[i+1]*(1-.04*a)+a*(example?1:6)
      p[i+2]=raw.data[i+2]*(1-.19*a)+a*12
      p[i+3]=255
    }
    ctx.putImageData(img,0,0)
    return c
  }
  const example=tint(95,true)
  for(const canvas of board.querySelectorAll('canvas'))canvas.width=canvas.height=800

  const simulated=tint(65)
  const num=n=>String(n).padStart(2,'0')
  const bias=n=>(n>0?'+':'')+n.toFixed(1)+' EV'
  const gateName=s=>s.format+'　'+s.f+' mm'
  function optics(){
    const [,cams]=devices[q('device').selectedIndex]
    const [format,w,h]=gates[q('gate').selectedIndex]
    const f=lenses[q('lens').selectedIndex],a=w/f,b=h/f
    const diag=Math.hypot(36,24)
    const fits=mm=>Math.max(a,b)<=.8*diag/mm && Math.min(a,b)<=.6*diag/mm
    const best=cams.filter(fits).pop(),mm=manual||best||cams[0]
    const valid=fits(mm)
    q('glass').textContent=(manual?'手动':'自动')+' · '+mm+' mm 等效'
    q('cameras').innerHTML=[0,...cams].map(v=>'<button class="'+(v===manual?'active':'')+'">'+(v?v+' mm':'自动')+'</button>').join('')
    ;[0,...cams].forEach((v,i)=>q('cameras').children[i].onclick=()=>{manual=v;optics()})
    q('hint').textContent=valid?'已覆盖目标画幅':best?'视角不足 · 请切换至 '+best+' mm':'视角不足 · 请增加胶片镜头焦距'
    q('capture').disabled=!valid
    const side=800*Math.min(.94,Math.max(a,b)/.93)
    const width=side*w/Math.max(w,h),height=side*h/Math.max(w,h)
    const x=Math.min(800-width,Math.max(0,(800-width)*.62+panX))
    const y=Math.min(856-height,Math.max(0,(856-height)*.46+panY))
    const ap=q('ap'),offset=q('offset').value/3
    const light=raw.data[4*(Math.floor(y+height/2)*800+Math.floor(x+width/2))+1]
    const ev=10+Math.log2(Math.max(20,light)/130)*1.6
    const seconds=125*2**(ev-10+2-ap.selectedIndex-offset)
    const speeds=[1,2,4,8,15,30,60,125,250,500,1000,2000,4000,8000]
    const speed=speeds.reduce((a,b)=>Math.abs(Math.log(a/seconds))<Math.abs(Math.log(b/seconds))?a:b)
    current={format,f,mm,w,h,crop:[x,y,width,height],ap:ap.selectedOptions[0].textContent,
             time:speed===1?'1″':'1/'+speed,ev,offset,tinted:simulated}
    q('gear').textContent=gateName(current)+'　⌄'
    q('bias').textContent=bias(offset)
    q('time').textContent=valid?current.time:'—'
    const ctx=q('finder').getContext('2d')
    ctx.clearRect(0,0,800,800)
    if(valid)draw(ctx,current,simulated)
    q('live').querySelector('.note').textContent=valid?'模拟开启　·　中央点测光':'视角不足 · 请更换镜头'
  }
  function draw(ctx,shot,image,scan=false){
    const k=800/Math.max(shot.w,shot.h),W=k*shot.w,H=k*shot.h
    const rect=[(800-W)/2,(800-H)/2,W,H]
    if(scan){
      const ratio=Math.min(800/image.width,800/image.height)
      ctx.drawImage(image,(800-image.width*ratio)/2,(800-image.height*ratio)/2,image.width*ratio,image.height*ratio)
    }else {
      ctx.save()
      if(image!==example)ctx.filter='brightness('+Math.pow(2,shot.offset*.45)+')'
      ctx.drawImage(image,...shot.crop,...rect)
      ctx.restore()
    }
  }
  function compare(){
    const shot=frames[selected],ctx=q('compare').getContext('2d'),pos=Number(q('position').value)

    const x=8*pos
    ctx.clearRect(0,0,800,800)
    ctx.save();ctx.beginPath();ctx.rect(0,0,x,800);ctx.clip()
    draw(ctx,shot,shot.tinted);ctx.restore()
    ctx.save();ctx.beginPath();ctx.rect(x,0,800-x,800);ctx.clip()
    draw(ctx,shot,shot.scan||example,!!shot.scan);ctx.restore()
    ctx.fillStyle='#fff9eb';ctx.fillRect(x-1,0,2,800)
    ctx.beginPath();ctx.arc(x,400,15,0,Math.PI*2);ctx.fill()
    q('left').textContent='手机模拟'
    q('right').textContent=shot.scan?'胶片扫描':'扫描示意'
  }

  const clock=t=>[t.getHours(),t.getMinutes()].map(num).join(':')
  const stamp=t=>num(t.getMonth()+1)+'/'+num(t.getDate())+'　'+clock(t)
  function record(){
    const shot=frames[selected]
    q('meta3').textContent=stamp(shot.date)
    q('summary').textContent=[shot.roll,shot.index&&'#'+shot.index].filter(Boolean).join(' · ')||'卷名与张号（选填）'
    q('record').innerHTML='<div class="row"><b>Portra 400</b><span>'+gateName(shot)+'</span></div><div class="row muted"><span>'+shot.ap+'　'+shot.time+'　EI 400</span><span>'+bias(shot.offset)+'</span></div>'
    const strip=q('frames');strip.replaceChildren()
    frames.forEach((s,i)=>{
      const b=document.createElement('button')
      const picture=document.createElement('canvas')
      picture.width=picture.height=80
      const ctx=picture.getContext('2d')
      ctx.scale(.1,.1);draw(ctx,s,s.tinted)
      b.append(picture,clock(s.date))
      b.title=stamp(s.date)+' '+s.roll+' '+s.index
      b.className=selected===i?'active':''
      b.onclick=()=>{selected=i;record()};strip.append(b)
    })
    const active=strip.children[selected]
    strip.scrollLeft=active.offsetLeft-strip.offsetLeft-strip.clientWidth/2+active.offsetWidth/2
    q('nextScan').hidden=shot.scans.length<2
    q('nextScan').textContent='扫描 '+(shot.cursor+1)+' / '+shot.scans.length+'　›'
    shot.scan=shot.scans[shot.cursor]
    compare()
  }
  q('notes').onclick=()=>{
    const shot=frames[selected]
    q('roll').value=shot.roll
    q('index').value=shot.index
    q('rolls').replaceChildren(...Array.from(new Set(frames.map(s=>s.roll).filter(Boolean)),v=>new Option(v,v)))
    q('editor').showModal()
  }
  q('cancel').onclick=()=>q('editor').close()
  q('form').onsubmit=e=>{
    e.preventDefault()
    const shot=frames[selected]
    shot.roll=q('roll').value.trim()
    shot.index=q('index').value.trim()
    q('editor').close();record()
  }
  q('nextScan').onclick=()=>{
    const shot=frames[selected]
    shot.cursor=(shot.cursor+1)%shot.scans.length;record()
  }
  function capture(date=new Date()){
    const shot={...current,date,roll:'',index:'',scans:[],cursor:0}
    frames.push(shot)
    selected=frames.length-1
    const ctx=q('proof').getContext('2d')
    ctx.clearRect(0,0,800,800)
    ctx.drawImage(q('finder'),0,0)
    q('meta2').textContent=stamp(date)
    q('fixed').textContent=gateName(shot)
    q('when').textContent='手机 '+shot.mm+' mm 等效'
    q('fstop').textContent=shot.ap
    q('speed').textContent=shot.time
    q('ev').textContent='EV100 '+shot.ev.toFixed(1)
    q('adjust').textContent=bias(shot.offset)
    record()
  }
  const live=q('live')
  live.onpointerdown=e=>live.setPointerCapture(e.pointerId)
  live.onpointermove=e=>{
    if(!live.hasPointerCapture(e.pointerId))return
    const step=Math.max(...current.crop.slice(2))/live.clientWidth
    panX-=step*e.movementX;panY-=step*e.movementY;optics()
    panX=current.crop[0]-(800-current.crop[2])*.62
    panY=current.crop[1]-(856-current.crop[3])*.46
  }
  q('gear').onclick=()=>{
    const settings=board.querySelector('.settings')
    settings.hidden=!settings.hidden
    board.querySelector('.meter').hidden=!settings.hidden
  }
  q('device').onchange=()=>{manual=0;optics()}
  q('gate').onchange=q('lens').onchange=q('ap').onchange=q('offset').oninput=optics
  q('capture').onclick=()=>{
    capture()
    if(innerWidth<981)q('proof').scrollIntoView({block:'center'})
  }
  q('advance').onclick=()=>{live.scrollIntoView({block:'center'});q('capture').focus({preventScroll:true})}
  q('review').onclick=()=>{
    selected=frames.length-1;record()
    q('split').scrollIntoView({block:'center'})
    q('notes').focus({preventScroll:true})
  }
  q('position').oninput=compare
  const split=q('split')
  function slide(e){
    const r=split.getBoundingClientRect()
    q('position').value=(e.clientX-r.left)*100/r.width;compare()
  }
  split.onpointerdown=e=>{split.setPointerCapture(e.pointerId);slide(e)}
  split.onpointermove=e=>{if(split.hasPointerCapture(e.pointerId))slide(e)}
  q('import').onclick=()=>q('file').click()
  q('file').onchange=async e=>{
    const shot=frames[selected],files=Array.from(e.target.files)
    e.target.value=''
    for(const file of files){
      try{
        const image=await createImageBitmap(file)
        shot.scans.push(image)
        shot.cursor=shot.scans.length-1
      }catch{alert('无法读取图片，请选择 JPEG 或 PNG。')}
    }
    record()
  }
  q('meta1').textContent='EI 400'
  const now=new Date()
  for(const [x,y,minutes] of [[-120,70,105],[100,-50,64],[-60,-80,23],[0,0,0]]){
    panX=x;panY=y;optics();capture(new Date(now-minutes*60000))
  }
}
