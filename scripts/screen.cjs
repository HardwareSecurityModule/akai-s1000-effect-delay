// 5x7 column glyphs, packed into 8-pixel LCD cells.
const fs = require('node:fs')
const alphabet='0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-+ %/>.'
const glyphs=('3e5149453e 00427f4000 4261514946 2141454b31 1814127f10 2745454539 3c4a494930 0171090503 3649494936 064949291e '+
'7e1111117e 7f49494936 3e41414122 7f4141221c 7f49494941 7f09090901 3e4149497a 7f0808087f 00417f4100 2040413f01 7f08142241 7f40404040 7f020c027f 7f0408107f 3e4141413e 7f09090906 3e4151215e 7f09192946 4649494931 01017f0101 3f4040403f 1f2040201f 3f4038403f 6314081463 0304780403 6151494543 0808080808 08083e0808 0000000000 2313086462 2010080402 0041221408 0060600000').split(' ')
function tile(c) {
 const cols=Buffer.from(glyphs[alphabet.indexOf(c)],'hex')
 return Buffer.from(Array.from({length:8},(_,y)=>cols.reduce((n,v,x)=>n|(((v>>y)&1)<<(x+1)),0)))
}
const image=Buffer.alloc(1920)
function text(x,y,s) {
 for(const c of s) {
  tile(c).forEach((b,j)=>image[(y+j)*30+x]=b)
  x++
 }
}
const names=['MIX','TYPE','TIME','SYNC','FDBK','RATIO','WIDTH','FILTER','WARBLE','INPUT']
names.forEach((n,i)=>text(1+15*(i%2),9+9*Math.floor(i/2),n))
text(0,56,'1   2   3   4   PRE NXT -   +')
module.exports=(dir,version)=>{
 if(version==='0.17'||version==='0.18'||version==='0.19'||version==='0.20'||version==='0.21'||version==='0.22'||version==='0.23'){
  // Seven rows of text expanded once at boot into the operating framebuffer.
  const labels=['MIX','TYPE','GATE','TIM','SYNC','DEP','FDBK','RATI','RATE','WDTH','FILT','SHP','WARB',version==='0.23'?'QUAL':'IN','']
  const rows=['DLY '+version+'  IN'.padEnd(22)]
  for(let i=0;i<15;i+=3)rows.push(labels.slice(i,i+3).map(x=>(' '+x).padEnd(10)).join(''))
  rows.push('1   2   3   4   PRE NXT -   +')
  fs.writeFileSync(dir+'/labels.bin',rows.map(r=>r.padEnd(30)).join(''),'ascii')
 }
 image.fill(0,0,240)
 text(0,0,version.length>3?'DLY '+version+'  IN':'DELAY '+version+' IN')
 for(let i=0;i<240;i++)image[i]^=255
 fs.writeFileSync(dir+'/screen.bin',image)
 fs.writeFileSync(dir+'/tiles.bin',Buffer.concat(Array.from({length:96},(_,i)=>{
  const c=String.fromCharCode(i+32)
  return tile(alphabet.includes(c)?c:' ')
 })))
}
