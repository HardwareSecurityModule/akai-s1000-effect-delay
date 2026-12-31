const fs = require('node:fs')
const assert = require('node:assert/strict')
const {createHash} = require('node:crypto')

// Create a new one-file S1000 volume. Never copy source disk metadata,
// free space, samples, programs, or the final OS block's unused bytes.
const [src,dst] = process.argv.slice(2)
assert(src && dst,'node scripts/compact.cjs patched-0.23.hds new-boot.hds')
const input = fs.readFileSync(src)
const B = 8192, fat = 0x70a, size = 0x18f40
const count = 4 + Math.ceil(size/B)
const hash = bytes => createHash('sha256').update(bytes).digest('hex')
const read = p => input.readUInt16LE(p)
const directory = read(0xd8)
assert(directory>=3 && directory<read(0) && input[0xd6]===1)
const files = Array.from({length:126},(_,i)=>directory*B+24*i).filter(p=>input[p+16]===0x63)
assert.equal(files.length,1)
const p = files[0]
assert.equal(input.readUIntLE(p+17,3),size)
assert.equal(read(p+22),0x465)
const out = Buffer.alloc(count*B)
const put = (pos,n) => out.writeUInt16LE(n & 65535,pos)
let b = read(p+20)
const seen = new Set([0,1,2,directory])
for(let i=0;i<size;i+=B){
  assert(!seen.has(b) && b<read(0) && (b+1)*B<=input.length)
  seen.add(b)
  input.copy(out,4*B+i,b*B,b*B+Math.min(B,size-i))
  b=read(fat+2*b)
}
assert.equal(b,0xc000)
assert.equal(hash(out.subarray(4*B,4*B+size)),'71289687f138881d6e88d2efbb5a43f9988c4ae06b83c6fafe353e572a60fe8e')
put(0,count)
for(let i=0;i<98;i++)put(2+2*i,3333*i)
let sum=0
for(let i=0;i<198;i+=2)sum+=out.readUInt16LE(i)
out.writeUInt32LE(sum,198)
for(let i=0;i<128;i++)put(0x4400+2*i,9999*i)
put(0x4500,1)
put(0x4502,count)
put(0x4504,count)
for(let i=0;i<count;i++)put(fat+i*2,i<4?0x4000:i===count-1?0xc000:i+1)
for(const pos of [0xca,3*B]){
  out.fill(10,pos,pos+12)
  out[pos]=25 // O
  out[pos+1]=29 // S
}
out[0xd6]=1
put(0xd8,3)
const entry=3*B
out.fill(32,entry+12,entry+16)
out[entry+16]=0x63
out.writeUIntLE(size,entry+17,3)
put(entry+20,4)
put(entry+22,0x465)
put(entry+126*24,0x100)
out[entry+126*24+2]=1
fs.writeFileSync(dst,out,{flag:'wx'})
assert(fs.readFileSync(dst).equals(out))
console.log(count,'blocks',out.length,'bytes',hash(out))
