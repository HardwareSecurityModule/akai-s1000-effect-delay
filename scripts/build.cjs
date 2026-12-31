const fs=require('node:fs')
const path=require('node:path')
const {spawnSync}=require('node:child_process')
const root=path.resolve(__dirname,'..')
const build=path.join(root,'build')
fs.mkdirSync(build,{recursive:true})
const src=path.join(root,'src')
const dir=fs.mkdtempSync(path.join(build,'run-'))
console.log(dir)
function run(exe,args) {
 const r=spawnSync(exe,args,{cwd:dir,encoding:'utf8',timeout:120000,windowsHide:true})
 if(r.error)throw r.error
 if(r.status)throw Error(r.stderr+r.stdout)
 return r.stdout+r.stderr
}
const trial=!process.argv.includes('--legacy-02')
const burst=trial && process.argv.includes('--legacy-03')
const incremental=trial&&!burst&&!process.argv.includes('--legacy-04')
const newDefaults=incremental&&!process.argv.includes('--legacy-05')
const reload=newDefaults&&!process.argv.includes('--legacy-06')
const precise=reload&&process.argv.includes('--lab-08')&&!process.argv.includes('--legacy-07')
if(precise)console.warn('MAME only. 0.8 failed cold boot on hardware with LCD corruption and crackling.')
const accelerated=reload&&!process.argv.includes("--legacy-07")
const liveUnity=accelerated&&!precise&&!process.argv.includes('--legacy-09')
const loopFilter=liveUnity&&!process.argv.includes('--legacy-010')
const fine=loopFilter&&!process.argv.includes('--legacy-011')
const responsive=fine&&!process.argv.includes('--legacy-012')
const bootPaint=responsive&&!process.argv.includes('--lab-013')
const panelFix=bootPaint&&!process.argv.includes('--lab-014')
const retry=panelFix&&!process.argv.includes('--lab-015')
const gate=retry&&!process.argv.includes('--legacy-016')
const quick=gate&&!process.argv.includes('--legacy-017')
const lean=quick&&!process.argv.includes('--legacy-018')
const syncLfo=lean&&!process.argv.includes('--legacy-019')
const audioLfo=syncLfo&&!process.argv.includes('--legacy-020')
const vintage=process.argv.includes('--vintage')
if(vintage&&!audioLfo)throw Error('Vintage requires the full 0.21 feature set')
const quality=process.argv.includes('--quality') || (audioLfo && !vintage && !process.argv.includes('--legacy-021'))
if(quality&&(!audioLfo||vintage))throw Error('Use --quality on its own')
const version=quality?'0.23':vintage?'0.22':audioLfo?'0.21':syncLfo?'0.20':lean?'0.19':quick?'0.18':gate?'0.17':retry?'0.16':panelFix?'0.15':bootPaint?'0.14':responsive?'0.13':fine?'0.12':loopFilter?'0.11':liveUnity?'0.10':accelerated&&!precise?"0.9":precise?'0.8':reload?'0.7':newDefaults?'0.6':!trial?'0.2':burst?'0.3':incremental?'0.5':'0.4'
const revision=quality?0x0465:vintage?0x0464:syncLfo?0x0463:lean?0x0462:quick?0x0461:gate?0x0460:retry?0x045f:panelFix?0x045e:bootPaint?0x045d:responsive?0x045c:fine?0x045b:loopFilter?0x045a:liveUnity?0x0459:accelerated&&!precise?0x0458:precise?0x0457:reload?0x0456:newDefaults?0x0455:!trial?0x0451:burst?0x0452:incremental?0x0454:0x0453
require('./screen.cjs')(dir,version)
if(gate){
 const db=Buffer.alloc(162)
 for(let i=0;i<=80;i++)db.writeUInt16LE(Math.ceil(32768*10**((i-80)/20)),2*i)
 fs.writeFileSync(path.join(dir,'db.bin'),db)
 fs.writeFileSync(path.join(dir,'sine.bin'),Buffer.from(Array.from({length:64},(_,i)=>Math.round(127*Math.sin(i*Math.PI/32)))))
}
if(fine){
 const curve=Buffer.alloc(50)
 for(let f=0;f<25;f++)curve.writeUInt16LE(Math.round(32768*2**(-f/25)),2*f)
 fs.writeFileSync(path.join(dir,'curve.bin'),curve)
}
run(process.env.NASM||'nasm',[...(quality?['-DQUALITY']:[]),...(vintage?['-DVINTAGE']:[]),...(audioLfo?['-DAUDIO_LFO']:[]),...(syncLfo?['-DSYNC_LFO','-DMONO_IN']:[]),...(lean?['-DLEAN']:[]),...(quick?['-DQUICK']:[]),...(gate?['-DGATE','-I'+src+'/']:[]),...(retry?['-DEDIT_RETRY']:[]),...(bootPaint?['-DBOOT_PAINT']:[]),...(panelFix?['-DPANEL_FIX']:responsive?['-DRESPONSIVE']:[]),...(loopFilter?['-DLOOP_FILTER']:[]),...(fine?['-DLIVE_UNITY','-DFINE']:liveUnity?['-DLIVE_UNITY','-DWHITE_LABEL']:[]),...(accelerated?["-DACCEL_TIME"]:[]),...(precise?['-DPRECISE']:[]),...(reload?['-DDISK_RELOAD']:[]),...(newDefaults?[]:['-DLEGACY_DEFAULTS']),...(trial?['-DPRESSURE_TRIAL']:[]),...(trial&&!burst?['-DPACED_LCD']:[]),...(incremental?['-DELASTIC_LCD']:[]),'-f','bin',path.join(src,'engine.asm'),'-o','engine.bin'])

const {createHash}=require('node:crypto')
const image=fs.readFileSync(process.argv[2])
const blockSize = 0x2000
const rootDirectory = 0xca
const fatOffset = 0x70a
const stockVersion = 0x0428
const stockOsHash = 'b4bb4cb71066764a4d658c9ee87b54257d672ca74b00653ef01578b88faaafbc'

function findDiskOs(image) {
    if (image.length < 4 * blockSize || image.length % blockSize !== 0) {
        throw new Error('Expected a raw Akai hard disk image with 8 KiB filesystem blocks')
    }
    const partitionBlocks = image.readUInt16LE(0)
    if (partitionBlocks < 4 || partitionBlocks > 0x1e00 || partitionBlocks * blockSize > image.length) {
        throw new Error('Invalid first partition size')
    }
    for (let index = 0; index < 98; index++) {
        if (image.readUInt16LE(2 + 2 * index) !== ((index * 3333) & 0xffff)) {
            throw new Error('Missing Akai hard disk partition signature')
        }
    }

    const directoryBlock = image.readUInt16LE(rootDirectory + 14)
    if (image[rootDirectory + 12] !== 1 || directoryBlock < 3 || directoryBlock >= partitionBlocks) {
        throw new Error('Expected an S1000 volume in the first partition’s first volume slot')
    }
    const entries = []
    for (let index = 0; index < 126; index++) {
        const offset = directoryBlock * blockSize + 24 * index
        if (image[offset + 16] === 0x63) entries.push(offset)
    }
    if (entries.length !== 1) throw new Error('Expected exactly one OS file in the first volume')
    const [entry] = entries
    const size = image.readUIntLE(entry + 17, 3)
    if (image.readUInt16LE(entry + 22) !== stockVersion || size !== 0x18f40) {
        throw new Error('Expected the stock S1000 OS 4.40 disk file')
    }

    let block = image.readUInt16LE(entry + 20)
    const blocks = new Set()
    const firmware = Buffer.alloc(size)
    for (let offset = 0; offset < size; offset += blockSize) {
        if (block < 3 || block >= partitionBlocks || block === directoryBlock || blocks.has(block)) {
            throw new Error('Invalid OS file allocation chain')
        }
        blocks.add(block)
        const source = block * blockSize
        image.copy(firmware, offset, source, source + Math.min(size - offset, blockSize))
        block = image.readUInt16LE(fatOffset + 2 * block)
    }
    if (block !== 0xc000) throw new Error('Missing end marker in the OS file allocation chain')
    const hash = createHash('sha256').update(firmware).digest('hex')
    if (hash !== stockOsHash) throw new Error(`Unsupported S1000 disk OS SHA-256: ${hash}`)
    return { entry, blocks, firmware }
}

const os = findDiskOs(image)
const code=fs.readFileSync(path.join(dir,'engine.bin'))
if(code.length>0x18f40-0x17180)throw Error('engine too large')
code.copy(os.firmware,0x17180)
if(os.firmware.readUInt32LE(32)!==0x0f69167d)throw Error('bad timer vector')
Buffer.from('ea0000643a','hex').copy(os.firmware,0x6be0+0x167d)
os.firmware.writeUInt16LE(revision,28)
image.writeUInt16LE(revision,os.entry+22)
let offset=0
for(const block of os.blocks){
 os.firmware.copy(image,block*blockSize,offset,Math.min(offset+blockSize,os.firmware.length))
 offset+=blockSize
}
fs.writeFileSync(path.join(dir,'s1000-delay-'+version+'.hds'),image,{flag:'wx'})
fs.writeFileSync(path.join(dir,'test.hd'),image,{flag:'wx'})


// PCM16 mono, one second of silence, then 32 seconds of pulses offset from ring wraps.
const rate = 44100, period = 66150
const wav = Buffer.alloc(44 + 38 * rate * 2)
wav.write('RIFF')
wav.writeUInt32LE(wav.length - 8, 4)
wav.write('WAVEfmt ', 8)
wav.writeUInt32LE(16, 16)
wav.writeUInt16LE(1, 20)
wav.writeUInt16LE(1, 22)
wav.writeUInt32LE(rate, 24)
wav.writeUInt32LE(2 * rate, 28)
wav.writeUInt16LE(2, 32)
wav.writeUInt16LE(16, 34)
wav.write('data', 36)
wav.writeUInt32LE(wav.length - 44, 40)
let expected = 0
for (let i = rate; i < 33 * rate; i += period) {
  for (let j = 0; j < 16; j++) wav.writeInt16LE(24000, 44 + 2 * (i + j))
  expected++
}
fs.writeFileSync(path.join(dir, 'input.wav'), wav)

// MIDI file, 100 ticks/second at 120 bpm.
const track=[0,0xff,0x51,3,7,161,32]
const commands=[
 [74,0],[17,127],[91,0],[91,127],[13,0],[91,64],[15,80],[15,127],
 [1,0],[1,0],[1,0],[15,75],[15,0],[13,45],[13,75],[16,127],
 [18,127],[1,0],[1,0],[17,0],[1,0],[18,0],[1,127],[1,0],
 [14,127],[19,syncLfo?64:76],[1,0],[1,0],[1,0],[1,0],[1,0],[1,0],[1,0],[14,0]
]
for(const [cc,value] of commands)track.push(100,0xb0,cc,value)
if(process.env.STRESS){
 track.splice(7)
 for(let i=0;i<800;i++)track.push(4,0xb0,i%8===0?15:74,i%8===0?104:i%128)
}
track.push(0,0xff,47,0)
const len=track.length

fs.writeFileSync(path.join(dir,'cc.mid'),Buffer.from([77,84,104,100,0,0,0,6,0,0,0,1,0,50,77,84,114,107,0,0,len>>8,len&255,...track]))
const log=run(path.join(root,'mame/mame.exe'),['s1000','-ramsize','2M','-scsi:5','harddisk','-hard2','test.hd','-min','cc.mid','-bios','v440','-rompath',path.join(root,'mame/roms'),'-video','none','-sound','auto','-volume','-32','-nothrottle','-skip_gameinfo','-autoboot_script',path.join(root,'tests','live.lua'),'-wavwrite','output.wav','-seconds_to_run','48'])
fs.writeFileSync(path.join(dir,'trace.log'),log)
console.log(log.slice(-4000))







const assert=require('node:assert/strict')
const rows=log.split(/\r?\n/).filter(l=>l.startsWith('SEC')).map(l=>l.trim().split(/\s+/).slice(1).map(Number))
const get=t=>rows.find(r=>r[0]===t)
assert(!log.includes('LUA ERROR'))
if(bootPaint)assert.match(log,/^BOOT_PAINT\s+1920\s/m)
const end=get(45)
assert.deepEqual([get(10)[5],get(10)[12],get(10)[14]],newDefaults?[100,30,9830]:[50,0,0],'boot mix, feedback and gain')
assert.equal(end[9],12,'panel actions')
assert.equal(end[8],process.env.STRESS?800:34,'UART events')
assert.ok(end[10]<384*4,'DMA backlog exceeds dry guard')
for(let t=12;t<=45;t++) assert.ok(Math.abs(get(t)[1]-get(t-1)[1]-22050)<300,'capture rate '+t)
if(!process.env.STRESS){
 assert.equal(get(19)[12],100)
 assert.equal(get(27)[17],200)
 assert.equal(get(28)[6],syncLfo?0:1)
 assert.equal(get(34)[13],100)
 assert(Math.abs(get(38)[23]-5512)<40)
 assert(Math.abs(get(42)[23]-8269)<40)
 const b=fs.readFileSync(path.join(dir,'output.wav'))
 assert.equal(b.readUInt16LE(22),12)
 assert.equal(b.readUInt32LE(24),48000)
 const start=b.indexOf('data',36)+8
 function peak(t,ch=0){
  let max=0
  for(let i=Math.round(t*48000);i<Math.round((t+.04)*48000);i++)
    max=Math.max(max,Math.abs(b.readInt16LE(start+i*24+16+2*ch)))
  return max
 }
 if(newDefaults){
  assert(peak(12)<50 && peak(12,1)<50,'wet only at boot')
  assert(peak(16.5)>250 && peak(16.5,1)>250,'dry signal returns after CC91')
 }else assert(peak(12)>250 && peak(12,1)>250,'mono dry to both outputs')
 assert(peak(12.25)>150 && peak(12.5,1)>75,'alternate sides')
 assert(peak(15)<50 && peak(15.25)>200,'wet only')
 // The dry fixture also hits at 19.5 and 21.0. Measure wet-only pulses between those hits.
 const held=Array.from({length:13},(_,i)=>19+i/4).filter(t=>t!==19.5 && t!==21).map(t=>peak(t))
 if(liveUnity){
   assert(Math.min(...held)>140,'unity repeats')
   // The overlapping fixture can saturate. Test distinct new hits in pressure.cjs unity.
 }else assert(Math.min(...held)>140 && Math.max(...held)<1.15*Math.min(...held),'hold')
 assert(peak(23.25)<peak(23),'release')
 assert(peak(25.875,1)>70,'ratio 150%')
 if(syncLfo)assert(peak(28.75)>140 && peak(27.25)<30,'left only')
 else assert(peak(28.75)>140 && peak(28.75,1)<30,'stereo isolation')
 assert(Math.abs(peak(30.25)-peak(30.25,1))<5,'mono width')
 assert(peak(37.75)>130 && peak(40.875)>130,'note timing')
}
assert(fs.readFileSync(path.join(dir,'test.hd')).equals(image),'disk changed during boot')
assert.match(log,/^MUTE\s+12294\s+4\s+512\s*$/m,'release hardware mute after priming')
const dialRows=Array.from(log.matchAll(/^DIAL\s+(.*)$/gm),m=>m[1].trim().split(/\s+/).slice(2,4).map(Number))
assert.deepEqual(dialRows,[[2,3],[2,2],[2,3],[0,3]],'cursor and data wheel directions')
const meter=new Map(Array.from(log.matchAll(/^LEVEL\s+(\S+)\s+(\d+)\s+(\d+)/gm),m=>[+m[1],[+m[2],+m[3]]]))
if(!syncLfo)assert(meter.get(27.12)[1]>meter.get(27.12)[0])
if(audioLfo){
 assert.deepEqual(meter.get(27.12).slice(1),[0])
 assert(meter.get(28.62)[0]>0 && meter.get(28.62)[0]===meter.get(28.62)[1])
}else assert(meter.get(28.62)[0]>meter.get(28.62)[1])
assert(meter.get(44.2)[0]<meter.get(44.6)[0])
assert.deepEqual(meter.get(45),[18,syncLfo&&!audioLfo?0:18])
assert.deepEqual(meter.get(47.4),[0,0])

console.log('PASS',end[1],'frames,',end[8],'CCs,',end[9],'buttons, max backlog',end[10],'bytes')
