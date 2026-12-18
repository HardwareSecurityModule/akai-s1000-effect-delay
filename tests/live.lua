local m=manager.machine
local ram=m.devices[":maincpu"].spaces.program
local tape=m.cassettes[":linein"]
local base=0x3a640
local function word(n) return ram:read_u16(base+n) end
local levels
-- Check the data-write spacing on the main display, excluding the meter.
local cmd,address,last_write,minimum,rows=0,0,nil,1,0
local boot,first,previous,spacing={},0,0,1
lcd_trace=m.devices[":maincpu"].spaces.io:install_write_tap(0x6000,0x6005,"LCD timing",function(port,data)
 if port==0x6004 then cmd=data
 elseif port==0x6000 then
  if cmd==10 then address=(address&0xff00)|data
  elseif cmd==11 then
   address=(address&255)|(data<<8)
   if m.time:as_double()>8 and address>=240 and address%30==0 then rows=rows+1 end
  elseif cmd==12 then
   local t=m.time:as_double()
   if ram:read_u16(28)>=0x45d and ram:read_u32(base+2)==0 then
    if address==0 then boot={};first=t;spacing=1
    elseif #boot>0 then spacing=math.min(spacing,t-previous) end
    if address==#boot then boot[#boot+1]=data&255 end
    previous=t
   end
   if t>8 and address>=240 and address<1920 then
    if last_write then minimum=math.min(minimum,t-last_write) end
    last_write=t
   end
   address=address+1
  end
 end
end)
mute_trace=m.devices[":maincpu"].spaces.io:install_write_tap(0x3004,0x3007,"mute",function(port,data)
 print("MUTE",port,data,ram:read_u32(base+2))
 if port==0x3006 and data==4 and ram:read_u16(28)>=0x45d then
  assert(#boot==1920,'incomplete startup LCD transfer: '..#boot)
  local f=assert(io.open('engine.bin','rb'))
  local screen=base+(ram:read_u16(28)>=0x460 and 0x2000 or f:seek('end')-1920-768)
  f:close()
  for i,v in ipairs(boot) do assert(v==ram:read_u8(screen+i-1),'LCD mismatch at '..i) end
  print('BOOT_PAINT',#boot,(previous-first)*1000,spacing*1e6)
  assert(spacing>=0.0001,'LCD pacing below 100 microseconds')
 end
end)
local actions={}
local function at(t,f) actions[#actions+1]={t,f} end
local function key(t,n)
 local field=m.ioport.ports[":KEY"..(n-1)].fields["F"..n.." / "..string.char(64+n)]
 at(t,function() field:set_value(1) end)
 at(t+0.15,function() field:clear_value() end)
end
at(11,function()
 print("LCD",minimum*1e6,rows)
 local file=assert(io.open("engine.bin","rb"))
 levels=assert(file:read("a"):find(string.char(130,0,206,0,71,1,7,2),1,true))-1+40
 file:close()
 print("STATE",ram:read_u32(32),ram:read_u16(28),ram:read_u32(0xf690+0x167d),ram:read_u32(base)); tape:load("input.wav")
 tape:play()
 tape.motor_state=true
 tape.speaker_state=true
 m.screens[":screen"]:snapshot("panel.png")
end)
local function turn(t,n,dir)
 local field=m.ioport.ports[":DIAL"..n].fields[n==1 and "Cursor" or "Data"]
 for i=1,4 do
  at(t+0.025*i,function() field:set_value((dir*i*64)%256) end)
 end
 at(t+0.13,function() print("DIAL",n,dir,word(40),word(8),word(12),m.ioport.ports[":DIAL"..n]:read()) end)
end
turn(11.01,1,1)
turn(11.16,2,-1)
turn(11.31,2,1)
turn(11.46,1,-1)
at(12.12,function() m.screens[":screen"]:snapshot("level.png") end)
key(12.35,6)
key(12.65,5)
key(13.05,4)
key(13.35,4)
key(14.15,7)
key(14.5,8)
key(15.2,2)
key(15.6,2)
key(16.1,3)
key(16.45,3)
key(17.1,1)
key(17.5,1)
at(27.12,function() m.screens[":screen"]:snapshot("right.png") end)
at(28.62,function() m.screens[":screen"]:snapshot("left.png") end)
at(39,function() m.screens[":screen"]:snapshot("sync.png") end)
for _,time in ipairs({12.12,27.12,28.62,44.2,44.6,45,45.4,47.4}) do
 at(time,function() print("LEVEL",time,word(levels),word(levels+2)) end)
end
table.sort(actions,function(a,b) return a[1]<b[1] end)
-- MAME's cassette routes one signal to both ADCs. Gate alternate input
-- pulses on CPU reads only for the isolation test after stereo is enabled.
gate=ram:install_read_tap(0x88f6,0xa8f5,"split",function(addr,data)
 local t=m.time:as_double()
 if t>=44 then
  if t<44.4 then return 1024 end
  if t<44.8 then return 8192 end
  if t<45.2 then return 0x8000 end
  return 0
 end
 if t>27 and (addr>=0x98f6)~=(math.floor((t-6.25)/1.5)%2==1) then return 0 end
end)
-- SMF files cannot carry raw MIDI clocks. Feed F8 at the ISR queue boundary.
local nextclock=35
local idx,last=1,0
test=emu.add_machine_frame_notifier(function()
 local t=m.time:as_double()
 if t>=nextclock and t<44 then
  local head=word(0xa00)
  ram:write_u8(base+0xa04+head,0xf8)
  ram:write_u16(base+0xa00,(head+1)%256)
  nextclock=nextclock+(t<39 and 0.5 or 0.75)/24
 end
 if t>=last+1 then
  last=last+1
  print("SEC",last,ram:read_u32(base+2),word(6),word(8),word(10),word(12),word(14),word(16),word(18),word(20),word(22),word(24),word(60),word(62),word(64),word(66),word(32),word(34),word(36),word(38),word(40),word(42),word(48),word(50),word(74))
 end
 local e=actions[idx]
 if e and t>=e[1] then e[2]();idx=idx+1 end
end)
