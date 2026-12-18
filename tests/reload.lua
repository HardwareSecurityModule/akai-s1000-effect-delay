local m=manager.machine
local r=m.devices[":maincpu"].spaces.program
local key=m.ioport.ports[":KEY4"].fields["Disk / M"]
local base=0x3a640
local function version() return r:read_u16(28) end
local source
local function frames() return r:read_u32(base+2) end
local actions={}
local replacement=assert(io.open("replacement.hd","rb"))
replacement:seek("set",0x801c)
local target=string.unpack("<I2",replacement:read(2))
replacement:close()
local boot_count=0
local function at(t,f) actions[#actions+1]={t,f} end
at(11,function()
 source=version()
 assert(source>=0x456 and frames()>10000)
 key:set_value(1)
end)
at(13.6,function() key:clear_value() end)
at(14,function()
 assert(version()==source and frames()>100000,"short press rebooted")
 print("SHORT PASS")
 local d=assert(m.images[":scsi:5:harddisk:image"])
 assert(not d:load("replacement.hd"))
 assert(d.filename:match("replacement%.hd$"))
end)
at(16,function() key:set_value(1) end)
at(18.9,function() assert(version()==source,"early reboot") end)
at(19.4,function()
 assert(version()==0x428,"expected ROM boot")
 if target~=source then key:clear_value() end
end)
at(32,function()
 key:clear_value()
 assert(boot_count==2 and version()==target and frames()>50000,"disk reload failed")
 m.screens[":screen"]:snapshot("reload.png")
 print("RELOAD PASS",version(),frames())
end)
local i,last=1,-1
observer=emu.add_machine_frame_notifier(function()
 local now=m.time:as_double()
 if version()~=last then
  last=version()
  if last==0x428 then boot_count=boot_count+1 end
  print('BOOT',now,last)
 end
 local e=actions[i]
 if e and now>=e[1] then i=i+1;e[2]() end
end)
