function paint(c,study=false,sun=[545,226,41]){
let g=c.getContext('2d'),seed=347,r=()=>((seed=seed*16807%2147483647)/2147483647),grad=g.createLinearGradient(0,0,0,856)
;['#8d9d9c','#e4d8c0','#f4e3bf','#a6b0a7','#586c68'].forEach((v,i)=>grad.addColorStop(i/4,v));g.fillStyle=grad;g.fillRect(0,0,800,856)
function disk(x,y,a,col){g.fillStyle=col;g.beginPath();g.arc(x,y,a,0,7);g.fill()}
if(study)disk(153,342,8,"#ffebc4");else disk(...sun,'#fff5d5')
for(let j=0;j<5;j++){
let y0=328+j*69
g.fillStyle=['#a8aca0','#899895','#687f7c','#485f5b','#2d4643'][j];g.beginPath();g.moveTo(0,856)
for(let x=0;x<=800;x+=2){let y=y0+64*Math.sin(x/210+j*2)+21*Math.sin(x/70+j)+8*Math.sin(x/29)+r()*5;g.lineTo(x,y);if(j>1){let h=r()*j*j;g.lineTo(x+1,y-h);g.lineTo(x+2,y)}}g.lineTo(800,856);g.fill()
let m=g.createLinearGradient(0,y0-30,0,y0+140);m.addColorStop(0,'#e1ddc900');m.addColorStop(1,'#e1ddc9aa');g.fillStyle=m;g.fillRect(0,y0-30,800,900)}
function pine(x,y,h){g.fillStyle='#192e2a';g.fillRect(x-h*.008,y-h,h*.016,h);for(let i=0;i<130;i++){let t=r(),a=x+(r()-.5)*t*h*.39,b=y-h+t*h*.95;g.beginPath();g.moveTo(x,b-12);g.lineTo(a,b+9);g.lineTo(x,b+3);g.fill();for(let j=0;j<14;j++){let q=r();disk(x+(a-x)*q,b+q*12-r()*10,r()*h*.016,'#192e2a')}}}
for(let x=0;x<850;x+=8)pine(x,885,55+r()*105+Math.pow(Math.abs(x-500)/500,3)*245)
pine(112,875,478);pine(202,870,341);pine(730,900,307)
let d=g.getImageData(0,0,800,856);for(let i=0;i<d.data.length;i+=4){let n=(r()+r()-1)*(study?8:26);for(let j=0;j<3;j++)d.data[i+j]+=n}g.putImageData(d,0,0)}
