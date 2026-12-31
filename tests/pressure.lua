local m=manager.machine
local ram=m.devices[":maincpu"].spaces.program
local addr=emu.item(m.devices[":l6009"].items["0/m_voices.m_addr"])
local base=0x3a640
local function w(n) return ram:read_u16(base+n) end
local f=io.open('case.txt','r')
local mode=f:read('l')
f:close()
local filtertest=mode=='filter' or mode=='filter-stereo'
local precision=mode=='precision'
local unity=mode=='unity'
local heavy=mode=='busy' or mode=='wheels'
local last,prev,idx=0,0,0
local now=0
local compact
local tone=tonumber(mode:match("^tone(%d+)$"))
local tail=tonumber(mode:match("^tail(%d+)$"))
local fine=mode=='fine'
local late=mode=='late'
local controls=mode=='controls' or late
local scale=1
local whole=mode=='whole' or mode=='whole60'
local startup=mode=='boot-load'
local walk=mode=='whole-panel' or mode=='gate-walk' or mode=='gate-load'
local gateTest=mode=='gate'
local source=0x20000
local function raw(a)
 if startup and scale==2 then return math.floor(now*2)%2==0 and 20000 or 0 end
 if now<10 then
 if (tone or tail or gateTest) and m.time:as_double()>8 then return 0 end
 return
end
 if mode=="uart" or mode=="switch-clock" then return 4096 end
 if gateTest then
  if now<12 then return 3 end
  if now<12.5 then return 0xfffc end
  if now<14 then return a>=0x98f6 and 16000 or 200 end
  if now<14.05 then return 16000 end
  if now<15 then return 0 end
  return 1024
 end
 if tail then
  local n=ram:read_u32(base+2)-source+(((a-0x88f6)&63)>>2)
  if n<0 or n>=33072 then return 0 end
  return math.floor(3600*math.sin(n*2*math.pi*110/5512)*math.min(1,n/256,(33072-n)/256))&65535
 end
 if tone then
  local n=ram:read_u32(base+2)-source+(((a-0x88f6)&63)>>2)
  if n<0 or n>=1024 or a>=0x98f6 then return 0 end
  -- 172 Hz and 2756 Hz, left only.
  return math.floor(12000*math.sin(n*math.pi/64)+12000*math.sin(n*math.pi/4))&65535
 end
 if unity then
  if now>=16 and now<16.025 then return 16000 end
  if now>=18.125 and now<18.15 then return 0xc180 end
  return 0
 end
 if controls or walk then return math.floor(now*2)%2==0 and 20000 or 0 end
 if filtertest or mode=='feedback' or mode=='stereo' then
  return math.floor(now*80+0.5)%80==0 and 24000 or 0
 end
 if now>=14 and now<14.025 then return 24000 end
 if (heavy or mode=="headroom" or mode=="margin" or mode=="panel") and now<66 then return math.floor(now*3)%2==1 and 0x9800 or 800 end
 return 0
end
gate=ram:install_read_tap(0x88f6,0xa8f5,'signal',raw)

local bin=io.open("test.hd","rb")
bin:seek("set",0x1f180)
local datafile=bin:read(7616)
bin:seek("set",0x801c)
local version=string.unpack("<I2",bin:read(2))
compact=version>=0x0460
local audioLfo=datafile:find('DLY 0%.2[123]')~=nil
local mono=version>=0x463
local fixedInput=mono and version<0x465
local quick=version>=0x461
bin:close()

local sig=string.char(130,0,206,0,71,1,7,2)
local levels=datafile:find(sig,1,true)-1+40
local function dials(t,wheel,dir)
 local v=math.floor(t*80+0.5)
 if v>=0 and v<4 then wheel:set_value(((v+1)*dir*64)%256) end
end
local cursor=m.ioport.ports[":DIAL1"].fields.Cursor
local data=m.ioport.ports[":DIAL2"].fields.Data
local key=m.ioport.ports[":KEY3"].fields['F4 / D']
local screen; local lcd,cmd,pos={},0,0
local dryGain
local bank,pcm,linked,mismatches=0,{},0,0
local fresh=0
if gateTest then
 if version==0x462 then
  routeProbe=m.devices[":maincpu"].spaces.io:install_write_tap(0x40a2,0x40a3,'right dry start',function(a,d)
   if now>=10 and d==2048 then
    assert(fresh>=512,'stale right dry bank')
    print('RIGHT PRIMED',fresh)
   end
  end)
 end
 bankProbe=m.devices[":maincpu"].spaces.io:install_write_tap(0x40e8,0x40e9,'bank',function(a,d) bank=d end)
 pcmProbe=m.devices[":maincpu"].spaces.io:install_write_tap(0x40f0,0x40f1,'gate PCM',function(a,d)
  if now>=10 then
   pcm[bank]=d
   if bank==2 and version>=0x462 then
    if now<12.875 then error('unused right dry write') end
    if d==16000 then fresh=fresh+1 end
   end
  end
  if now>=16 and now<29 and bank==2 then
   linked=linked+1
   if d~=pcm[1] then mismatches=mismatches+1 end
  end
 end)
end
if controls then
 gainWatch=m.devices[":maincpu"].spaces.io:install_write_tap(0x5180,0x5181,'dry gain',function(a,d) dryGain=d end)
end
if mode=='uart' or mode=='lfo-clock' or startup or walk or controls or fine or precision or filtertest or mode=='feedback' or mode=='stereo' then
 display=m.devices[":maincpu"].spaces.io:install_write_tap(0x6000,0x6005,"LCD bytes",function(a,d)
  if a==0x6004 then cmd=d
  elseif a==0x6000 then
   if cmd==10 then pos=(pos&0xff00)|d
   elseif cmd==11 then pos=(pos&255)|(d<<8)
   elseif cmd==12 then lcd[pos]=d;pos=pos+1 end
  end
 end)
end
local font=datafile:find(string.char(0x1c,0x22,0x32,0x2a,0x26,0x22,0x1c),1,true)
local function digits(x,y0)
 local text=""
 for col=x,x+2 do
  local char=""
  for y=y0,y0+7 do char=char..string.char(lcd[30*y+col] or 0) end
  local c="?"
  if char==string.rep(string.char(0),8) then c=" " end
  for digit=0,9 do
   local off=font+8*digit
   if char==datafile:sub(off,off+7) then c=tostring(digit) end
  end
  text=text..c
 end
 return tonumber(text) or -1
end
local coeff={}
if filtertest then
 flr=m.devices[":maincpu"].spaces.io:install_write_tap(0x51a4,0x51b3,"wet cutoff",function(port,d)
  coeff[port-0x51a0]=d
 end)
end
-- Compare phase and threshold at the actual threshold write. A machine
-- frame callback can land between a phase update and gate_level.
if audioLfo and mode=='lfo-clock' then
 polarity=ram:install_write_tap(base+0xb10,base+0xb11,'square polarity',function(a,d)
  if now>=12.25 and now<39.25 then
   assert((d>2000)==(w(0xb12)<32768),'square polarity at write')
  end
 end)
end
local function load_capture()
 local site=assert(datafile:find(string.char(0xba,4,0x80,0xed),1,true))-1
 local stub=0x2780
 local code=string.char(0x51,0xb9,startup and 140 or 120,0,0xe2,0xfe,0x59,0xba,4,0x80,0xc3)
 for j=1,#code do ram:write_u8(base+stub+j-1,code:byte(j)) end
 ram:write_u8(base+site,0xe8)
 ram:write_u16(base+site+1,stub-site-3)
 scale=2
end
if startup then
 prime=m.devices[":maincpu"].spaces.io:install_write_tap(0x4360,0x4361,'initial dry voice',function(a,d)
  if scale==1 and ram:read_u16(28)==version and ram:read_u16(base+2)==0 and ram:read_u16(base+24)==1920 and ram:read_u16(base+12)==100 then
   load_capture()
   print('INJECTED',now)
  end
 end)
end
watch=emu.add_machine_frame_notifier(function()
 now=m.time:as_double()
 if startup then
  if scale==2 and math.floor(now*8)>last then
   last=math.floor(now*8)
   print('BOOTMETER',now,ram:read_u32(base+2),w(22),lcd[54],w(levels))
  end
  return
 end
 if now<10 then return end
 if mode=='switch-clock' then
  for j=0,3 do dials(now-12-j*0.25,cursor,1) end
  dials(now-14.5,data,1)
  dials(now-27.5,data,-1)
  if now>=15 and now<27 then assert(w(36)==1 and w(40)==6 and math.abs(w(42)-13230)<100) end
  if now>=28 and idx==0 then
   assert(w(36)==0 and w(48)==480 and w(22)<1536)
   print('SWITCH PASS')
   idx=1
  end
  return
 end
 if mode=='uart' then
  if audioLfo and now>=12 and now<14.5 then
   print('STRIP',now,lcd[44],lcd[164])
  end
  if math.floor(now*10)>last then
   last=math.floor(now*10)
   print('UART',now,w(18),w(48),w(36),w(42),w(0xb12),w(0xb10))
  end
  return
 end
 if mode=='lfo-clock' then
  local function send(...)
   local head=w(0xa00)
   for _,b in ipairs({...}) do
    ram:write_u8(base+0xa04+head,b)
    head=(head+1)%256
   end
   ram:write_u16(base+0xa00,head)
  end
  local function label(str)
   for j=1,5 do
    for y=0,7 do
     assert(lcd[30*(27+y)+24+j]==datafile:byte(font+(str:byte(j)-48)*8+y),'RATE display '..str)
    end
   end
  end
  if idx==0 then
   assert(w(0xb04)==1 and w(0xb10)==4 and w(0xb08)==20)
   send(176,20,80,21,38,23,64,14,127)
   idx=1
  end
  for j=0,(fixedInput and 4 or 5) do dials(now-10.1-0.15*j,cursor,-1) end
  if idx==1 and now>=11.1 then
   assert(w(40)==24 and w(36)==1)
   label('  1/4')
   idx=2
  end
  dials(now-11.25,data,1)
  dials(now-11.5,data,1)
  if idx==2 and now>=12 then
   label('  1/1')
   assert(w(38)==4 and w(0xb08)==20)
   m.screens[":screen"]:snapshot('clock.png')
   idx=3
  end
  if now>=12.25 and idx==3 then
   local counts={3,4,6,8,12,18,24,48,96}
   local group=math.floor((now-12.25)/3)+1
   if group<=9 then
    local n=counts[group]
    local tick=math.floor(((now-12.25)%3)*(group%2==0 and 40 or 48)+0.00001)
    if group~=last then
     send(176,22,math.floor((group-1)*127/8+0.5),250,248)
     last=group
     prev=0
    else
     local phase=math.floor((prev%n)*65536/n)
     if audioLfo then
      phase=w(0xb12)
      print('OSC',group,now,phase,prev,n,w(42))
     else
      assert(w(0xb12)==phase,'clock phase '..group..' '..prev..' '..w(0xb12))
     end
     if not audioLfo then assert((w(0xb10)>2000)==(phase<32768),'square polarity') end
     if tick>prev then send(248);prev=tick end
    end
   else
    assert(w(38)==4 and math.abs(w(50)-5512)<180,'delay tempo')
    idx=4
   end
  end
  if idx==4 and now>=40 then
   if audioLfo then
    assert(w(0xb10)~=1037 and w(0xb12)>18000,'stopped on clock loss')
   else assert(w(0xb10)==1037,'clock loss '..w(0xb10)) end
   send(250,248)
   idx=5
  elseif idx==5 and now>=40.25 then
   assert((audioLfo and w(0xb12)>6000 and w(0xb12)<10000 or w(0xb12)==0) and w(0xb10)>2000)
   send(176,14,0)
   idx=6
  elseif idx==6 and now>=41 then
   label('2.0HZ')
   assert(w(36)==0 and w(50)==5512 and w(0xb08)==20)
   print('CLOCK PASS',w(22))
   idx=7
  end
  return
 end
 if whole then
  if idx==0 then
   local bytes={176,13,0,74,0,15,127,14,127,19,127,18,127}
   for j,v in ipairs(bytes) do ram:write_u8(base+0xa03+j,v) end
   ram:write_u16(base+0xa00,#bytes)
   idx=1
  end
  if mode=='whole60' and now>=10.25+prev/24 and prev<50 then
   local head=w(0xa00)
   ram:write_u8(base+0xa04+head,248)
   ram:write_u16(base+0xa00,(head+1)%256)
   prev=prev+1
  end
  if now>=14 and math.floor(now)>last then
   last=math.floor(now)
   assert(w(38)==8 and w(14)==0 and w(22)<1536)
   print('WHOLE',last,w(42),w(50),ram:read_u32(base+2))
  end
  return
 end
 if walk then
  if mode=='whole-panel' and scale==1 then
   for j,v in ipairs({176,14,127,19,127}) do ram:write_u8(base+0xa03+j,v) end
   ram:write_u16(base+0xa00,5)
   load_capture()
  end
  if mode=='whole-panel' and now>11 then assert(w(50)==44096) end
  if mode=='gate-load' and scale==1 then
   -- Keep the audio clocks running and add work to each capture poll.
   load_capture()
  end
  local order=quick and {0,2,20,4,6,22,8,10,24,12,14,26,16,18} or {0,2,4,6,8,10,12,14,16,18,20,22,24,26}
  local slot=math.floor((now-10)*5+0.5)
  local t=now-10-slot/5
  local count=fixedInput and 13 or 14
  local i=slot%(2*count)
  local field=order[(i<count and i or 2*count-i)%count+1]
  if slot>0 then dials(t,cursor,(i>0 and i<=count) and 1 or -1) end
  if field==20 then dials(t-0.05,data,i<count and 1 or -1) end
  if t>=0 and idx<=slot and w(40)==field then
   local ok=true
   for n,f in ipairs({0,2,20,4,6,22,8,10,24,12,14,26,16,18}) do
    local p=270*(1+(n-1)//3)+10*((n-1)%3)
    local lit=false
    for y=0,7 do if (lcd[p+y*30] or 0)~=0 then lit=true end end
    if lit~=(f==field) then ok=false end
   end
   if ok then
    idx=slot+1
    print('ARROW',slot,t,field)
   end
  end
  if math.abs(t-0.0875)<0.003 then
   if idx~=slot+1 then print('MISSED',slot,field,w(40),w(24),w(22),w(levels)) end
   if field==20 then assert(w(0xb04)==(version>=0x463 and 1 or 0)+(i<count and 1 or 0),'gate data lost') end
   print('WALK',slot,ram:read_u32(base+2),w(22),lcd[54],w(levels))
  end
  return
 end
 if gateTest then
  local function send(bytes)
   local head=w(0xa00)
   for _,v in ipairs(bytes) do
    ram:write_u8(base+0xa04+head,v)
    head=(head+1)%256
   end
   ram:write_u16(base+0xa00,head)
  end
  for j=0,(quick and 1 or 3) do dials(now-10.1-j*0.2,cursor,quick and 1 or -1) end
  if version<0x463 then dials(now-11,data,1) end
  if now>=11.75 and idx==0 then
   assert(w(40)==20 and w(0xb04)==1 and w(0xb10)==4 and pcm[1]==0,'-80 dB gate')
   m.screens[":screen"]:snapshot('gate.png')
   idx=1
  elseif now>=12.25 and idx==1 then
   assert(pcm[1]==65532,'negative threshold')
   send({176,20,80,15,0})
   idx=2
  elseif now>=12.875 and idx==2 then
   assert(pcm[1]==0 and w(0xb04)==51,'right opened mono')
   send({176,18,127})
   idx=3
  elseif now>=13.5 and idx==3 then
   if mono then assert(w(14)==0 and pcm[1]==0 and not pcm[2],'right input leaked') else assert(pcm[1]==200 and pcm[2]==16000,'stereo link') end
   send({176,15,80})
   idx=4
  elseif now>=14.275 and idx==4 then
   local page=(mono and 8 or 4)+((ram:read_u32(base+2)>>16)&(mono and 7 or 3))
   assert(pcm[1]==0 and (mono or pcm[2]==0) and pcm[page]>5000,'tail lost')
   print('GATE PASS',w(22))
   send({176,21,38,22,25,23,0})
   idx=5
  elseif now>=19 and idx==5 then
   send({176,23,64})
   idx=6
  elseif now>=23 and idx==6 then
   send({176,23,127})
   idx=7
  elseif now>=30 and idx==7 then
   m.screens[":screen"]:snapshot('random.png')
   send({176,20,0})
   idx=8
  elseif now>=31 and idx==8 then
   assert(w(0xb04)==0 and pcm[1]==1024 and (mono or pcm[2]==1024))
   if not mono then assert(linked>280000 and mismatches==0,'dry channels did not switch together') end
   print('BYPASS PASS',w(22),linked)
   idx=9
  end
  if now>=15 and now<30 then
   print('LFO',now,w(0xb0a),w(0xb10),pcm[1],pcm[2] or 0,w(22),ram:read_u32(base+2))
  end
  return
 end
 if controls then
  if late and scale==1 then
   -- Inject work just before the second DMA check in the scratch CPU
   -- image. No alteration to the disk, ADC data or reported DMA pointer.
   local gate=assert(datafile:find(string.char(0xa1,2,0,0x2b,6,70,0),1,true))
   local site=assert(datafile:find(string.char(0xba,4,0x80,0xed),gate,true))-1
   assert(site-gate<20)
   local stub=0x2780
   local code=string.char(0x51,0xb9,0x20,3,0xe2,0xfe,0x59,0xba,4,0x80,0xc3)
   for j=1,#code do ram:write_u8(base+stub+j-1,code:byte(j)) end
   ram:write_u8(base+site,0xe8)
   ram:write_u16(base+site+1,stub-site-3)
   scale=2
  end
  dials(now-11,data,-1)
  for j=0,(fixedInput and 2 or quick and 3 or compact and 6 or 2) do dials(now-12-j*0.25,cursor,-1) end
  dials(now-14,data,1)
  if now>=15 and now<15.2 then key:set_value(1) else key:clear_value() end
  dials(now-16,cursor,1)
  if quick then dials(now-16.2,cursor,1) end
  local function arrow(x,y)
   for k=0,7 do if (lcd[(y+k)*30+x] or 0)~=0 then return true end end
   return false
  end
  if late and math.floor(now*4)>prev then
   prev=math.floor(now*4)
   print('EDIT',now,w(12),dryGain,digits(compact and 6 or 9,9),w(66),w(40),w(20),w(22),ram:read_u32(base+2))
  end
  if math.floor(now*5)>last then
   last=math.floor(now*5)
   print('METER',now,w(levels),lcd[30+22])
  end
  if late and ram:read_u16(28)==0x45e then
   if now>=17 and idx==0 then
    assert(w(12)==95 and dryGain==0 and digits(compact and 6 or 9,9)==100 and w(66)>0)
    assert(w(40)==16 and arrow(0,9) and w(20)==1)
    print('BLOCKED EDIT CONFIRMED')
    idx=1
   end
   return
  end
  if now>=10.75 and idx==0 then
   assert(arrow(0,9) and digits(compact and 6 or 9,9)==100)
   idx=1
  elseif now>=11.875 and idx==1 then
   assert(w(12)==95 and digits(compact and 6 or 9,9)==95 and dryGain==640)
   idx=2
  elseif now>=14.875 and idx==2 then
   assert(w(40)==14 and w(10)==26 and digits(compact and 16 or 24,36)==26)
   assert(not arrow(0,9) and arrow(compact and 10 or 15,36))
   idx=3
  elseif now>=17 and idx==3 then
   assert(w(16)==7 and w(40)==16 and arrow(0,45) and not arrow(compact and 10 or 15,36))
   assert(w(22)<1536 and w(20)==1)
   print('CONTROLS PASS',w(22))
   idx=4
  end
  return
 end
 if tail then
  if idx==0 then
   local head=w(0xa00)
   for _,v in ipairs({176,13,0,15,math.floor(tail*1.27+0.5)}) do
    ram:write_u8(base+0xa04+head,v)
    head=(head+1)%256
   end
   ram:write_u16(base+0xa00,head)
   idx=1
  end
  if now>=11 and math.floor(now)>last then
   assert(w(60)==tail and w(8)==0)
   last=math.floor(now)
   print('TAIL',last,ram:read_u32(base+2),w(22))
  end
  return
 end
 if fine then
  for j=0,(fixedInput and 2 or quick and 3 or compact and 6 or 2) do dials(now-11-0.21*j,cursor,-1) end
  for _,t in ipairs({13,13.5,13.625,13.7}) do dials(now-t,data,1) end
  dials(now-13.775,data,-1)
  dials(now-14.275,data,-1)
  local num=digits(compact and 16 or 24,36)
  if w(10)~=last or num~=screen then
   print('FINE',now,w(10),num,w(40))
   last=w(10)
   screen=num
  end
  if idx==0 and now>=16 then
   m.screens[":screen"]:snapshot('filter.png')
   assert(w(40)==14 and num==55 and w(10)==55)
   idx=1
  end
  return
 end
 if tone then
  if idx==0 then
   local head=w(0xa00)
   for _,v in ipairs({176,13,0,18,127,15,127,74,math.floor(tone*1.27+0.5)}) do
    ram:write_u8(base+0xa04+head,v)
    head=(head+1)%256
   end
   ram:write_u16(base+0xa00,head)
   idx=1
  end
  if idx<=6 and ram:read_u32(base+2)>source+idx*5512 then
   assert(w(8)==0 and w(10)==tone and w(14)==1 and w(60)==100 and w(50)==5512)
   local lo,hi={0,0},{0,0}
   for j=0,2047 do
    local off=2*((source+(idx-1)*5512+j)%32768)
    local x=ram:read_u16(0x10000+off)
    if x>=32768 then x=x-65536 end
    assert(ram:read_u16(0x20000+off)==0,'right leak')
    for k,t in ipairs({lo,hi}) do
     local a=j*math.pi/(k==1 and 64 or 4)
     t[1]=t[1]+x*math.cos(a)
     t[2]=t[2]+x*math.sin(a)
    end
   end
   local function amp(t) return math.sqrt(t[1]^2+t[2]^2)/512 end
   print('TONE',idx,amp(lo),amp(hi),w(22))
   idx=idx+1
  end
  return
 end
 if unity then
  for j=0,(quick and 5 or 3) do dials(now-11-(quick and 0.25 or 0.375)*j,cursor,1) end
  for j=0,13 do dials(now-13-0.125*j,data,1) end
  if now>=15.5 and idx==0 then
   assert(w(40)==8 and w(60)==100 and w(64)==32768)
   m.screens[":screen"]:snapshot('unity.png')
   print('UNITY READY')
   idx=1
  end
  for j=0,19 do dials(now-31-0.125*j,data,-1) end
  if now>=35 and idx==1 then
   assert(w(60)==0 and w(64)==0)
   print('UNITY RELEASED')
   idx=2
  end
  return
 end
 if precision then
  dials(now-11,cursor,1)
  dials(now-11.3,cursor,1)
  if quick then dials(now-11.6,cursor,1) end
  for _,t in ipairs({12,12.5,13,13.125,13.25,14,14.075,14.15}) do dials(now-t,data,1) end
  dials(now-14.225,data,-1)
  dials(now-15,data,-1)
  for j=0,4 do dials(now-16-j*0.4,data,1) end
  local n=digits(compact and 5 or 9,18)
  if n~=screen or w(6)~=last then
   print("TIME",now,w(6),n,w(40),w(50))
   screen=n
   last=w(6)
  end
  if idx==0 and now>=18.4 then
   print("FINAL",w(6),n,w(50),w(22),w(40))
   m.screens[":screen"]:snapshot('time.png')
   idx=1
  end
  return
 end
 if filtertest or mode=='feedback' or mode=='stereo' then
  if mode=='stereo' or mode=='filter-stereo' then
   if compact and not quick then
    for j=0,4 do
     dials(now-10.05-0.15*j,cursor,-1)
     dials(now-11.1-0.15*j,cursor,1)
    end
    dials(now-10.9,data,1)
   else
    dials(now-10.2,cursor,-1)
    dials(now-10.6,data,1)
    dials(now-11,cursor,1)
   end
  end
  for j=0,(quick and 5 or 3) do dials(now-12-(quick and 0.2 or 0.25)*j,cursor,1) end
  if filtertest then
   for j=0,5 do dials(now-13.5-j*0.125,data,1) end
   for j=0,(quick and 3 or 2) do dials(now-15-0.25*j,cursor,1) end
   for j=0,14 do dials(now-17-j*0.125,data,1) end
   for j=0,19 do dials(now-21-j*0.125,data,-1) end
   dials(now-25,cursor,1)
   dials(now-26,cursor,-1)
   if math.floor(now*4)~=last then
    last=math.floor(now*4)
    print("FILTER",now,w(40),w(60),w(10),digits(compact and 16 or 24,36),coeff[4],coeff[8],coeff[12],coeff[16],w(66),w(22),ram:read_u32(base+2),w(14))
   end
   return
  end
  for j=0,11 do dials(now-14-0.125*j,data,1) end
  dials(now-19,cursor,1)
  dials(now-20,cursor,-1)
  for j=0,11 do dials(now-21-0.125*j,data,-1) end
  local num=digits(compact and 6 or 9,27)
  if num~=screen or now>=last+1 then print('FDBK',now,w(40),w(60),w(64),num,w(24)) end
  screen=num
  last=math.floor(now)
  return
 end
 -- One-shot CPU stall while ADC and voice clocks continue. No MIDI or panel inputs.
 if mode=='stall' and now>=16 and scale==1 then
  local site=datafile:find(string.char(0xba,4,0x80,0xed),1,true)-1
  local stub=0x2780
  local code=string.char(0x51,0xb9,0,0,0xe2,0xfe,0x59,0xba,4,0x80,0xc3)
  for j=1,#code do ram:write_u8(base+stub+j-1,code:byte(j)) end
  ram:write_u8(base+site,0xe8)
  ram:write_u16(base+site+1,stub-site-3)
  scale=site
 elseif mode=='stall' and scale>1 then
  ram:write_u8(base+scale,0xba)
  ram:write_u16(base+scale+1,0x8004)
  scale=0
 end
 if mode=='headroom' or mode=='margin' or mode=='panel' or mode=='rapid' then
  local stage=math.floor((now-12)/10)
  if (mode=='margin' or mode=='headroom') and stage>=0 and stage<6 and scale~=stage+10 then
   scale=stage+10
   -- Synthetic wait states in scratch RAM only, once per capture poll.
   local site=datafile:find(string.char(0xba,4,0x80,0xed),1,true)-1
   local stub=0x2780
   local cycles=({0,12,24,36,48,0})[stage+1]
   if mode=='headroom' then cycles=({120,180,210,230,250,0})[stage+1] end
   if cycles==0 then
    ram:write_u8(base+site,0xba)
    ram:write_u16(base+site+1,0x8004)
   else
    local code=string.char(0x51,0xb9,cycles,0,0xe2,0xfe,0x59,0xba,4,0x80,0xc3)
    for j=1,#code do ram:write_u8(base+stub+j-1,code:byte(j)) end
    ram:write_u8(base+site,0xe8)
    ram:write_u16(base+site+1,stub-site-3)
   end
   print("WAIT",cycles)
  end
  local phase=(now-12)%10
  if mode=='rapid' then
   if now>=13 and now<33 then
    idx=idx+1
    cursor:set_value((idx*64)%256)
    if idx%80==1 then print("ACTUAL",now,w(40),w(60),w(24)) end
   end
  elseif now>=12 then
   for j=0,(quick and 5 or 3) do dials(phase-0.25*j,cursor,1) end
   for j=0,11 do dials(phase-1.5-0.1*j,data,1) end
   for j=0,11 do dials(phase-5-0.1*j,data,-1) end
   for j=0,(quick and 5 or 3) do dials(phase-7-0.25*j,cursor,-1) end
  end
  if math.floor(now*4)~=idx and mode~='rapid' then
   idx=math.floor(now*4)
   print('UI',now,w(40),w(60),w(64),w(24),w(66),w(levels))
  end
 end
 if heavy and now>=15 and now<36 then
  idx=idx+1
  cursor:set_value((idx*64)%256)
  data:set_value((idx*64)%256)
 end
 if mode~="stall" and mode~="quad" and math.floor(now*2)%2==0 then key:set_value(1) else key:clear_value() end
 local t=math.floor(now)
 if t>last then
  local frames=ram:read_u32(base+2)
  print(table.concat({'S',t,frames,frames-prev,w(18),w(20),w(22),w(60),w(64),w(40),w(24),(w(0xa00)-w(0xa02))%256,(frames-addr:read(0))%65536,(frames-addr:read(2))%262144},' '))
  last=t
  prev=frames
 end
end)
