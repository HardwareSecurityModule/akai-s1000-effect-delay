const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const assert = require('node:assert/strict')
const html = fs.readFileSync(path.join(__dirname,'..','tools','patcher.html'),'utf8')
const source = fs.readFileSync(process.argv[2])
const expected = fs.readFileSync(process.argv[3])
const elements = {'#disk':{},'#state':{},'#save':{removeAttribute(k){delete this[k]}}}
const document = {querySelector:k=>elements[k]}
let result
const URLstub = {createObjectURL(blob){result=blob;return 'blob:test'},revokeObjectURL(){result=null}}
vm.runInNewContext(html.split('<script>')[1].split('</script>')[0],{document,Blob,crypto,atob,URL:URLstub})
async function submit(data,ok) {
 const input=elements['#disk']
 input.files=[new Blob([data])]
 await input.onchange()
 assert.equal(input.disabled,false)
 assert.equal(elements['#save'].hidden,!ok,elements['#state'].textContent)
 if (!ok) return assert(!result)
 return Buffer.from(await result.arrayBuffer())
}
async function test(){
 assert((await submit(source,true)).equals(expected),'output differs from tested image')
 await submit(expected,false)
 await submit(source.subarray(0,1024),false)
 const dir=source.readUInt16LE(0xca+14)*8192
 let p=dir
 while(p<dir+126*24 && source[p+16]!==99)p+=24
 const first=source.readUInt16LE(p+20)
 for(const address of [2,first*8192+1024,0x70a+first*2]){
   const changed=Buffer.from(source)
   changed[address]^=1
   await submit(changed,false)
 }
 const changed=Buffer.from(source)
 changed[changed.length-1]^=1
 const copy=await submit(changed,true)
 assert.equal(copy.at(-1),changed.at(-1))
 console.log('PASS exact image, invalid OS, truncated disk, signature, checksum, FAT and unrelated data')
}
test().catch(err=>{console.error(err.message);process.exitCode=1})
