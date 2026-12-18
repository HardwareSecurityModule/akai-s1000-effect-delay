const fs=require('node:fs')
const path=require('node:path')
const {spawnSync}=require('node:child_process')
const root=path.resolve(__dirname,'..')
const build=path.join(root,'build')
fs.mkdirSync(build,{recursive:true})
const image=process.argv[2]
if(!image)throw Error('Provide a test .hds file and optionally a replacement .hds')
for(const replacement of [...new Set([process.argv[3]||image,image])]){
 const cwd=fs.mkdtempSync(path.join(build,'run-reload-'))
 console.log(cwd)
 fs.copyFileSync(image,path.join(cwd,'boot.hd'))
 fs.copyFileSync(replacement,path.join(cwd,'replacement.hd'))
 const result=spawnSync(path.join(root,'mame/mame.exe'),[
  's1000','-bios','v440','-rompath',path.join(root,'mame/roms'),
  '-scsi:5','harddisk','-hard2','boot.hd','-ramsize','2M','-video','none',
  '-sound','auto','-volume','-32','-nothrottle','-skip_gameinfo','-wavwrite','silent.wav',
  '-autoboot_script',path.join(__dirname,'reload.lua'),'-seconds_to_run','34'
 ],{cwd,encoding:'utf8',windowsHide:true,timeout:120000})
 if(result.error)throw result.error
 const log=result.stdout+result.stderr
 fs.writeFileSync(path.join(cwd,'trace.log'),log)
 if(result.status||/LUA ERROR/.test(log)||!log.includes('RELOAD PASS'))throw Error(log)
 console.log(log.split(/\r?\n/).filter(x=>/PASS|BOOT/.test(x)).join('\n'))
 // No input is injected. Check both settled boots, excluding the reset itself.
 const wav=fs.readFileSync(path.join(cwd,'silent.wav'))
 const start=wav.indexOf('data',36)+8, bytesPerSecond=wav.readUInt32LE(28)
 if(start<44||wav.readUInt16LE(34)!==16||!bytesPerSecond||wav.length<start+32*bytesPerSecond)
   throw Error('Expected at least 32 seconds of PCM16 output')
 for(const [from,to] of [[11,16],[29,32]]){
   // Two emulated outputs have a small DC offset with up to one LSB of variation on 0.7.
   const stride=wav.readUInt16LE(32)
   let peak=0,step=0
   for(let i=start+from*bytesPerSecond;i<start+to*bytesPerSecond;i+=2){
     const x=wav.readInt16LE(i)
     peak=Math.max(peak,Math.abs(x))
     step=Math.max(step,Math.abs(x-wav.readInt16LE(i-stride)))
   }
   console.log('No-input seconds',from,to,'peak',peak,'max channel step',step)
   if(peak>16||step>1)throw Error('Unexpected audio on silent boot')
 }
}
