// Fixed viewpoint, rectilinear projection. Dimensions are typical image gates in mm.
function showFinder(source, board) {
  const formats = [['135',36,24],['645',56,41.5],['6×6',56,56],['6×7',70,56],['4×5',120,96]]
  const lenses = [24,28,35,40,50,65,75,80,85,90,105,135,150,180,210]
  const sceneWidth = 5.7
  const sceneHeight = sceneWidth * source.height/source.width
  const angle = span => Math.round(360 / Math.PI * Math.atan(span / 2))
  const options = (values,current) => values.map((value,i) =>
    '<option value="'+i+'" '+(current===i?'selected':'')+'>'+value+'</option>').join('')
  const icon = path => '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="'+path+'"/></svg>'
  ;[[0,35],[0,85],[2,80]].forEach(([format,focal],index)=>{
    let portrait=false,full=false,x=.175,y=.415
    const section=document.createElement('section')
    board.append(section)
    section.innerHTML=`
      <div class="tag">0${index+1}<b>${['环境','局部','方幅'][index]}</b>FRAME STUDY</div>
      <div class="phone study">
        <div class="row status"><span>9:41</span><span>▴ ▴ ▴　▰</span></div>
        <div class="row top"><span class="film">取景预览</span><small class="gate"></small></div>
        <canvas class="view" width="800" height="856" aria-label="拖动画面调整构图"></canvas>
        <div class="row tools"><span class="degrees"></span><span class="equiv"></span></div>
        <div class="row inputs">
          <label>画幅<select aria-label="选择画幅">${options(formats.map(v=>v[0]),format)}</select></label>
          <label>镜头焦距<select aria-label="选择实际焦距">${options(lenses.map(v=>v+' mm'),lenses.indexOf(focal))}</select></label>
        </div>
        <div class="row lensrail"></div>
        <div class="row actions">
          <button class="rotate">${icon('M4 10V4h6 M4 4l5 5 M20 14v6h-6 M20 20l-5-5 M14 4h6v6 M4 14v6h6')}横竖</button>
          <button class="switch"></button>
          <button class="center">${icon('M12 2v5 M12 17v5 M2 12h5 M17 12h5 M5 12a7 7 0 1 0 14 0a7 7 0 1 0-14 0')}居中</button>
        </div><div class="home"></div>
      </div>`
    const q=s=>section.querySelector(s), canvas=q('canvas'), ctx=canvas.getContext('2d')
    const [film,lens]=section.querySelectorAll('select')
    let vw,vh,scale
    function paintView(){
      let [,w,h]=formats[format]
      if(portrait) [w,h]=[h,w]
      const a=w/focal,b=h/focal
      // Retain a common surrounding field unless a wider gate requires zooming out.
      const field=full?Math.max(a,b*800/856):Math.max(1.24,a*1.14,b*800/856*1.14)
      vw=field/sceneWidth
      vh=field*856/800/sceneHeight
      x=Math.max(vw/2,Math.min(1-vw/2,x))
      y=Math.max(vh/2,Math.min(1-vh/2,y))
      scale=800/field
      const W=a*scale,H=b*scale,L=(800-W)/2,T=(856-H)/2
      ctx.drawImage(source,(x-vw/2)*800,(y-vh/2)*856,vw*800,vh*856,0,0,800,856)
      ctx.fillStyle=full?'#101211':'rgba(9,15,14,.62)'
      ctx.beginPath();ctx.rect(0,0,800,856);ctx.rect(L,T,W,H);ctx.fill('evenodd')
      if(!full){
        ctx.strokeStyle='#fff9e6';ctx.lineWidth=2;ctx.strokeRect(L,T,W,H)
        ctx.lineWidth=5
        for(const i of [0,1]) for(const j of [0,1]){
          const X=L+i*W,Y=T+j*H
          ctx.beginPath();ctx.moveTo(X+(1-2*i)*20,Y);ctx.lineTo(X,Y);ctx.lineTo(X,Y+(1-2*j)*20);ctx.stroke()
        }
      }
      q('.gate').textContent=w+' × '+h+' mm'
      q('.degrees').textContent='水平 '+angle(a)+'°　垂直 '+angle(b)+'°'
      q('.equiv').textContent='等效 135 · '+Math.round(focal*Math.hypot(36,24)/Math.hypot(w,h))+' mm'
    }
    function refresh(){
      lens.selectedIndex=lenses.indexOf(focal)
      q('.rotate').disabled=format===2
      q('.switch').textContent=full?'返回框线':'查看成片'
      const rail=q('.lensrail')
      rail.replaceChildren()
      for(let d=-2;d<=2;d++){
        const value=lenses[lens.selectedIndex+d],button=document.createElement('button')
        button.textContent=value||''
        button.disabled=!value
        if(!d) button.className='active'
        button.onclick=()=>{focal=value;refresh()}
        rail.append(button)
      }
      paintView()
    }
    film.onchange=()=>{format=film.selectedIndex;refresh()}
    lens.onchange=()=>{focal=lenses[lens.selectedIndex];refresh()}
    q('.rotate').onclick=()=>{portrait=!portrait;refresh()}
    q('.switch').onclick=()=>{full=!full;refresh()}
    q('.center').onclick=()=>{x=.175;y=.415;paintView()}
    canvas.onpointerdown=e=>{canvas.setPointerCapture(e.pointerId)}
    canvas.onpointermove=e=>{
      if(!canvas.hasPointerCapture(e.pointerId))return
      x-=e.movementX*vw/canvas.clientWidth
      y-=e.movementY*vh/canvas.clientHeight
      paintView()
    }
    refresh()
  })
}
