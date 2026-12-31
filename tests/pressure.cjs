const fs=require('node:fs'), path=require('node:path'), crypto=require('node:crypto')
const {spawnSync}=require('node:child_process')
const root=path.resolve(__dirname,'..')
const build=path.join(root,'build')
fs.mkdirSync(build,{recursive:true})
const scenario=process.argv[2]||'single'
const seconds=Number(process.argv[3]||60)
const rate=Number(process.argv[4]||200)
const dir=fs.mkdtempSync(path.join(build,'run-pressure-'))
console.log(dir,scenario)
if(!process.argv[5])throw Error('Usage: node tests/pressure.cjs scenario seconds rate image.hds')
const image=fs.readFileSync(process.argv[5])
const hash=crypto.createHash('sha256').update(image).digest('hex')
fs.writeFileSync(dir+'/test.hd',image)
fs.writeFileSync(dir+'/case.txt',scenario)
const track=[0,255,81,3,7,161,32]
function cc(dt,k,v){
 if(dt>=128) track.push(128+(dt>>7))
 track.push(dt&127,176,k,v)
}
cc(500,13,scenario==='quad'?127:0)
cc(100,15,0)
cc(100,91,64)
if(['load','sweep','busy'].includes(scenario)){
 for(let i=0;i<rate*(seconds-21);i++){
  const k=scenario==='sweep'?12:(i%16===0?15:74)
  cc(Math.round(1000/rate),k,k===15?115:(i*7)%128)
 }
 cc(100,15,0)
}
if(scenario==='switch-clock'){
 track.length=7
 cc(1000,91,0)
 for(const [k,v] of [[20,80],[21,64],[23,64]])cc(5,k,v)
 for(let i=0;i<480;i++)track.push(25,247,1,248)
}
if(scenario==='uart'){
 track.length=7
 cc(1000,91,0)
 for(const [k,v] of [[20,80],[21,64],[23,64],[14,127],[22,95]])cc(5,k,v)
 // SMF escape events carry raw real-time bytes through MIDI IN.
 // First the dry gate, then stock Quad at half a cycle between taps.
 for(let i=0;i<768;i++){
  if(i===192)cc(0,91,127)
  if(i===384){cc(0,13,0);cc(0,15,0)}
  if(i===576){cc(0,13,127);cc(0,15,38);cc(0,19,95)}
  track.push(i%3===2?20:21,247,1,248)
 }
}
track.push(0,255,47,0)
const n=track.length
fs.writeFileSync(dir+'/cc.mid',Buffer.from([77,84,104,100,0,0,0,6,0,0,0,1,1,244,77,84,114,107,n>>>24,n>>>16,n>>8,n,...track]))
const tone=/^tone(\d\d?|100)$/.test(scenario)
const tail=/^tail(95|100)$/.test(scenario)
const offline=tone||tail||['whole-panel','whole','whole60','lfo-clock','boot-load','gate-load','gate-walk','gate','late','controls','fine','unity','stall','panel','headroom','margin','idle','rapid','feedback','stereo','filter','filter-stereo','precision'].includes(scenario)
const audio=tail||['switch-clock','uart','whole','whole60','unity','single','quad','stall','feedback','stereo','filter','filter-stereo'].includes(scenario)
const res=spawnSync(path.join(root,'mame/mame.exe'),['s1000','-ramsize','2M','-scsi:5','harddisk','-hard2','test.hd',...(offline?[]:['-min','cc.mid']),'-bios','v440','-rompath',path.join(root,'mame/roms'),'-video','none','-sound','auto','-volume','-32','-nothrottle','-skip_gameinfo','-autoboot_script',path.join(__dirname,'pressure.lua'),...(audio?['-wavwrite','output.wav']:[]),'-seconds_to_run',String(seconds)],{cwd:dir,encoding:'utf8',windowsHide:true,timeout:300000})
const log=res.stdout+res.stderr
if(scenario==='precision'||scenario==='fine'){
 const assert=require('node:assert/strict')
 const samples=log.split(/\r?\n/).filter(l=>l.startsWith(scenario==='fine'?'FINE':'TIME')).map(l=>l.split(/\s+/).slice(1).map(Number))
 let prev,changed,lag=0
 const values=[]
 for(const [t,value,display] of samples){
  if(value!==prev){values.push(value);changed=t;prev=value}
  if(display===value) lag=Math.max(lag,t-changed)
 }
 if(scenario==='fine'){
  assert.deepEqual(values,[25,26,27,32,57,56,55])
  assert.deepEqual(samples.at(-1).slice(1),[55,55,14])
 }else if(image.readUInt16LE(0x801c)>=0x457){
  assert.deepEqual(values,[250,251,252,253,258,263,264,289,314,313,312,313,314,315,316,317])
  assert.match(log,/^FINAL\s+317\s+317\s+6989\s+\d+\s+4/m)
 }
 console.log(scenario,'values',values.join(','),'max observed LCD lag for completed edits (ms)',Math.round(lag*1000))
}
fs.writeFileSync(dir+'/trace.log',hash+'\n'+log)
if(res.error||res.status||/LUA ERROR/i.test(log))throw Error(res.error||log.slice(-800))
if(scenario==='lfo-clock'){
 const assert=require('node:assert/strict')
 assert.match(log,/CLOCK PASS/)
 const osc=log.split(/\r?\n/).filter(l=>l.startsWith('OSC')).map(l=>l.trim().split(/\s+/).slice(1).map(Number))
 if(['0.21','0.22','0.23'].some(v=>image.includes(Buffer.from('DLY '+v)))){
  for(let group=1;group<=9;group++){
   const data=osc.filter(r=>r[0]===group && r[1]>12.25+3*(group-1)+1.3)
   assert(data.length>120)
   // Confirm continuous movement between clocks and correct audio-phase
   // velocity once MIDI tempo has settled. Exclude the cycle anchor.
   let checks=0
   for(let i=1;i<data.length;i++){
    const [,t,phase,tick,n,q]=data[i], before=data[i-1]
    if(tick%n===0 || before[3]%n===0 || tick!==before[3])continue
    const delta=(phase-before[2]+65536)%65536
    const expected=65536*(t-before[1])*22050*24/(q*n)
    assert(delta>0 && Math.abs(delta-expected)<expected*0.45,'audio step '+group)
    checks++
   }
   assert(checks>12,'clock samples '+group)
  }
  console.log('PASS audio advance between clocks for all divisions')
 }
}
if(scenario==='boot-load'){
 const assert=require('node:assert/strict')
 assert.match(log,/INJECTED/)
 const rows=log.split(/\r?\n/).filter(l=>l.startsWith('BOOTMETER')).map(l=>l.trim().split(/\s+/).slice(1).map(Number))
 assert(rows.length>160)
 for(let j=10;j<rows.length;j++){
  assert(Math.abs(rows[j][1]-rows[j-8][1]-22050)<300 && rows[j][2]<1536)
  assert(new Set(rows.slice(j-8,j+1).map(r=>r[3])).size>1,'boot meter stalled at '+rows[j][0])
 }
 console.log('PASS loaded boot, moving meter and capture across wraps')
}
if(['whole-panel','gate-walk','gate-load'].includes(scenario)){
 const assert=require('node:assert/strict')
 const entries=k=>log.split(/\r?\n/).filter(l=>l.startsWith(k)).map(l=>l.trim().split(/\s+/).slice(1).map(Number))
 const a=entries('ARROW'), rows=entries('WALK')
 console.log('arrows',a.length,'max ms',Math.round(Math.max(...a.map(r=>r[1]))*1000),'peak',rows.at(-1)?.[2])
 assert(rows.length>=140 && rows.length===a.length)
 for(let j=5;j<rows.length;j++){
  assert(Math.abs(rows[j][1]-rows[j-5][1]-22050)<300 && rows[j][2]<1536)
  assert(new Set(rows.slice(j-5,j+1).map(r=>r[3])).size>1,'meter stalled')
 }
 console.log('PASS',rows.length,'steps, max arrow ms',Math.round(Math.max(...a.map(r=>r[1]))*1000))
}
if(scenario==='gate'){
 const assert=require('node:assert/strict')
 assert.match(log,/GATE PASS/)
 assert.match(log,/BYPASS PASS/)
 if(image.readUInt16LE(0x801c)===0x462)assert.match(log,/RIGHT PRIMED/)
 const a=log.split(/\r?\n/).filter(l=>l.startsWith('LFO')).map(l=>l.trim().split(/\s+/).slice(1).map(Number))
 for(const shape of [0,1,2]){
  const rows=a.filter(r=>r[1]===shape)
  const levels=new Set(rows.map(r=>r[2])).size
  const edges=rows.filter((r,i)=>i&&rows[i-1][3]!==r[3]).length
  assert(rows.length>=315 && rows.every(r=>r[5]<1536),'audio guard')
  assert(rows.some(r=>r[3]===0)&&rows.some(r=>r[3]===1024),'no chops')
  assert(shape===0?levels>=24:shape===1?levels===2:levels>=5&&levels<=15,'LFO shape')
  if(shape!==2)assert(Math.abs(edges-16)<=1,'2 Hz rate')
  for(let j=80;j<rows.length;j++)assert(Math.abs(rows[j][6]-rows[j-80][6]-22050)<300,'capture rate')
  console.log(['SINE','SQUARE','RANDOM'][shape],levels,'thresholds',edges,'changes')
 }
 console.log('PASS gate, raw threshold, input routing, tail, LFO and bypass')
}
if(scenario==='controls'||scenario==='late'){
 const assert=require('node:assert/strict')
 const meter=log.split(/\r?\n/).filter(s=>s.startsWith('METER')).map(s=>Number(s.split(/\s+/)[3]))
 assert(meter.includes(129)&&meter.includes(255),'meter did not move')
 if(scenario==='late'){
  const edits=log.split(/\r?\n/).filter(s=>s.startsWith('EDIT')).map(s=>s.split(/\s+/).slice(1).map(Number))
  for(let j=4;j<edits.length;j++){
   assert(Math.abs(edits[j][8]-edits[j-4][8]-22050)<300,'capture lost time')
   assert(edits[j][7]<1536,'DMA guard exceeded')
  }
 }
 if(scenario==='late'&&image.readUInt16LE(0x801c)===0x45e){
  assert.match(log,/BLOCKED EDIT CONFIRMED/)
  console.log('0.15 blocked edit reproduced with active meter under injected delay')
 }else{
  assert.match(log,/CONTROLS PASS/)
  console.log('PASS moving meter, cursor, dry gain, data wheel, F4, LCD arrows and digits')
 }
}
if(tone){
 const assert=require('node:assert/strict')
 const rows=log.split(/\r?\n/).filter(l=>l.startsWith('TONE')).map(l=>l.split(/\s+/).slice(1).map(Number))
 console.table(rows)
 assert.equal(rows.length,6)
 for(const [i,lo,hi,peak] of rows){
  assert(peak<1536,'late capture')
  if(i===1||scenario==='tone0')assert(Math.abs(lo-12000)<2&&Math.abs(hi-12000)<2,'direct or bypass changed')
  else if(i<=3)assert(hi/lo<rows[i-2][2]/rows[i-2][1],'treble did not drop')
 }
}
let rows=log.split(/\r?\n/).filter(l=>l.startsWith('S ')).map(l=>l.split(' ').slice(1).map(Number))
console.log('t frames delta cc buttons peak fb gain sel dirty queue gap0 gap2')
for(let r of rows.filter(r=>r[0]%5===0||r[0]===seconds-1||r[0]===15))console.log(r.join(' '))
if(audio){
 const b=fs.readFileSync(dir+'/output.wav'), start=b.indexOf('data',36)+8
 if(tail){
  const assert=require('node:assert/strict')
  const rows=log.split(/\r?\n/).filter(l=>l.startsWith('TAIL')).map(l=>l.split(/\s+/).slice(1).map(Number))
  assert(rows.at(-1)[1]>3*262144)
  for(let i=1;i<rows.length;i++)assert(Math.abs(rows[i][1]-rows[i-1][1]-22050)<300&&rows[i][2]<1536)
  let peak=0,step=0,at=0
  for(let i=16*48000;i<(seconds-1)*48000;i++)for(const ch of [16,18]){
   const off=start+i*24+ch,x=b.readInt16LE(off),delta=Math.abs(x-b.readInt16LE(off-24))
   peak=Math.max(peak,Math.abs(x))
   if(delta>step){step=delta;at=i/48000}
  }
  console.log(scenario,{peak,step,at})
  assert(peak>50&&step<peak/4,'abrupt output step')
 }
 const hits=[]
 for(let i=12*48000;i<seconds*48000;i++){
  const a=start+24*i+16
  if(Math.max(Math.abs(b.readInt16LE(a)),Math.abs(b.readInt16LE(a+2)))>55 && (!hits.length||i-hits.at(-1)>2400))hits.push(i)
 }
 console.log('hits',hits.length,hits.slice(0,25).map(i=>(i/48000).toFixed(4)).join(' '))
 if(scenario==='switch-clock'){
  const assert=require('node:assert/strict')
  assert.match(log,/SWITCH PASS/)
  for(const [name,startSec,period] of [['FREE',11.6,0.50],['CLK',15,0.60],['holdover',24,0.60],['FREE again',28,0.50]]){
   const rising=[]
   let prev=true
   for(let j=0;j<560;j++){
    let open=false
    for(let i=48000*startSec+j*240;i<48000*startSec+(j+1)*240;i++){
     if(Math.abs(b.readInt16LE(start+24*i+16))>10)open=true
    }
    if(open&&!prev)rising.push(j/200)
    prev=open
   }
   console.log(name,rising)
   assert(rising.length>=4 && rising.slice(1).every((t,i)=>Math.abs(t-rising[i]-period)<0.04),name)
  }
 }
 if(scenario==='uart'){
  const assert=require('node:assert/strict')
  if(['0.21','0.22','0.23'].some(v=>image.includes(Buffer.from('DLY '+v)))){
   const strip=log.split(/\r?\n/).filter(l=>l.startsWith('STRIP')).map(l=>l.trim().split(/\s+/).slice(1).map(Number))
   assert(strip.length>150 && strip.every(r=>r[1]===129))
   assert(new Set(strip.map(r=>r[2])).size===2,'gate indicator')
  }
  assert.match(log,/UART\s+28.0\s+\d+\s+768\s+1/)
  for(const [name,t] of [['dry',12],['quad',16.5],['single',20.5],['matched quad',24.5]]){
   let muted=0,open=0
   for(let j=0;j<200;j++){
    let peak=0
    for(let i=48000*t+j*480;i<48000*t+(j+1)*480;i++){
     const p=start+24*i+16
     peak=Math.max(peak,Math.abs(b.readInt16LE(p)),Math.abs(b.readInt16LE(p+2)))
    }
    if(peak<4)muted++
    if(peak>12)open++
   }
   console.log(name,{muted,open})
   if(name==='quad')assert(muted<10 && open>175)
   else assert(muted>=75 && open>=75)
  }
 }
 if(scenario==='whole'||scenario==='whole60'){
  const assert=require('node:assert/strict')
  const period=scenario==='whole'?2:4
  const expected=Array.from({length:Math.floor((seconds-14.1)/period)},(_,i)=>14.017+(i+1)*period)
  assert.equal(hits.length,expected.length)
  hits.forEach((v,i)=>assert(Math.abs(v/48000-expected[i])<0.09,'feedback time'))
  console.log('PASS whole-note feedback through ring wrap')
 }
 if(scenario==='unity'){
  const assert=require('node:assert/strict')
  assert.match(log,/UNITY READY/)
  assert.match(log,/UNITY RELEASED/)
  assert(seconds>=37)
  assert(hits[0]/48000>16.24 && hits.at(-1)/48000<35)
  for(let t=16.25;t<31;t+=0.125){
   if(t<18.375 && t*4%1)continue
   assert(hits.some(i=>Math.abs(i/48000-t)<0.035),'missing echo at '+t)
  }
  console.log('PASS unity from silence, second input, ring wrap and release')
 }
}
const revision=image.readUInt16LE(0x801c)
if(['filter','filter-stereo'].includes(scenario)&&revision>=0x45a){
 const assert=require('node:assert/strict')
 const rows=log.split(/\r?\n/).filter(l=>l.startsWith('FILTER')).map(l=>l.split(/\s+/).slice(1).map(Number))
 const top=rows.find(r=>r[0]===21)
 assert(top[3]>=96&&top[3]<=100)
 for(const [t,amount] of [[revision===0x45b?21:20,top[3]],[24,0],[27,0]]){
  const r=rows.find(x=>x[0]===t)
  assert.deepEqual(r.slice(1,9),[14,60,amount,amount,32767,32767,32767,32767])
  assert.equal(r[12],Number(scenario==='filter-stereo'))
 }
 for(let i=4;i<rows.length;i++){
  assert(rows[i][10]<1536,'DMA guard')
  assert(Math.abs(rows[i][11]-rows[i-4][11]-22050)<300,'capture rate')
 }
 console.log('PASS',scenario,'LCD, full-open tap cutoffs and capture timing')
}
if(['feedback','stereo'].includes(scenario)){
 const assert=require('node:assert/strict')
 const readings=log.split(/\r?\n/).filter(l=>l.startsWith('FDBK')).map(l=>l.split(/\s+/).slice(1).map(Number))
 // Compare the digits written to the LCD, not just the parameter in RAM.
 const initial=image.readUInt16LE(0x1f180+60)
 for(const [second,selected,value] of [[14,8,initial],[17,8,initial+60],[20,10,initial+60],[21,8,initial+60],[24,8,initial]]){
  const row=readings.find(r=>r[0]===second)
  assert.ok(row,'missing sample at '+second)
  assert.deepEqual(row.slice(1,5),[selected,value,Math.floor(value*32768/100),value],'wheel, gain or LCD mismatch at '+second)
 }
 console.log('PASS',scenario,'feedback',initial,'->',initial+60,'->',initial,'and cursor navigation')
}
