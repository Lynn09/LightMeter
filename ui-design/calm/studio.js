// Design study only. All optics and capture data below are illustrative.
function renderStudio(source){
  const board=document.querySelector('.board')
  document.querySelector('aside').textContent='模拟设备与示例画面 · 试拍仅保留在当前页面 · 导入扫描图只在本机预览，刷新后清除'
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
  board.innerHTML=screen(1,'选镜','OPTICS','取景',`
    <div class="mat"><canvas id="finder"></canvas><span class="note" id="glass"></span></div>
    <div class="details">
      <div class="row"><span class="muted">模拟设备</span><select id="device" class="device" aria-label="模拟设备">${list(devices.map(d=>d[0]),0)}</select></div>
      <div class="inputs row"><label>胶片画幅<select id="gate">${list(gates.map(g=>g[0]),2)}</select></label>
      <label>实际焦距<select id="lens">${list(lenses.map(l=>l+' mm'),8)}</select></label></div>
      <div class="rail" id="cameras"></div><div class="muted" id="hint"></div>
    </div><div class="bottom"><button id="rotate">切换横竖</button><button class="primary" id="continue">预览试拍</button></div>`)+
    screen(2,'试拍','PROOF','Portra 400',`
    <div class="mat"><canvas id="proof"></canvas><span id="look" class="note"></span></div>
    <div class="details">
      <div class="rail" id="looks"><button>手机原片</button><button class="active">胶片模拟</button></div>
      <div><div class="row muted"><span>模拟强度</span><span id="amount"></span></div>
      <input type="range" min="0" max="100" value="65" id="strength" aria-label="模拟强度"></div>
      <div class="row"><span class="big">f/5.6</span><span class="big">1/125</span><span class="muted">EI 400</span></div>
      <div class="row muted"><span>第 03 卷</span><span id="next"></span></div>
    </div><div class="bottom"><button class="primary" id="capture">试拍并记录</button></div>`)+
    screen(3,'对照','CONTACT SHEET','第 03 卷',`
    <div class="mat split" id="split"><canvas id="compare"></canvas><span class="note" id="left"></span><span class="note" id="right"></span></div>
    <div class="details">
      <div id="pairs" class="rail"><button>原片 / 模拟</button><button class="active">模拟 / 扫描</button></div>
      <div><div class="row muted"><span>拖动分界线</span><span id="percent"></span></div>
      <input id="position" type="range" aria-label="对照位置" value="50"></div>
      <div id="record" class="readout"></div><div class="thumbs" id="frames"></div>
    </div><div class="bottom"><button class="primary" id="import">导入本张扫描图</button><input id="file" type="file" accept="image/*" hidden></div>`)
  let manual=0,vertical=false,sim=true,pair=1,selected=0,current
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
  function optics(){
    const [,cams]=devices[q('device').selectedIndex]
    let [format,w,h]=gates[q('gate').selectedIndex]
    if(vertical)[w,h]=[h,w]
    const f=lenses[q('lens').selectedIndex],a=w/f,b=h/f
    // Compare both dimensions with a nominal 4:3 phone sensor, rotated to fit.
    const diag=Math.hypot(36,24)
    const fits=mm=>Math.max(a,b)<=.8*diag/mm && Math.min(a,b)<=.6*diag/mm
    const best=cams.filter(fits).pop(),mm=manual||best||cams[0]
    const valid=fits(mm)
    q('rotate').disabled=w===h
    q('meta1').textContent='等效 135 · '+Math.round(diag/Math.hypot(a,b))+' mm'
    q('glass').textContent=(manual?'手动':'自动')+' · '+mm+' mm 等效'
    q('cameras').innerHTML=[0,...cams].map(v=>'<button class="'+(v===manual?'active':'')+'">'+(v?v+' mm':'自动')+'</button>').join('')
    ;[0,...cams].forEach((v,i)=>q('cameras').children[i].onclick=()=>{manual=v;optics()})
    q('hint').textContent=valid?'完整覆盖 · '+(mm===best?'优先减少裁切':'可切换至 '+best+' mm 减少裁切'):best?'视角不足 · 请切换至 '+best+' mm':'视角不足 · 请增加胶片镜头焦距'
    if(valid&&Math.max(a,b)*1.25>1.3)q('hint').textContent='广角构图示意 · 场景已缩放'
    q('hint').className=valid?'muted':'mark'
    q('continue').disabled=q('capture').disabled=!valid
    q('meta2').textContent=format+' · '+f+' mm'
    const field=Math.max(a,b)*1.25
    const viewW=800*a/field,viewH=800*b/field
    const ctx=q('finder').getContext('2d')
    const zoom=Math.min(1,field/1.3)
    const side=800*zoom
    const sx=(800-side)*.64,sy=(856-side)*.39
    ctx.drawImage(source,sx,sy,side,side,0,0,800,800)
    const x=(800-viewW)/2,y=(800-viewH)/2
    ctx.beginPath();ctx.rect(0,0,800,800);ctx.rect(x,y,viewW,viewH)
    ctx.fillStyle='#0c100fb0';ctx.fill('evenodd')
    ctx.strokeStyle=valid?'#fff7dd':'#e5ac65';ctx.lineWidth=3;ctx.strokeRect(x,y,viewW,viewH)
    current={format,f,mm,valid,w,h,crop:[sx+x*zoom,sy+y*zoom,viewW*zoom,viewH*zoom]}
    proof()
  }
  function draw(ctx,shot,image,scan=false){
    const k=800/Math.max(shot.w,shot.h),W=k*shot.w,H=k*shot.h
    const rect=[(800-W)/2,(800-H)/2,W,H]
    if(scan){
      const ratio=Math.min(800/image.width,800/image.height)
      ctx.drawImage(image,(800-image.width*ratio)/2,(800-image.height*ratio)/2,image.width*ratio,image.height*ratio)
    }else ctx.drawImage(image,...shot.crop,...rect)
  }
  function proof(){
    const ctx=q('proof').getContext('2d')
    ctx.clearRect(0,0,800,800)
    current.amount=Number(q('strength').value)
    current.tinted=tint(current.amount)
    if(current.valid)draw(ctx,current,sim?current.tinted:source)
    q('look').textContent=current.valid?(sim?'模拟示意':'原片示意'):'镜头无法覆盖目标画幅'
    q('amount').textContent=current.amount+'%'
    q('strength').disabled=!sim
  }
  function compare(){
    const shot=frames[selected],ctx=q('compare').getContext('2d'),pos=Number(q('position').value)
    q('percent').textContent=pos+'%'
    const x=8*pos
    ctx.clearRect(0,0,800,800)
    ctx.save();ctx.beginPath();ctx.rect(0,0,x,800);ctx.clip()
    draw(ctx,shot,pair?shot.tinted:source);ctx.restore()
    ctx.save();ctx.beginPath();ctx.rect(x,0,800-x,800);ctx.clip()
    draw(ctx,shot,pair?shot.scan||example:shot.tinted,!!(pair&&shot.scan));ctx.restore()
    ctx.fillStyle='#fff9eb';ctx.fillRect(x-1,0,2,800)
    ctx.beginPath();ctx.arc(x,400,15,0,Math.PI*2);ctx.fill()
    q('left').textContent=pair?'胶片模拟':'手机原片'
    q('right').textContent=pair?(shot.scan?'已导入扫描':'扫描示意'):'胶片模拟'
  }
  function record(){
    const shot=frames[selected]
    q('meta3').textContent='第 '+(selected+8)+' 张'
    q('next').textContent='下一张 · '+(frames.length+8)
    q('record').innerHTML='<div class="row"><b>Portra 400</b><span>'+shot.format+'　'+shot.f+' mm</span></div><div class="row muted"><span>f/5.6　1/125　EI 400</span><span>手机 '+shot.mm+' mm</span></div>'
    const strip=q('frames');strip.replaceChildren()
    frames.forEach((s,i)=>{
      const b=document.createElement('button');b.textContent='#'+String(i+8).padStart(2,'0')
      b.className=selected===i?'active':''
      b.onclick=()=>{selected=i;record()};strip.append(b)
    })
    q('import').textContent=shot.scan?'替换本张扫描图':'导入本张扫描图'
    compare()
  }
  function tabs(id,fn){
    const children=[...q(id).children]
    children.forEach((b,i)=>b.onclick=()=>{
      children.forEach(t=>t.classList.toggle('active',t===b));fn(i)
    })
  }
  tabs('looks',i=>{sim=!!i;proof()})
  tabs('pairs',i=>{pair=i;compare()})
  q('position').oninput=compare
  const split=q('split')
  function slide(e){
    const r=split.getBoundingClientRect()
    q('position').value=(e.clientX-r.left)*100/r.width;compare()
  }
  split.onpointerdown=e=>{split.setPointerCapture(e.pointerId);slide(e)}
  split.onpointermove=e=>{if(split.hasPointerCapture(e.pointerId))slide(e)}
  q('continue').onclick=()=>{q('proof').scrollIntoView({block:'center'});q('looks').children[sim?1:0].focus({preventScroll:true})}
  q('device').onchange=()=>{manual=0;optics()}
  q('rotate').onclick=()=>{vertical=!vertical;optics()}
  q('gate').onchange=q('lens').onchange=optics
  q('strength').oninput=proof
  q('capture').onclick=()=>{
    if(!current.valid)return
    frames.push({...current});selected=frames.length-1;record()
    q('frames').scrollLeft=q('frames').scrollWidth
    if(innerWidth<981)split.scrollIntoView({block:'center'})
  }
  q('import').onclick=()=>q('file').click()
  q('file').onchange=async e=>{
    const file=e.target.files[0],shot=frames[selected]
    if(!file)return
    try{
      const image=await createImageBitmap(file)
      shot.scan?.close();shot.scan=image
      q('pairs').children[1].click();record()
    }catch{alert('无法读取图片，请选择 JPEG 或 PNG。')}
    e.target.value=''
  }
  optics();frames.push({...current});record()
}
