local cfg=assert(io.open('config.txt'))
local duration,mode,expected,divisor,quality=cfg:read('l'):match('(%d+) (%a+) (%d+) (%d+) (%d+)')
quality=quality=='1'
divisor=tonumber(divisor)
local rescueOffset=quality and 0x16c2 or divisor==2 and 0x15c4 or 0x16cc
cfg:close()
duration,expected=tonumber(duration),tonumber(expected)
local m=manager.machine
local cpu=m.devices[':maincpu']
local ram=cpu.spaces.program
local addr=emu.item(m.devices[':l6009'].items['0/m_voices.m_addr'])
local base=0x3a640
local function w(n) return ram:read_u16(base+n) end
local cursor=m.ioport.ports[':DIAL1'].fields.Cursor
local data=m.ioport.ports[':DIAL2'].fields.Data
local function turn(t,wheel,dir)
 local v=math.floor(t*80+0.5)
 if v>=0 and v<4 then wheel:set_value(((v+1)*dir*64)%256) end
end
local started -- tap handles below are global so Lua cannot collect them
local wetWrites,wetNonzero,bank=0,0,0
local first,start,prev,prior,sel,mix,cc
local moves,edits,events,writes,returns=0,0,0,0,0
local minWet,maxWet=65536,0
local minGap,maxGap,maxFIFO,maxDrift,maxPause=65536,0,0,0,0
local adcReads=0
local lastLCD,lastAudio,checkpoint,failures=0,0,0,0
local injected,restored,recovered,initialRescue,done
local function check(ok,why,t)
 if not ok then
  failures=failures+1
  if failures<=5 then print('FAIL',why,t) end
 end
end
-- Keep taps alive for the entire run. Simulate changing left ADC data.
local value=0
local audition=quality and mode=='zero'
local function ramp(n) return ((n%2048)-1024)*30 end
local observed,steps={},{}
local lastWet,lastDry,q
local function tally(which,d)
 observed[which]=(observed[which] or 0)+1
 if d~=lastWet then steps[which]=(steps[which] or 0)+1 end
 lastWet=d
end
signal=ram:install_read_tap(0x88f6,0x98f5,'left',function(a)
 if started then
  adcReads=adcReads+1
  if audition then return ramp((a-0x88f6)//2)&65535 end
  return value
 end
end)
lcd=cpu.spaces.io:install_write_tap(0x6000,0x6001,'lcd',function()
 writes=writes+1
end)
if mode=='zero' then
 reads=cpu.spaces.io:install_read_tap(0x40f0,0x40f1,'return',function()
  if started then returns=returns+1 end
 end)
end
bankProbe=cpu.spaces.io:install_write_tap(0x40e8,0x40e9,'bank',function(a,d) bank=d end)
pcmProbe=cpu.spaces.io:install_write_tap(0x40f0,0x40f1,'PCM',function(a,d)
 if started and audition and bank==1 then
  if lastDry then check((d-lastDry)%65536==60 or (d-lastDry)%65536==4156,'dry ramp',wetWrites) end
  lastDry=d
 end
 if started and bank>=8 and bank<=15 then
  if audition then tally(w(2315),d) end
  wetWrites=wetWrites+1
  if d~=0 then wetNonzero=wetNonzero+1 end
 end
end)
-- Instrument the capture poll in volatile emulated RAM for one video frame.
local site,stub=415,0x2780
local function stall()
 assert(w(site)==0x04ba and w(site+2)==0xed80)
 local code=string.char(0x51,0xb9,0,0,0xe2,0xfe,0x59,0xba,4,0x80,0xc3)
 for j=1,#code do ram:write_u8(base+stub+j-1,code:byte(j)) end
 ram:write_u8(base+site,0xe8)
 ram:write_u16(base+site+1,stub-site-3)
end
local committed
frameProbe=ram:install_write_tap(base+4,base+5,'completed block',function(a,d)
 committed=d*65536+w(2)
end)
watch=emu.add_machine_frame_notifier(function()
 local now=m.time:as_double()
 if done or now<12 then return end
 local frames=ram:read_u32(base+2)
 -- ADD low / ADC high are separate 8086 instructions. Observe only completed
 -- increments. A low-word carry can otherwise look like a lost 65536 frames.
 if started then
  if frames~=committed and frames%65536==0 then
   print('CARRY',frames,committed)
  end
  frames=committed
 end
 if not started and mode=='rollover' then
  -- Add whole wet rings. Every physical ring and low timer bit stays in phase.
  frames=frames | (divisor==2 and 0xfff00000 or 0xfff80000)
  ram:write_u32(base+2,frames)
 end
 if started and mode=='rollover' and frames<first then frames=frames+0x100000000 end
 if not started then
  first,start,prior,prev,sel,mix,cc=frames,now,frames,writes,w(40),w(12),0
  committed=frames
  initialRescue=w(rescueOffset)
  started=true
 end
 local t=now-start
 value=({16000,0,0xc000,512})[1+math.floor(t*4)%4]
 if audition then
  turn(t-0.5,cursor,-1)
  for i=1,3 do turn(t-i*duration/4,data,1) end
  if t>1 then check(w(40)==18,'QUAL cursor',t) end
  if t%(duration/4)>1 then check(w(2315)==math.min(3,math.floor(t*4/duration)),'QUAL value',t) end
 elseif mode=='load' or mode=='rollover' then
  local phase=t%4
  turn(phase,cursor,1)
  turn(phase-1,cursor,-1)
  turn(phase-2,data,-1)
  turn(phase-3,data,1)
 elseif mode=='recover' then
  if not injected and t>=6 then
   stall()
   injected=t
  elseif injected and not restored then
   ram:write_u8(base+site,0xba)
   ram:write_u16(base+site+1,0x8004)
   restored=true
  end
 end
 if sel~=w(40) then moves=moves+1;sel=w(40) end
 if mix~=w(12) then edits=edits+1;mix=w(12) end
 events=events+(w(18)-cc)%65536
 cc=w(18)
 maxFIFO=math.max(maxFIFO,(w(0xa00)-w(0xa02))%256)
 local gap=(frames-addr:read(0))%65536
 local rescues=(w(rescueOffset)-initialRescue)%65536
 if injected and restored and not recovered and rescues>0 and gap>=128 and gap<=768 then
  recovered=t
  print('RECOVERY',t-injected,frames-first-22050*t)
 end
 if not injected or t-injected>1 then
  minGap,maxGap=math.min(minGap,gap),math.max(maxGap,gap)
  check(gap>=128 and gap<=768,'dry guard '..gap,t)
  for voice=2,9 do
   local wet=(frames-divisor*addr:read(voice)-(voice//2)*44096)%(524288*divisor)
   minWet,maxWet=math.min(minWet,wet),math.max(maxWet,wet)
   check(wet>=128 and wet<=768,'wet guard '..voice..' '..wet,t)
  end
  check(t-lastAudio<0.05,'audio stopped',t)
 end
 if frames~=prior then prior,lastAudio=frames,t end
 if writes~=prev then
  maxPause=math.max(maxPause,t-lastLCD)
  prev,lastLCD=writes,t
 end
 check(t-lastLCD<2,'LCD stalled',t)
 local drift=math.abs(frames-first-22050*t)
 maxDrift=math.max(maxDrift,drift)
 if mode~='recover' then
  check(drift<384,'drift '..drift,t)
  check(w(22)<1536,'DMA guard',t)
  check(rescues==0,'unexpected rescue',t)
 end
 if t>=3 then check(w(50)==44096,'spacing '..w(50),t) end
 if t>=checkpoint then
  print('CHECK',math.floor(t),frames,events,moves,edits,w(22),rescues,gap,writes,w(50))
  checkpoint=checkpoint+30
 end
 if t<duration then return end
 done=true
 if audition then
  for i,factor in ipairs({2,3,4,6}) do
   local n=observed[i-1] or 0
   local changes=steps[i-1] or 0
   print('QUALITY',i-1,n,changes)
   check(n>duration*4000 and math.abs(changes-n*2/factor)<5,'quality cadence '..i,t)
  end
 end
 check(events==expected,'CC count '..events..' expected '..expected,t)
 check(math.abs(wetWrites*divisor-(frames-first))<=32 and wetNonzero>duration*1000,'wet PCM writes',t)
 if mode=='rollover' then check(frames>=0x100000000,'counter wrap',t) end
 check(adcReads>duration*22050,'lost ADC probe',t)
 check(frames-first>524288*divisor,'wet ring not covered',t)
 if mode=='load' or mode=='rollover' then
  check(moves>=math.floor(t/4)*2 and edits>=math.floor(t/4)*2,'wheel response',t)
 elseif mode=='recover' then
  check(recovered and recovered-injected<1 and rescues==1,'recovery',t)
  check(math.abs(frames-first-22050*t+2048)<384 and t-lastAudio<0.05,'post recovery',t)
 else
  check(w(64)==0,'gain',t)
  check(math.abs(returns*divisor-(frames-first))<=32,'return reads',t)
 end
 print('WET',wetWrites,wetNonzero,22050/divisor)
 print(string.format('RESULT %s seconds=%.3f frames=%d peakBytes=%d gap=%d..%d wet=%d..%d maxDrift=%.1f fifo=%d cc=%d moves=%d edits=%d lcdPause=%.3f reads=%d rescues=%d failures=%d',
 failures==0 and 'PASS' or 'FAIL',t,frames-first,w(22),minGap,maxGap,minWet,maxWet,maxDrift,maxFIFO,events,moves,edits,maxPause,returns,rescues,failures))
end)
