// Offline 0.21 through 0.23 soak. Only the disposable copy is visible to MAME.
const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const [file, length='600', mode='load'] = process.argv.slice(2)
const seconds = Number(length)
assert(file && Number.isSafeInteger(seconds) && seconds >= 30 && seconds <= 3600 &&
  ['load','zero','recover','rollover'].includes(mode),
  'node tests/burn-in.cjs image.hds [30..3600] [load|zero|recover|rollover]')
const root = path.resolve(__dirname,'..')
const build = path.join(root,'build')
fs.mkdirSync(build,{recursive:true})
const image = fs.readFileSync(file)
// Locate the tested engine even on disks with a different filesystem layout.
const hash = b => createHash('sha256').update(b).digest('hex')
const engine = image.indexOf(Buffer.from([0xeb,0x4a,0,0,0,0,250,0,3,0,25,0,100,0]))
const fingerprint = hash(image.subarray(engine,engine+7616))
const quality = fingerprint === 'a12538236d69e74d0e3277c84cf1edae693ff2c346d181d195c23e0cfeee0855'
const vintage = fingerprint === 'bdf8b06ad6beeaa3b42bd62fd984ccdc5f7cd006e687025d7d07cadfd782fdc8'
assert(!vintage || seconds>=50,'Allow at least 50 seconds for the 11 kHz wet ring')
assert(engine >= 0 && (quality || vintage || fingerprint ===
  '80e6c3d5360f278428b065b31efe0b52aa0641017d818de38f134c0bfebf25d9'),
  'Unknown engine or layout. Revalidate RAM probes for this build.')
const dir = fs.mkdtempSync(path.join(build,'run-burn-'))
console.log(dir,mode,seconds)
const disk = path.join(dir,'test.hd')
// 1 ms ticks. Whole note at internal tempo forces sample RAM returns.
const track = [0,255,81,3,7,161,32]
let count = 0
function cc(dt,id,value) {
  track.push(dt,176,id,value)
  count++
}
cc(100,14,127)
cc(20,19,127)
cc(20,15,mode==='zero'?0:127)
if(quality && mode==='recover')cc(20,24,42)
if(mode==='load'||mode==='rollover'){
  for(let i=0;i<(seconds-5)*100;i++){
    if(quality && i%100===50)cc(10,24,(1+Math.floor(i/100))%4*42)
    else cc(10,i%100===0?15:74,i%100===0?(i%200===0?127:100):(i*7)%128)
  }
}
track.push(0,255,47,0)
const header = Buffer.from('4d546864000000060000000101f44d54726b00000000','hex')
header.writeUInt32BE(track.length,18)
fs.writeFileSync(path.join(dir,'cc.mid'),Buffer.concat([header,Buffer.from(track)]))
fs.writeFileSync(path.join(dir,'config.txt'),[seconds,mode,count,vintage?2:1,quality?1:0].join(' '))
fs.writeFileSync(disk,image,{flag:'wx'})
try {
  const r = spawnSync(path.join(root,'mame/mame.exe'),['s1000','-ramsize','2M',
    '-scsi:5','harddisk','-hard2','test.hd','-min','cc.mid','-bios','v440',
    '-rompath',path.join(root,'mame/roms'),'-video','none','-sound','auto',
    '-volume','-32','-nothrottle','-skip_gameinfo','-autoboot_script',
    path.join(__dirname,'burn-in.lua'),'-seconds_to_run',String(seconds+13)],
    {cwd:dir,windowsHide:true,encoding:'utf8',timeout:120000+seconds*1000})
  const log = r.stdout+r.stderr
  fs.writeFileSync(path.join(dir,'trace.log'),hash(image)+'\n'+log)
  console.log(log.split(/\r?\n/).filter(l=>/^(CHECK|RESULT|FAIL)/.test(l)).slice(-5).join('\n'))
  if(r.error)throw r.error
  assert.equal(r.status,0,log.slice(-1200))
  assert(!/LUA ERROR|^FAIL\b|error running/im.test(log) && /^RESULT PASS /m.test(log),log.slice(-1200))
} finally {
  fs.unlinkSync(disk)
}
