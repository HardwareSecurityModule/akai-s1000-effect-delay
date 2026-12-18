const fs = require('node:fs')
const assert = require('node:assert/strict')
const {createHash} = require('node:crypto')
const path = require('node:path')

// Only embed the assembled, original delay payload from the tested build.
const engine = fs.readFileSync(path.join(process.argv[2], 'engine.bin'))
assert.equal(createHash('sha256').update(engine).digest('hex'),
  '4abde52ca295372d73d91db18b5b69fcecc3f093c9bb7aaeed4666e50c3fc5f0')

async function patchDisk(file, payload) {
  const blockSize = 8192
  const fail = msg => { throw new Error(msg) }
  const read = async (offset, length) => new DataView(await file.slice(offset, offset + length).arrayBuffer())
  const word = (v, p) => v.getUint16(p, true)
  const digest = async data => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', data)),
    b => b.toString(16).padStart(2, '0')).join('')
  if (file.size < 4 * blockSize || file.size % blockSize) fail('Choose a raw Akai .hds disk with 8 KiB blocks.')
  const header = await read(0, 3 * blockSize)
  const count = word(header, 0)
  if (count < 4 || count > 0x1e00 || count * blockSize > file.size) fail('Invalid first partition size.')
  for (let i = 0; i < 98; i++)
    if (word(header, 2 + i * 2) !== ((i * 3333) & 65535)) fail('Invalid Akai partition signature.')
  const dir = word(header, 0xca + 14)
  if (header.getUint8(0xca + 12) !== 1 || dir < 3 || dir >= count) fail('Missing S1000 volume in the first slot.')
  const directory = await read(dir * blockSize, blockSize)
  const entries = []
  for (let i = 0; i < 126; i++)
    if (directory.getUint8(24*i + 16) === 0x63) entries.push(24*i)
  if (entries.length !== 1) fail('The first volume must contain exactly one OS file.')
  const p = entries[0]
  const size = directory.getUint32(p + 17, true) & 0xffffff
  if (word(directory,p + 22) !== 0x428 || size !== 0x18f40) fail('Use the original S1000 4.40 disk image. Already patched images are unsupported.')
  const os = new Uint8Array(size)
  const blocks = new Set()
  let b = word(directory,p + 20)
  for (let i = 0; i < size; i += blockSize) {
    if (b < 3 || b >= count || b === dir || blocks.has(b)) fail('Invalid OS allocation chain.')
    blocks.add(b)
    const data = await read(b * blockSize, Math.min(blockSize, size - i))
    os.set(new Uint8Array(data.buffer), i)
    b = word(header, 0x70a + 2*b)
  }
  if (b !== 0xc000) fail('Invalid end of OS allocation chain.')
  if (await digest(os) !== 'b4bb4cb71066764a4d658c9ee87b54257d672ca74b00653ef01578b88faaafbc')
    fail('The OS does not match the supported stock 4.40 checksum.')
  os.set(Uint8Array.from(atob(payload), c => c.charCodeAt(0)), 0x17180)
  os.set([0xea,0,0,0x64,0x3a], 0x6be0 + 0x167d)
  os.set([0x63,4], 28)
  if (await digest(os) !== 'fd33dab89dcba79bdae9472a30dd402046756c5356ac8d30b57a9a34deadebfd')
    fail('Patched OS verification failed. No copy was created.')
  const edits = [[dir * blockSize + p + 22, Uint8Array.of(0x63,4)]]
  let cursor = 0
  for (const block of blocks) {
    edits.push([block * blockSize, os.subarray(cursor, cursor + blockSize)])
    cursor += blockSize
  }
  const parts = []
  cursor = 0
  for (const [start, bytes] of edits.sort((a,b) => a[0]-b[0])) {
    parts.push(file.slice(cursor, start), bytes)
    cursor = start + bytes.length
  }
  parts.push(file.slice(cursor))
  return new Blob(parts, {type:'application/octet-stream'})
}

const page = `<!doctype html>
<html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>S1000 Delay · Offline patcher</title>
<style>
*{box-sizing:border-box}body{background:#151a1b;color:#ecede7;font:16px/1.55 system-ui;margin:0}
main{width:min(92%,620px);margin:8vh auto}header{display:flex;justify-content:space-between;border-bottom:1px solid #53625f;padding-bottom:12px;color:#b0dabf;font:600 13px monospace;letter-spacing:.1em}
h1{font-size:clamp(32px,6vw,48px);line-height:1.1;letter-spacing:-.045em;margin:30px 0 8px}p{color:#c0cccb}
section{background:#232b2d;border:1px solid #485555;padding:24px;border-radius:10px;margin:26px 0}
label{display:block;font-weight:650}input{display:block;width:100%;margin:14px 0;font-size:14px}
input::file-selector-button,a{display:inline-block;border:none;border-radius:4px;padding:12px 16px;background:#c5ebba;color:#15251a;font-weight:700;text-decoration:none;cursor:pointer;margin-right:12px}
[hidden]{display:none}output{display:block;background:#c4d1a6;color:#172618;font:15px/1.6 monospace;padding:15px;margin:20px 0 0;border:3px solid #12191a}
a{margin-top:16px}small{color:#b1bcbd}strong{color:white}
</style>
<main><header><span>S1000 DELAY</span><span>OFFLINE / 0.21</span></header>
<h1>Make a delay disk</h1>
<p>Use a backup of your own Akai S1000 disk with stock OS 4.40 in the first volume. This experimental build uses the left input and stereo outputs.</p>
<section><label for="disk">Source disk image</label><input id="disk" type="file" accept=".hds">
<output id="state" role="status">Waiting for an .hds file</output>
<a hidden id="save" download="s1000-delay-0.21.hds">Save patched copy</a></section>
<p><strong>Keep the original.</strong> Choose a new filename when saving. The copy includes all other disk contents, including personal samples. Keep it private.</p>
<small>Runs entirely in your browser. No upload. Test on a scratch disk with the mixer return muted. This disk starts the dedicated delay instead of the sampler.</small></main>
<script>
${patchDisk.toString()}
const payload = '${engine.toString('base64')}'
const input = document.querySelector('#disk'), statusLine = document.querySelector('#state'), save = document.querySelector('#save')
input.onchange = async () => {
  save.hidden = true
  if (save.href) URL.revokeObjectURL(save.href)
  save.removeAttribute('href')
  const file = input.files[0]
  if (!file) { statusLine.textContent = 'Waiting for an .hds file'; return }
  input.disabled = true
  statusLine.textContent = 'Verifying disk and OS…'
  try {
    const out = await patchDisk(file, payload)
    save.href = URL.createObjectURL(out)
    statusLine.textContent = '4.40 verified · Delay 0.21 ready'
    save.hidden = false
  } catch (err) { statusLine.textContent = err.message }
  finally { input.disabled = false }
}
</script></html>`
fs.writeFileSync(path.join(__dirname, '..', 'tools', 'patcher.html'), page)
