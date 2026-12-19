bits 16
cpu 186
; Cold takeover from IRQ 0 after the OS has initialised the peripherals.
; Dedicated disk OS. A DISK hold restarts the ROM boot path.
jmp short init
frames: dd 0
time: dw 250
kind: dw 3
filter: dw 25
%ifdef LEGACY_DEFAULTS
mix: dw 50
%else
mix: dw 100
%endif
stereo: dw 0
mask: dw 15
events: dw 0
buttons: dw 0
peak: dw 0
cursor: dw 0
offset: dw 0
keys: db 0
status: db 0
cc: db 255
dirty: db 0
width: dw 80
ratio: dw 150
sync: dw 0
division: dw 4
selected: dw 0
quarter: dw 11025
ticks: dw 0
stamp: dw 0
clocks: dw 0
spacing: dw 5512
queue: dw 0
repeat_at: dw 0
locked: dw 0
clock_hi: dw 0
%ifdef LEGACY_DEFAULTS
feedback: dw 0
%else
feedback: dw 30
%endif
modulation: dw 0
gain: dw 0
pending: dw 0
lastwarp: dw 0
last_update: dw 0
last_panel: dw 0
%ifdef VINTAGE
%define WET_BLOCK 8
%define WET_SPEED 1024
%else
%define WET_BLOCK 16
%define WET_SPEED 2048
%endif
speed: dw WET_SPEED
%macro output 2
 mov dx,%1
 mov ax,%2
 out dx,ax
%endmacro
init:
 cli
 mov ax,cs
 mov ds,ax
 xor ax,ax
 mov ss,ax
 mov sp,0x8800
 mov es,ax
 cld
 mov dx,0x8010
 mov al,0x60
 out dx,al
 ; Dedicated mode reclaims the old OS workspace for two PCM histories.
 mov ax,0x1000
 mov es,ax
 xor ax,ax
 xor di,di
 mov cx,0x8000
 rep stosw
 mov ax,0x2000
 mov es,ax
 xor ax,ax
 mov cx,0x8000
 rep stosw
 mov es,ax
 ; DMA 0 and 1 run at the board clock. Keep every other stereo frame.
 mov dx,0x3000
 out dx,al
 mov dx,0x800f
 in al,dx
 or al,3
 out dx,al
%assign ch 0
%rep 2
 mov dx,0x8001
 mov al,ch
 out dx,al
 mov dx,0x8006
 xor al,al
 out dx,al
 output 0x8004,0x88f6+ch*4096
 output 0x8002,2047
 mov dx,0x800a
 mov al,0x55
 out dx,al
%assign ch ch+1
%endrep
 ; Two 262144 word rings at 0x40000 and 0x80000.
 output 0x40e0,0
 output 0x40e8,1
 mov dx,0x40f0
 xor ax,ax
 xor cx,cx
.zero:
%ifdef MONO_IN
 times 15 out dx,ax
%else
 times 11 out dx,ax
%endif
 loop .zero
%ifdef BOOT_PAINT
 ; Both ADC DMA channels are masked and the outputs are still muted.
 ; Finish the frame before the meter can seek away or audio can defer it.
%ifdef GATE
 call init_gate
%endif
 call redraw
 mov cx,1920
.paint:
 push cx
 call lcd
 mov cx,100
.settle:
 loop .settle
 pop cx
 loop .paint
%endif
 mov dx,0x8001
 xor al,al
 out dx,al
 mov dx,0x800f
 in al,dx
 and al,0xfc
 out dx,al
 ; MIDI receiver, cursor and data encoder interrupts.
 mov word [es:0x24],rx
 mov [es:0x26],cs
 mov word [es:0x34],cursor_irq
 mov [es:0x36],cs
 mov word [es:0x38],data_irq
 mov [es:0x3a],cs
 mov dx,0x8012
 mov al,0x9d
 out dx,al
 sti
 call reposition
%ifdef BOOT_PAINT
 mov byte [refresh],0
%endif
 ; We take over before the stock startup reaches its hardware unmute.
 ; Keep the analogue outputs muted until the dry guard has filled.
.prime:
 call capture
 cmp word [frames],512
 jb .prime
 mov dx,0x3006
 mov al,4
 out dx,al
main:
 call capture
 cmp word [queue],128
%ifdef QUICK
 jbe .current
 ; Re-read DMA after copying the block before deferring all foreground work.
 call display_budget
 cmp ax,128
%endif
 ja main
.current:
%ifdef PRESSURE_TRIAL
 ; DMA can lap the writer without leaving a large modulo backlog. Cross-check
 ; against the independent dry read head after capture has caught up.
 mov ax,[frames]
 sub ax,[checked_at]
 cmp ax,256
 jb .aligned
 call check_gap
.aligned:
%endif
 call midi
%ifndef PACED_LCD
 call meter
 call lcd
%endif
 call warp
%ifdef PANEL_FIX
 ; One bounded panel poll after audio, before either LCD client.
 mov ax,[frames]
 sub ax,[last_panel]
 cmp ax,32
 jb .service
 mov ax,[frames]
 mov [last_panel],ax
 call wheels
 call panel
.service:
%endif
 call service
%ifdef PACED_LCD
%ifndef ELASTIC_LCD
 call display_budget
 ja .skip_display
%endif
 call meter
 call lcd
.skip_display:
%endif
%ifndef PANEL_FIX
 mov ax,[frames]
 sub ax,[last_panel]
 cmp ax,32
 jb main
 mov ax,[frames]
 mov [last_panel],ax
 call wheels
 call panel
%endif
 jmp main

capture:
 mov dx,0x8004
 in ax,dx
 sub ax,0x88f6
 sub ax,[offset]
 and ax,4095
 mov [queue],ax
 cmp ax,[peak]
 jbe .check
 mov [peak],ax
.check:
 cmp ax,72
 jb .done
%ifdef LEAN
 ; When two complete blocks are already available, use a single DMA
 ; snapshot for both. Never process more than two blocks per poll.
 cmp ax,136
 jb .copy
 call .copy
 sub word [queue],64
.copy:
%endif
 ; Both ADC channels have completed the block, with a four-frame guard.
 mov si,[offset]
%ifdef GATE
 call gate_input
%endif
 mov bx,[frames]
%macro process 1
%assign ch %1
%ifdef LEAN
%if ch=1
 ; Both mono dry voices use bank 1. Keep the wet history current, but
 ; stop feeding bank 2 only after reposition has routed both voices left.
 cmp word [stereo],0
 jne %%prime
 cmp byte [right_blocks],0
 je %%skip_dry
 jmp %%dry
%%prime:
 cmp byte [right_blocks],32
 jae %%dry
 inc byte [right_blocks]
 cmp byte [right_blocks],32
 jne %%dry
 or word [pending],2
%%dry:
%endif
%endif
 ; Independent dry path. Capture blocks are aligned and never straddle a bank.
 output 0x40e0,bx
 output 0x40e8,1+ch
 mov dx,0x40f0
%ifndef GATE
 mov cx,[max_in+ch*2]
%endif
%assign i 0
%rep 16
 mov ax,[es:si+0x88f6+ch*4096+i*4]
 out dx,ax
 ; Probe the raw ADC before mix/feedback, at uneven intervals to avoid
 ; sampling the same phase on periodic inputs. Unsigned magnitude includes -32768.
%ifndef GATE
%if i=0 || i=5 || i=9 || i=14
 test ax,ax
 jns short $+4
 neg ax
 cmp ax,cx
 jbe short $+4
 mov cx,ax
%endif
%endif
%assign i i+1
%endrep
%ifndef GATE
 mov [max_in+ch*2],cx
%endif
%%skip_dry:
%ifdef MONO_IN
 ; Only fetch long returns from sample RAM. The scratch slot in CPU
 ; history is consumed before the block replaces it with fresh output.
 mov ax,0x1000
 mov es,ax
%ifdef VINTAGE
 ; The wet CPU history byte offset equals the dry frame count.
 mov di,bx
%else
 mov di,bx
 shl di,1
%endif
 cmp word [spacing_hi],0
 jne %%fetch
 cmp word [spacing],32768
 jb %%near
%%fetch:
 call long_read
 mov bx,[frames]
%%near:
%ifdef VINTAGE
 ; Half-speed write pointer, including carry from the next 64K dry bank.
 mov ax,[frames+2]
 shr ax,1
 rcr bx,1
%endif
%endif
 output 0x40e0,bx
 mov dx,0x40e8
 mov ax,[frames+2]
%ifdef VINTAGE
 shr ax,1
%endif
%ifdef MONO_IN
 and ax,7
 add ax,8
 out dx,ax
 mov bx,di
 sub bx,[return_offset]
%else
 and ax,3
 add ax,4+4*ch
 out dx,ax
 mov ax,0x1000+ch*0x1000
 mov es,ax
 mov di,bx
 shl di,1
 mov bx,[spacing]
 shl bx,1
 neg bx
 add bx,di
%endif
 mov bp,[gain]
%ifdef PRESSURE_TRIAL
%if ch = 1
 ; Mono voices all read the left ring. Keep recording right for an input
 ; switch, but don't spend a second multiply per frame on an inaudible tail.
 cmp word [stereo],0
 jne %%both
 xor bp,bp
%%both:
%endif
%endif
 add si,0x88f6+ch*4096
%ifdef QUALITY
 ; The dry copy is already written. Capture the wet input independently,
 ; then feed its held values into the original, fixed-grid feedback loop.
 cmp word [quality],0
 je %%full
 call reduce_input
%%full:
%endif
%ifdef VINTAGE
 ; Keep dry untouched. Low-pass each pair before decimating the wet input.
 ; [1 2 1]/4, using signed, overflow-safe rounded averages. Carry the last
 ; odd sample across DMA blocks. Reuse the unused mono right silence slot.
 mov bx,[fir_previous]
%assign n 0
%rep 8
 mov ax,[ss:si+8*n+4]
 mov dx,ax
 sar ax,1
 sar bx,1
 adc ax,bx
 mov bx,[ss:si+8*n]
 sar bx,1
 sar ax,1
 adc ax,bx
 mov [ss:0xb900+4*n],ax
 mov bx,dx
%assign n n+1
%endrep
 mov [fir_previous],bx
 mov si,0xb900
 mov bx,di
 sub bx,[return_offset]
%endif
 mov dx,0x40f0
%ifdef LOOP_FILTER
 mov cx,[lowpass+ch*2]
%endif
 call block
%ifdef LOOP_FILTER
 mov [lowpass+ch*2],cx
%endif
 xor ax,ax
 mov es,ax
%ifdef GATE
 mov si,[input_offset]
%else
 mov si,[offset]
%endif
 mov bx,[frames]
%endmacro
 process 0
%ifndef MONO_IN
 process 1
%endif
 add word [offset],64
 and word [offset],4095
 add word [frames],16
 adc word [frames+2],0
.done:
 ret

%ifdef VINTAGE
fir_previous: dw 0
%endif
block:
%ifdef LOOP_FILTER
 or bp,bp
 jz .clear
 cmp word [pole],0
 jne filtered_block
.clear:
 xor cx,cx
%endif
 cmp bp,0x8000
 je .hold
 or bp,bp
 jz .clean
%assign i 0
%rep WET_BLOCK
 mov ax,[es:bx+i*2]
 imul bp
 add ax,ax
 adc dx,dx
 mov ax,[ss:si+i*4]
 add ax,dx
 jno short $+8 ; skip the six-byte saturation sequence
 mov ax,0x7fff
 adc ax,0
 mov dx,0x40f0
 stosw
 out dx,ax
%assign i i+1
%endrep
 ret
.hold:
%ifdef LIVE_UNITY
 ; Unity feedback still admits input. The signed sum must never wrap.
 mov cx,WET_BLOCK
.unity:
 mov ax,[es:bx]
 add ax,[ss:si]
 jno .store
 mov ax,0x7fff
 adc ax,0
.store:
 stosw
 out dx,ax
 add bx,2
 add si,4
 loop .unity
%else
%assign i 0
%rep 16
 mov ax,[es:bx+i*2]
 stosw
 out dx,ax
%assign i i+1
%endrep
%endif
 ret
.clean:
%ifdef QUALITY
 mov cx,16
.copy:
 mov ax,[ss:si]
 stosw
 out dx,ax
 add si,4
 loop .copy
 ret
%else
%assign i 0
%rep WET_BLOCK
 mov ax,[ss:si+i*4]
 stosw
 out dx,ax
%assign i i+1
%endrep
 ret
%endif


; The two dry voices read the live input behind a small guard. The eight
; wet voices read the history, indexed relative to the dry head.
reposition:
 mov ax,[time]
 mov bx,441
 mul bx
 mov bx,20
 div bx
%ifdef MONO_IN
 mov word [spacing_hi],0
%endif
 cmp word [sync],0
 je .set
 mov bx,[division]
 mov al,[units+bx]
 xor ah,ah
 mul word [quarter]
 mov bx,24
%ifdef MONO_IN
 ; 96 ticks at the slowest accepted clock fit in 17 bits.
 cmp dx,bx
 jb .divide
 sub dx,bx
 inc word [spacing_hi]
.divide:
 div bx
 cmp word [spacing_hi],0
 jne .align
 cmp ax,32768
 jb .set
.align:
 add ax,8
 adc word [spacing_hi],0
 and ax,0xfff0
%else
 div bx
 cmp ax,30870
 jbe .set
 mov ax,30870
%endif
.set:
%ifdef VINTAGE
 ; TIM, MIDI and the UI remain in dry frames. Feedback needs whole wet words.
 and ax,0xfffe
%endif
%ifdef MONO_IN
 mov word [return_offset],0
 cmp word [spacing_hi],0
 jne .long
 cmp ax,32768
 jae .long
 mov bx,ax
%ifndef VINTAGE
 shl bx,1
%endif
 mov [return_offset],bx
.long:
%endif
 mov [spacing],ax
 xor di,di
.next:
 mov si,di
 shr si,2
 mov ax,si
 mul word [spacing]
%ifdef MONO_IN
 cmp word [spacing_hi],0
 je .product
 add dx,si
.product:
%endif
 cmp word [kind],2
 jne .offset
 cmp si,2
 jne .offset
 mov ax,[spacing]
 mul word [ratio]
 mov bx,100
%ifdef MONO_IN
 cmp word [spacing_hi],0
 je .ratio
 add dx,[ratio]
.ratio:
 xor cx,cx
.high:
 cmp dx,bx
 jb .low
 sub dx,bx
 inc cx
 jmp .high
.low:
 div bx
 mov dx,cx
%else
 div bx
 xor dx,dx
%endif
.offset:
 mov cx,[frames]
 mov bx,[frames+2]
 sub cx,ax
 sbb bx,dx
 sub cx,384
 sbb bx,0
%ifdef MONO_IN
 ; Single 524288-frame wet history in the upper half of 2 MB.
 mov bp,8
%ifdef VINTAGE
 or si,si
 jz .dry_address
 shr bx,1
 rcr cx,1
.dry_address:
%endif
 and bx,7
 mov ax,8191
 or si,si
 jnz .large
 mov bp,1
%else
 mov bp,4
 test di,2
 jz .left
 cmp word [stereo],0
 je .left
%ifdef LEAN
 ; Do not point a dry voice into the previously idle bank until 512
 ; fresh frames cover the 384-frame read guard.
 or si,si
 jnz .ready
 cmp byte [right_blocks],32
 jb .left
.ready:
%endif
 mov bp,8
.left:
 and bx,3
 mov ax,4095
 or si,si
 jnz .large
 shr bp,2
%endif
 xor bx,bx
 mov ax,1023
.large:
 shl bp,10
 add ax,bp
 not ax
 mov dx,0x4360
 add dx,di
 out dx,ax
 mov dx,0x4080
 add dx,di
 xor ax,ax
 out dx,ax
 add dx,32
 mov ax,bp
 out dx,ax
 shl bx,10
 add bx,bp
 mov ax,cx
 shr ax,6
 or ax,bx
 mov dx,0x4020
 add dx,di
 out dx,ax
 mov dx,cx
 and dx,0x30
 shl dx,4
 add dx,0x4000
 add dx,di
 mov ax,cx
 shl ax,12
 out dx,ax
 mov dx,0x4040
 add dx,di
 mov ax,2048
%ifdef VINTAGE
 cmp di,4
 jb .pitch
 mov ax,WET_SPEED
.pitch:
%endif
 out dx,ax
 add di,2
 cmp di,20
 jb .next
%ifdef LEAN
 cmp word [stereo],0
 jne .keep
 mov byte [right_blocks],0
.keep:
%endif
 jmp update

; Bipolar triangle LFO on the wet voices only, about 1.35 Hz.
warp:
 mov ax,[frames]
 shr ax,7
 cmp ax,[lastwarp]
 je .done
 mov [lastwarp],ax
 and ax,127
 cmp ax,64
 jb .up
 neg ax
 add ax,127
.up:
 shl ax,1
 sub ax,63
 imul word [modulation]
 mov bx,524288/WET_SPEED
 idiv bx
 add ax,WET_SPEED
 cmp ax,[speed]
 je .done
 mov [speed],ax
 mov dx,0x4044
.loop:
 out dx,ax
 add dx,2
 cmp dx,0x4054
 jb .loop
.done:
 ret

counts: db 1,2,2,4
units: db 3,4,6,8,12,18,24
%ifdef SYNC_LFO
 db 48,96
%endif
update:
%ifdef LOOP_FILTER
%ifndef FINE
 call set_pole
%endif
%endif
 mov ax,[feedback]
 mov bx,32768
 mul bx
 mov bx,100
 div bx
 mov [gain],ax
%ifdef FINE
 call set_pole
%endif
 xor di,di
.pair:
 mov si,di
 shr si,2
 mov bx,32767
 mov ax,100
 sub ax,[mix]
 imul cx,ax,128
 or si,si
 jz .pan
 xor cx,cx
 mov bp,[kind]
 xor ax,ax
 mov al,[ds:counts+bp]
 cmp si,ax
 ja .pan
 mov ax,1
 mov cx,si
 dec cx
 shl ax,cl
 test [mask],ax
 mov ax,0
 jz .silent
 imul ax,[mix],80
 shr ax,cl
.silent:
 mov cx,ax
%ifndef LOOP_FILTER
 ; Each successive voice scales the previous coefficient by (100-filter)%.
 push cx
 mov cx,si
 mov bp,100
 sub bp,[filter]
.roll:
 mov ax,bx
 mul bp
 mov bx,100
 div bx
 mov bx,ax
 loop .roll
 pop cx
 cmp bx,500
 jae .pan
 mov bx,500
%endif
.pan:
 mov ax,0xff00
 cmp word [stereo],0
 jne .spread
 or si,si
 jnz .wetpan
 test di,2
 jz .route
 jmp .swap
.wetpan:
 test di,2
 jz .mono
 xor ax,ax
 jmp .route
.mono:
 imul ax,[width],255
 mov dx,100
 push bx
 mov bx,dx
 xor dx,dx
 div bx
 pop bx
 mov ah,255
 xor al,255
 test si,1
 jnz .route
 jmp .swap
.spread:
 imul ax,[width],127
 push bx
 mov bx,100
 xor dx,dx
 div bx
 pop bx
 or ax,ax
 jnz .nonzero
 mov ax,0x8080
 jmp .route
.nonzero:
 mov ah,128
 add ah,al
 mov al,255
 sub al,ah
 test di,2
 jz .route
.swap:
 xchg al,ah
.route:
 mov dx,0x5160
 add dx,di
 out dx,ax
 add dx,32
 mov ax,cx
 out dx,ax
 add dx,32
 mov ax,bx
 out dx,ax
 add dx,32
 out dx,ax
 add dx,32
 mov ax,cx
 out dx,ax
 add di,2
 cmp di,20
 jb .pair
 mov byte [refresh],1
 ret


scan: dw 0
%ifdef GATE
%ifdef QUALITY
fields: dw mix,kind,time,sync,feedback,ratio,width,filter,modulation,quality,division,threshold,depth,rate,shape
%else
fields: dw mix,kind,time,sync,feedback,ratio,width,filter,modulation,stereo,division,threshold,depth,rate,shape
%endif
%ifdef SYNC_LFO
 dw lfo_div
%endif
%ifdef QUALITY
limits: dw 100,3,1400,1,100,200,100,100,100,3,8,81,80,99,2
%elifdef MONO_IN
limits: dw 100,3,1400,1,100,200,100,100,100,0,8,81,80,99,2
%else
limits: dw 100,3,1400,1,100,200,100,100,100,1,6,81,80,99,2
%endif
%ifdef SYNC_LFO
 dw 8
%endif
mins: dw 0,0,25,0,0,25,0,0,0,0,0,0,0,1,0
%ifdef SYNC_LFO
 dw 0
%endif
steps: dw 5,1,25,1,5,5,5,1,5,1,1,1,1,1,1
%ifdef SYNC_LFO
 dw 1
%endif
%else
fields: dw mix,kind,time,sync,feedback,ratio,width,filter,modulation,stereo,division
limits: dw 100,3,1400,1,100,200,100,100,100,1,6
mins: dw 0,0,25,0,0,25,0,0,0,0,0
%ifdef PRECISE
steps: dw 5,1,1,1,5,5,5,5,5,1,1
%elifdef FINE
steps: dw 5,1,25,1,5,5,5,1,5,1,1
%elifdef LOOP_FILTER
steps: dw 5,1,25,1,5,5,5,25,5,1,1
%else
steps: dw 5,1,25,1,5,5,5,5,5,1,1
%endif
%endif
panel:
%ifdef ACCEL_TIME
 xor si,si
%endif
 mov bx,[scan]
 mov cx,bx
 mov ah,1
 shl ah,cl
 mov al,ah
 not al
 mov dx,0x2002
 out dx,al
 mov dx,0x2000
 in al,dx
%ifdef DISK_RELOAD
 cmp bx,4
 jne .not_disk
 call disk_key
.not_disk:
%endif
 inc word [scan]
 and word [scan],7
 test al,2
 jz .down
 not ah
 and [keys],ah
 ret
.down:
 test [keys],ah
 jz .new
 cmp bx,6
 jb .done
 mov ax,[frames]
 sub ax,[repeat_at]
 js .done
 mov ax,[frames]
 add ax,2205
 mov [repeat_at],ax
 jmp .change
.new:
 or [keys],ah
 inc word [buttons]
 mov ax,[frames]
 add ax,11025
 mov [repeat_at],ax
 cmp bx,4
 jae .select
 mov ax,1
 mov cx,bx
 shl ax,cl
 xor [mask],ax
 jmp level_request
.select:
 cmp bx,6
 jae .change
%ifdef QUICK
 mov si,[selected]
 cmp bx,5
 je .forward
 mov ax,[backward+si]
 jmp .ok
.forward:
 mov ax,[forward+si]
%else
 mov ax,2
 cmp bx,5
 je .move
%ifdef GATE
 mov ax,26
.move:
 add ax,[selected]
 cmp ax,28
 jb .ok
 sub ax,28
%else
 mov ax,18
.move:
 add ax,[selected]
 cmp ax,20
 jb .ok
 sub ax,20
%endif
%endif
.ok:
 mov [selected],ax
%ifdef ACCEL_TIME
 mov word [direction],0
%endif
%ifdef PRECISE
 mov byte [refresh],1
 ret
%elifdef RESPONSIVE
 ; Cursor motion never needs to reprogram the playback voices.
 mov byte [refresh],1
 ret
%elifdef LEAN
 ; service detects selection changes without a full field redraw.
 ret
%elifdef PANEL_FIX
 mov byte [refresh],1
 ret
%else
 jmp level_request
%endif
.done:
 ret
.change:
 mov di,bx
 mov bx,[selected]
%ifdef GATE
 cmp bx,20
 jb .normal
 add bx,2
 jmp .free
.normal:
%endif
 cmp bx,4
 jne .free
 cmp word [sync],0
 je .free
 mov bx,20
.free:
%ifdef SYNC_LFO
 call map_rate
%endif
%ifdef ACCEL_TIME
 call edit_step
%endif
 mov si,[fields+bx]
 mov ax,[si]
 cmp di,7
 je .plus
%ifdef ACCEL_TIME
 sub ax,cx
%else
 sub ax,[steps+bx]
%endif
 jnc .clamp
 xor ax,ax
 jmp .clamp
.plus:
%ifdef ACCEL_TIME
 add ax,cx
%else
 add ax,[steps+bx]
%endif
.clamp:
 cmp ax,[mins+bx]
 jae .max
 mov ax,[mins+bx]
.max:
 cmp ax,[limits+bx]
 jbe commit
 mov ax,[limits+bx]
commit:
%ifdef LOOP_FILTER
%ifndef FINE
 ; Show exactly the active response, including for MIDI sweeps.
 cmp bx,14
 jne .direct
 add ax,12
 mov cx,25
 xor dx,dx
 div cx
 imul ax,25
.direct:
%endif
%endif
 mov si,[fields+bx]
 cmp ax,[si]
 je .done
 mov [si],ax
%ifdef QUALITY
 cmp bx,18
 jne .ordinary
 ; Switch at a block boundary without moving the readers or erasing tails.
 mov byte [refresh],1
 mov word [remaining],0
 ret
.ordinary:
%endif
%ifdef SYNC_LFO
 cmp bx,6
 je sync_change
%endif
%ifdef GATE
 cmp bx,22
 jae gate_edit
%endif
 cmp bx,8
%ifdef ELASTIC_LCD
 je feedback_only
%else
 je .volume
%endif
 cmp bx,12
 je .volume
 cmp bx,14
%ifdef LOOP_FILTER
 je filter_only
%else
 je .volume
%endif
 cmp bx,16
 je .volume
 or bx,bx
 jnz .position
.volume:
%ifdef PRESSURE_TRIAL
 jmp level_request
%else
 jmp update
%endif
.position:
 jmp position_request
.done:
 ret

%ifdef RESPONSIVE
; Keep display scratch in the existing padding below the fixed MIDI FIFO.
%ifdef BOOT_PAINT
; Skip rows before the first recomposed tile. The initial start is zero.
mark_tile:
 lea dx,[di-screen]
 cmp dx,[body_start]
 jae .done
 mov [body_start],dx
.done:
 ret
%endif
old_fields: times 10 dw -1
old_selection: dw -1
old_taps: dw -1
; Compare one bounded span against the 0.9 shadow. ES must be zero on
; return for ADC reads. Stop on the first difference, even at the end.
find_change:
 mov cx,1920
 sub cx,bx
 cmp cx,24
 jbe .scan
 mov cx,24
.scan:
 push es
 push ds
 pop es
 lea si,[screen+bx]
 lea di,[previous_base+bx]
 repe cmpsb
 pop es
 je .equal
 dec si
.equal:
 lea bx,[si-screen]
 ret
%endif
%ifdef QUALITY
quality: dw 0
names_quality: db 'CLEAN TAPE VINTGRIME'
factors: dw 4,6,8,12
remaining: dw 0
held: dw 0
last_adc: dw 0
; Sample each 3rd, 4th or 6th ADC word with a two-word box filter.
; SI = next capture address, DX = current pair address. Hold when
; the next capture is in the future. Carry a straddling pair over wrap.
reduce_input:
 pusha
 mov bx,[quality]
 shl bx,1
 mov bx,[factors+bx]
 mov dx,si
 mov ax,[ss:si+62]
 xchg ax,[last_adc]
 cmp word [remaining],-2
 jne .inside
 mov bp,[ss:si]
 sar ax,1
 sar bp,1
 adc ax,bp
 add si,bx
 jmp .ready
.inside:
 mov ax,[held]
.ready:
 add si,[remaining]
 push es
 push ds
 push ss
 pop ds
 push ss
 pop es
 mov di,0xb900
 mov cx,16
.tick:
 cmp si,dx
 ja .hold
 mov ax,[si]
 mov bp,[si+2]
 sar ax,1
 sar bp,1
 adc ax,bp
 add si,bx
.hold:
 stosw
 add di,2
 add dx,4
 loop .tick
 pop ds
 pop es
 sub si,dx
 mov [remaining],si
 mov [held],ax
 popa
 mov si,0xb900
 ret
%endif
; IRQ 1 collects MIDI even while the display is being composed.
times 0xa00-($-$$) db 0
head: dw 0
tail: dw 0
fifo: times 256 db 0
%ifdef GATE
%include "gate.asm"
align 2,db 0
%endif
%ifdef LOOP_FILTER
%ifdef FINE
; Two feedback pairs share a filter setting. The first uses the nearest
; shift and the second compensates so the product of the poles is p^2.
; One pole per stereo side, updated on pairs of delayed samples.
; The fresh ADC and output remain at 22.05 kHz. A zero filter or zero
; gain takes the original 0.10 path and resets this channel's state.
lowpass: dw 0,0
pole: dw 0
coef: dw 0
second: dw 0
decay: dw 0
filter_only:
 mov byte [refresh],1
set_pole:
 mov ax,[filter]
 mov [pole],ax
 or ax,ax
 jz .done
 ; Switch shifts close to the geometric midpoint between the two poles.
 add ax,15
 mov bx,25
 xor dx,dx
 div bx
 or ax,ax
 jnz .ok
 inc ax
.ok:
 mov [pole],ax
 mov cx,ax
 mov ax,[gain]
 dec cx
 shr ax,cl
 cmp ax,32768
 adc ax,-1
 mov [coef],ax
 inc cx
 mov ax,32768
 shr ax,cl
 mov bx,32768
 sub bx,ax
 ; The first shift has a minimum pole of 0.5. Keep the partner above
 ; 0.25 to avoid a nearly unfiltered alternate pair at light settings.
 ; Below 25% interpolate p from ~0.36 to 0.5. Zero is exact bypass.
 mov ax,[filter]
 cmp ax,25
 jae .octave
 imul ax,184
 add ax,11784
 jmp .partner
.octave:
 ; p = 1-2^(-filter/25). Only store one octave of the curve.
 xor dx,dx
 push bx
 mov bx,25
 div bx
 pop bx
 mov cx,ax
 mov si,dx
 shl si,1
 mov ax,[curve+si]
 shr ax,cl
 neg ax
 add ax,32768
.partner:
 mul ax
 div bx
 mov [decay],ax
 neg ax
 add ax,32768
 mul word [gain]
 add ax,ax
 adc dx,dx
 mov [second],dx
.done:
 ret
curve: incbin "curve.bin"
filtered_block:
 xchg bp,cx
 mov cx,[pole]
%assign i 0
.next:
%ifdef GATE
%assign pairs WET_BLOCK/2
%else
%assign pairs 4
%endif
%rep pairs
 ; Split the sum before averaging to avoid signed overflow.
 mov ax,[es:bx+i*4]
 sar ax,1
 mov dx,[es:bx+i*4+2]
 sar dx,1
 adc ax,dx
%if i % 2 = 0
 imul word [coef]
 mov ax,bp
 sar ax,cl
 sub bp,ax
 add bp,dx
%else
 imul word [second]
 add ax,ax
 adc dx,dx
 mov ax,bp
 mov bp,dx
 imul word [decay]
 add ax,ax
 adc dx,dx
 add bp,dx
%endif
 ; Saturate each new input independently after the return is filtered.
%assign j 0
%rep 2
 mov ax,[ss:si+i*8+j*4]
 add ax,bp
 jno short $+8
 mov ax,0x7fff
 adc ax,0
%ifdef GATE
%if j=0
 mov dx,0x40f0
%endif
%else
 mov dx,0x40f0
%endif
 stosw
 out dx,ax
%assign j j+1
%endrep
%assign i i+1
%endrep
%ifndef GATE
 add bx,16
 add si,32
 test di,31
 jnz .next
%endif
 mov cx,bp
 ret
%else
; One pole per stereo side, updated on pairs of delayed samples.
; The fresh ADC and output remain at 22.05 kHz. A zero filter or zero
; gain takes the original 0.10 path and resets this channel's state.
lowpass: dw 0,0
pole: dw 0
coef: dw 0
filter_only:
 mov byte [refresh],1
set_pole:
 mov ax,[filter]
 add ax,24
 mov bx,25
 xor dx,dx
 div bx
 mov [pole],ax
 ret
filtered_block:
 ; For shift n use y += floor(avg * gain / 2^n) - floor(y / 2^n).
 ; Fold the shift into the Q15 gain once per block. Limit positive
 ; unity to 32767 for signed IMUL when n=1.
 xchg bp,cx
 mov ax,cx
 mov cx,[pole]
 dec cx
 shr ax,cl
 cmp ax,32768
 adc ax,-1
 mov [coef],ax
 inc cx
%assign i 0
.next:
%rep 4
 ; Split the sum before averaging to avoid signed overflow.
 mov ax,[es:bx+i*4]
 sar ax,1
 mov dx,[es:bx+i*4+2]
 sar dx,1
 adc ax,dx
 imul word [coef]
 mov ax,bp
 sar ax,cl
 sub bp,ax
 add bp,dx
 ; Saturate each new input independently after the return is filtered.
%assign j 0
%rep 2
 mov ax,[ss:si+i*8+j*4]
 add ax,bp
 jno short $+8
 mov ax,0x7fff
 adc ax,0
 mov dx,0x40f0
 stosw
 out dx,ax
%assign j j+1
%endrep
%assign i i+1
%endrep
 add bx,16
 add si,32
 test di,31
 jnz .next
 mov cx,bp
 ret
%endif
%endif
rx:
 push ax
 push dx
 push bx
 mov dx,0x8022
 in al,dx
 test al,2
 jz .eoi
 mov dx,0x8020
 in al,dx
 mov bx,[cs:head]
 mov [cs:fifo+bx],al
 inc bl
 cmp bx,[cs:tail]
 je .eoi
 mov [cs:head],bx
.eoi:
 mov dx,0x8010
 mov al,0x61
 out dx,al
 pop bx
 pop dx
 pop ax
 iret
midi:
 mov bx,[tail]
 cmp bx,[head]
 je .done
 mov al,[fifo+bx]
 inc bl
 mov [tail],bx
 cmp al,0xf8
 je clock
 cmp al,0xfa
 jne .status
%ifdef SYNC_LFO
 mov word [next_pulse],0
%endif
 mov word [ticks],0
 ret
.status:
 cmp al,0xf8
 jae .done
 test al,128
 jz .data
 and al,0xf0
 mov [status],al
 mov byte [cc],255
 ret
.data:
 cmp byte [status],0xb0
 jne .done
 cmp byte [cc],255
 jne .value
 mov [cc],al
 ret
.value:
 mov dl,[cc]
 mov byte [cc],255
 xor ah,ah
 inc word [events]
%ifdef GATE
 mov bx,14
%else
 mov bx,10
%endif
.find:
 cmp dl,[ccmap+bx]
 je .found
 dec bx
 jns .find
.done:
 ret
.found:
 shl bx,1
%ifdef SYNC_LFO
 call map_rate
%endif
 mov dx,[limits+bx]
 sub dx,[mins+bx]
 mul dx
 add ax,63
 adc dx,0
 mov cx,127
 div cx
 add ax,[mins+bx]
 jmp commit
%ifdef QUALITY
ccmap: db 91,13,12,14,15,16,17,74,1,24,19
%else
ccmap: db 91,13,12,14,15,16,17,74,1,18,19
%endif
%ifdef GATE
 db 20,21,22,23
%endif

clock:
%ifdef SYNC_LFO
 cmp word [sync],0
 je .delay
 call pulse_lfo
.delay:
%endif
 inc word [clocks]
 mov ax,[frames]
 cmp word [ticks],0
 je .start
 inc word [ticks]
 cmp word [ticks],25
 jb .done
 mov dx,ax
 sub ax,[stamp]
 mov [stamp],dx
 mov word [ticks],1
 cmp ax,4400
 jb .done
 cmp ax,30870
 ja .done
 mov word [locked],1
 mov dx,ax
 sub dx,[quarter]
 add dx,32
 cmp dx,64
 jbe .done
 mov [quarter],ax
 cmp word [sync],0
 je .done
%ifdef AUDIO_LFO
 call set_clock_step
%endif
 jmp reposition
.start:
 mov [stamp],ax
 mov word [ticks],1
.done:
 ret

; Coalesce CC sweeps and refresh only when the DMA queue has drained.
%ifdef ACCEL_TIME
direction: dw 0
detent: dd 0
edit_step:
 mov cx,[steps+bx]
%ifdef GATE
 cmp bx,22
 jb .original
 cmp bx,28
 jb .accelerate
 ret
.original:
%endif
%ifdef FINE
 cmp bx,14
 je .accelerate
%endif
 cmp bx,4
 jne .done
.accelerate:
 ; Only DATA detents accelerate. S7/S8 retain the build's fixed step.
 cmp si,data_steps
 jne .reset
%ifndef PRECISE
 mov cx,1
%endif
 mov ax,[frames]
 mov dx,[frames+2]
 xchg ax,[detent]
 xchg dx,[detent+2]
 cmp di,[direction]
 mov [direction],di
 jne .done
 mov si,[frames]
 sub si,ax
 mov ax,[frames+2]
 sbb ax,dx
 jnz .done
 cmp si,3638
 jae .done
 mov cx,5
 cmp si,1985
 jae .done
 mov cx,25
.done:
 ret
.reset:
 mov word [direction],0
 ret
%endif
%ifdef DISK_RELOAD
; DISK and S5 share a scan column. Ignore a key held through startup,
; then require three uninterrupted seconds measured on the audio clock.
disk_state: db 0
disk_since: dd 0
disk_key:
 test al,1
 jz .held
 mov byte [disk_state],1
 ret
.held:
 cmp byte [disk_state],0
 je .done
 push ax
 mov ax,[frames]
 mov dx,[frames+2]
 cmp byte [disk_state],2
 je .elapsed
 mov [disk_since],ax
 mov [disk_since+2],dx
 mov byte [disk_state],2
 jmp .restore
.elapsed:
 sub ax,[disk_since]
 sbb dx,[disk_since+2]
 cmp dx,1
 jb .restore
 ja restart_rom
 cmp ax,3*22050-65536
 jae restart_rom
.restore:
 pop ax
.done:
 ret

restart_rom:
 cli
 mov dx,0x3004
 xor al,al
 out dx,al
 mov dx,0x800f
 in al,dx
 or al,3
 out dx,al
 ; Silence all ten delay voices before the boot ROM releases mute.
 mov dx,0x5160
 xor ax,ax
 mov cx,10
.quiet:
 out dx,ax
 add dx,2
 loop .quiet
 jmp 0xf000:0xfff0
%endif
%ifdef ELASTIC_LCD
; Feedback is a CPU gain. No need to rewrite ten hardware voices.
feedback_only:
 mov bx,32768
 mul bx
 mov bx,100
 div bx
 mov [gain],ax
%ifdef FINE
 call set_pole
%endif
 mov byte [refresh],1
 ret
%endif
%ifdef PRESSURE_TRIAL
%ifdef LEAN
right_blocks: db 0
%endif
checked_at: dw 0
rescues: dw 0
check_gap:
 mov bx,[frames]
 mov [checked_at],bx
 mov dx,0x4020
 in ax,dx
 shl ax,6
 sub bx,ax
 ; Port reports the beginning of a 64-word cell. Allow ample jitter
 ; either side of the 384-frame target. A negative distance wraps high.
 sub bx,128
 cmp bx,640
 jbe .ok
 inc word [rescues]
 jmp reposition
.ok:
 ret
%endif
level_request:
 or word [pending],1
 ret
position_request:
 or word [pending],2
 ret
refresh: db 0
drawn: dw 0
%ifdef PACED_LCD
; Read the current DMA position after processing controls, not the stale
; pre-transfer queue size. Defer cosmetic work when capture is behind.
display_budget:
 mov dx,0x8004
 in ax,dx
 sub ax,0x88f6
 sub ax,[offset]
 and ax,4095
 cmp ax,104
 ret
%endif
service:
 cmp word [pending],0
 jne .pending
%ifdef QUICK
 cmp byte [dirty],0
 jne .normal
 mov bx,[selected]
 cmp bx,[last_field]
 jne move_arrow
.normal:
%endif
 cmp byte [refresh],0
 je .done
 cmp byte [dirty],0
 jne .done
 mov ax,[frames]
 sub ax,[drawn]
%ifdef PRECISE
 cmp ax,1103
%elifdef RESPONSIVE
 cmp ax,1103
%elifdef GATE
 cmp ax,1654
%else
 cmp ax,4410
%endif
 jb .done
%ifdef PACED_LCD
%ifndef ELASTIC_LCD
 call display_budget
 ja .done
%endif
%endif
 mov ax,[frames]
 mov [drawn],ax
 mov byte [refresh],0
 jmp redraw
.pending:
 mov ax,[frames]
 sub ax,[last_update]
%ifdef PRECISE
 cmp ax,1103
%else
 cmp ax,2205
%endif
 jb .done
 mov dx,0x8004
 in ax,dx
 sub ax,0x88f6
 sub ax,[offset]
 and ax,4095
 cmp ax,128
%ifdef EDIT_RETRY
 ; Returning through the whole foreground loop here can recreate the
 ; same backlog indefinitely. Service DMA directly before retrying.
 ; Limit work so a saturated engine can still run its gap recovery.
 jbe .apply
 mov cx,8
.catch_up:
 push cx
 call capture
 pop cx
 cmp word [queue],128
%ifdef LEAN
 jbe .apply
 call display_budget
 cmp ax,128
%endif
 jbe .apply
 loop .catch_up
 ret
.apply:
%else
 ja .done
%endif
 mov ax,[frames]
 mov [last_update],ax
 xor ax,ax
 xchg ax,[pending]
 test ax,2
 jnz .move
 jmp update
.move:
 jmp reposition
.done:
 ret


%ifndef SYNC_LFO
types: db 'SINGLEDUAL  RATIO QUAD  '
notes: db '1/32  1/16T 1/16  1/8T  1/8   1/8.  1/4   '
modes: db 'MONO  STEREO'
clockscreen: db 'FREE  CLOCK '
%endif
%ifdef PRECISE
; Word offsets for changed pixels only. At most one entry per framebuffer
; byte. 3a64:3000..3eff is outside both the image and the previous frame.
%define changes 0x3000
queued: dw 0
sent: dw 0
old_selection: dw -1
old_fields: times 10 dw -1
old_taps: dw -1
put_byte:
 cmp [di],al
 je .done
 mov [di],al
 cmp byte [painted],0
 je .done
 push si
 mov si,[queued]
 sub di,screen
 mov [changes+si],di
 add di,screen
 add word [queued],2
 pop si
.done:
 ret
highlight:
 pusha
 mov cx,8
.row:
 test cx,1
 jnz .go
 pusha
 call capture
 popa
.go:
 mov si,8
.cell:
 mov al,[di]
 not al
 call put_byte
 inc di
 dec si
 jnz .cell
 add di,22
 loop .row
 popa
 ret
%endif
%ifdef WHITE_LABEL
; Toggle only the outgoing and incoming labels in the existing framebuffer.
; The 0.9 LCD scanner still decides when each changed byte is sent.
shown_label: dw -1
%endif
redraw:
%ifdef GATE
 mov word [body_end],0
 call draw_fields
 mov al,[mask]
 mov ah,[kind]
 cmp ax,[shown_taps]
 je .ready
 mov [shown_taps],ax
%else
%ifdef PRECISE
 mov word [queued],0
 mov word [sent],0
%endif
 mov di,screen+9*30
 xor bx,bx
.field:
%ifdef BOOT_PAINT
 cmp byte [painted],0
 je .boot
%endif
 pusha
%ifdef PRECISE
 ; A cold paint or a large highlight change can span several ADC blocks.
 ; Drain the same backlog as the main loop before composing another field.
.drain:
 call capture
 cmp word [queue],128
 ja .drain
%else
 call capture
%endif
 popa
.boot:
%ifdef PRECISE
 mov ax,[old_selection]
 cmp ax,[selected]
 je .value
 cmp ax,bx
 je .toggle
 cmp bx,[selected]
 jne .value
.toggle:
 call highlight
.value:
 add di,8
 mov si,[fields+bx]
 mov ax,[si]
 cmp bx,4
 jne .cached
 cmp word [sync],0
 je .cached
 mov ax,[division]
 or ax,0x8000
.cached:
 cmp ax,[old_fields+bx]
 je .advance
 mov [old_fields+bx],ax
%else
%ifdef WHITE_LABEL
 mov ax,[shown_label]
 cmp ax,[selected]
 je .plain
 cmp ax,bx
 je .invert
 cmp bx,[selected]
 jne .plain
.invert:
 pusha
 mov cx,8
.stripe:
 not word [di]
 not word [di+2]
 not word [di+4]
 not word [di+6]
 add di,30
 loop .stripe
 popa
.plain:
%else
%ifdef RESPONSIVE
 cmp bx,[selected]
 je .marker_needed
 cmp bx,[old_selection]
 jne .skip_marker
.marker_needed:
%endif
 mov al,' '
 cmp bx,[selected]
 jne .marker
 mov al,'>'
.marker:
 call tile
.skip_marker:
%endif
 add di,8
 mov si,[fields+bx]
 mov ax,[si]
%ifdef RESPONSIVE
 cmp bx,4
 jne .cache
 cmp word [sync],0
 je .cache
 mov ax,[division]
 or ax,0x8000
.cache:
 cmp ax,[old_fields+bx]
 je .advance
 mov [old_fields+bx],ax
%endif
%endif
 cmp bx,2
 jne .time
 mov si,types
 jmp .label
.time:
 cmp bx,4
 jne .sync
 cmp word [sync],0
 je .ms
 mov ax,[division]
 mov si,notes
 jmp .label
.sync:
 cmp bx,6
 jne .input
 mov si,clockscreen
 jmp .label
.input:
 cmp bx,18
 jne .percent
 mov si,modes
.label:
 imul ax,6
 add si,ax
 mov cx,6
.char:
 lodsb
 call tile
 inc di
 loop .char
 sub di,6
 jmp .advance
.percent:
 push ax
 mov al,'%'
 jmp .suffix
.ms:
 push ax
 mov al,'M'
.suffix:
 add di,4
 call tile
 inc di
 cmp al,'M'
 mov al,' '
 jne .units
 mov al,'S'
.units:
 call tile
 sub di,2
 pop ax
 mov cx,4
.num:
 xor dx,dx
 mov si,10
 div si
 push ax
 or ax,dx
 jnz .number
 cmp cx,4
 je .number
 mov al,' '
 jmp .digit
.number:
 mov al,dl
 add al,48
.digit:
 call tile
 pop ax
 dec di
 loop .num
 inc di
.advance:
 add di,7
 add bx,2
 test bx,2
 jnz .next
 add di,240
.next:
 cmp bx,20
 jb .field
%ifdef WHITE_LABEL
 mov ax,[selected]
 mov [shown_label],ax
%endif
%ifdef RESPONSIVE
 mov ax,[selected]
 mov [old_selection],ax
 mov al,[mask]
 mov ah,[kind]
 cmp ax,[old_taps]
 je .ready
 mov [old_taps],ax
%elifdef PRECISE
 mov ax,[selected]
 mov [old_selection],ax
 mov al,[mask]
 mov ah,[kind]
 cmp ax,[old_taps]
 je .ready
 mov [old_taps],ax
%endif
%endif
 mov di,screen+56*30+1
 mov bx,[kind]
 xor cx,cx
 mov cl,[counts+bx]
 mov bx,1
.taps:
 mov al,' '
 or cx,cx
 jz .inactive
 dec cx
 mov al,'-'
 test [mask],bx
 jz .inactive
 mov al,'+'
.inactive:
 call tile
 shl bx,1
 add di,4
 cmp bx,16
 jb .taps
.ready:
%ifdef GATE
 cmp word [body_end],0
 je .empty
%endif
 mov ax,[body_start]
 mov [cursor],ax
%ifdef PACED_LCD
 mov [row_start],ax
%endif
%ifdef PANEL_FIX
%ifdef GATE
 mov word [body_start],1680
%else
 mov word [body_start],240
%endif
%elifdef BOOT_PAINT
 mov word [body_start],1680
%else
 mov word [body_start],240
%endif
 mov byte [dirty],1
.empty:
 ret
tile:
 pusha
%ifdef GATE
 lea dx,[di-screen]
 cmp dx,[body_start]
 jae .known
 mov [body_start],dx
.known:
 add dx,211
 cmp dx,[body_end]
 jbe .extent
 mov [body_end],dx
.extent:
%endif
%ifdef BOOT_PAINT
%ifdef RESPONSIVE
 call mark_tile
%endif
%endif
 xor ah,ah
 sub ax,32
 imul si,ax,8
 mov cx,8
.row:
 mov al,[tiles+si]
%ifdef PRECISE
 call put_byte
%else
 mov [di],al
%endif
 inc si
 add di,30
 loop .row
 popa
 ret
; The 4.40 handlers sample PPI A bits 5 and 7 on IRQ5 and IRQ6.
; Store detents only. All parameter work stays in the foreground.
%macro wheel_irq 3
%1:
 push ax
 push dx
 mov dx,0x2000
 in al,dx
 mov ah,1
 test al,%2
 jnz %%positive
 neg ah
%%positive:
 add [cs:%3],ah
 mov dx,0x8010
 mov al,0x65
%if %2 = 0x80
 inc al
%endif
 out dx,al
 pop dx
 pop ax
 iret
%endmacro
wheel_irq cursor_irq,0x20,cursor_steps
wheel_irq data_irq,0x80,data_steps
cursor_steps: db 0
data_steps: db 0
wheels:
 mov si,cursor_steps
 mov bx,4
 cmp byte [si],0
 jne .step
 inc si
 mov bx,6
 cmp byte [si],0
 je .done
.step:
 js .negative
 dec byte [si]
 inc bx
 jmp panel.select
.negative:
 inc byte [si]
 jmp panel.select
.done:
 ret
body_start: dw 0
%ifdef GATE
body_end: dw 0
shown_taps: dw -1
%endif
; 18 steps, approximately -48 to -1 dBFS. Fast attack, one segment
; of release per 80 ms. A near-full-scale hit holds the end mark.
thresholds: dw 130,206,327,519,823,1305,2068,2920,4125,5827,8231,11627,14637,18427,20675,23198,26029,29205
max_in: dw 0,0
bars: dw 0,0
hold_in: dw 0,0
meter_time: dw 0
meter_row: dw 0
meter:
%ifdef LEAN
 ; Never restart a partially transmitted meter when the loop is busy.
 cmp word [meter_row],0
 jne .done
%endif
%ifdef PANEL_FIX
 ; Finish an in-progress meter transfer, then give the parameter
 ; scanner uninterrupted passes until this small redraw has finished.
 cmp byte [dirty],0
%ifdef QUICK
 je .meter_due
 mov ax,[frames]
 sub ax,[meter_time]
 cmp ax,5292
 jb .done
.meter_due:
%else
 jne .done
%endif
%endif
 mov ax,[frames]
 sub ax,[meter_time]
 cmp ax,1764
 jb .done
 mov ax,[frames]
 mov [meter_time],ax
 mov si,2
.channel:
 xor ax,ax
 xchg ax,[max_in+si]
 xor bx,bx
.level:
 cmp ax,[thresholds+bx]
 jb .fall
 add bx,2
 cmp bx,36
 jb .level
 mov word [hold_in+si],8
.fall:
 shr bx,1
 cmp bx,[bars+si]
 jae .set
 mov bx,[bars+si]
 dec bx
.set:
 mov [bars+si],bx
 cmp word [hold_in+si],0
 je .next
 dec word [hold_in+si]
.next:
 sub si,2
 jns .channel
%ifdef AUDIO_LFO
 ; Snapshot once per sweep. Reuse the unused second meter channel
 ; for a gate-open strip below the raw input, no extra LCD transfers.
 mov ax,[bars]
 cmp word [input_offset],0xa900-0x88f6
 jne .open
 xor ax,ax
.open:
 mov [bars+2],ax
%endif
 mov word [meter_row],1
.done:
 ret

; Give the header its own short LCD transfers so a meter refresh never
; restarts the much longer parameter redraw.
meter_line:
 mov si,0
%ifdef AUDIO_LFO
 cmp bx,4
%else
 cmp word [stereo],0
 je .paint
 cmp bx,3
%endif
 je .blank
 jb .paint
 mov si,2
.paint:
 mov cx,[bars+si]
 jmp .start
.blank:
 xor cx,cx
.start:
 imul bx,30
 add bx,12
 call seek
 xor di,di
.cell:
 mov ah,0xff
 cmp di,cx
 jae .empty
 mov ah,0x81
.empty:
 cmp di,17
 jne .send
 cmp word [hold_in+si],0
 je .send
 mov ah,0
.send:
 mov dx,0x6004
 mov al,12
 out dx,al
 mov dx,0x6000
 mov al,ah
 out dx,al
 inc di
 cmp di,18
 jb .cell
 inc word [meter_row]
 cmp word [meter_row],7
 jb .return
 mov word [meter_row],0
 mov bx,[cursor]
 call seek
.return:
 ret
%ifdef PACED_LCD
row_start: dw 0
%endif
%ifdef ELASTIC_LCD
; Snapshot in unused CPU RAM at 3a64:2800. Always paint all bytes once.
%define previous 0x2800
previous_base equ previous
painted: db 0
%endif
lcd:
 mov bx,[meter_row]
 or bx,bx
 jnz meter_line
 cmp byte [dirty],0
 je .done
 mov bx,[cursor]
%ifdef QUICK
 cmp byte [arrow_left],0
 jne arrow_byte
%endif
%ifdef ELASTIC_LCD
%ifndef PRECISE
 ; Capture always runs first, with the main loop skipping the UI if behind.
 ; Only compare up to 12 bytes and send at most one changed byte per pass.
%endif
 cmp byte [painted],0
 je .initial
%ifdef PRECISE
 mov si,[sent]
 cmp si,[queued]
 jae .finished
 mov bx,[changes+si]
 add word [sent],2
 call seek
 jmp .write
%elifdef RESPONSIVE
 call find_change
 jne .changed
 cmp bx,1920
 jae .finished
 mov [cursor],bx
 ret
.changed:
 mov [cursor],bx
 call seek
 jmp .write
%else
 mov cx,12
.compare:
%ifdef GATE
 cmp bx,[body_end]
 jae .finished
%endif
 mov al,[screen+bx]
 cmp al,[previous+bx]
 jne .changed
 inc bx
 cmp bx,1920
 jae .finished
 loop .compare
 mov [cursor],bx
 ret
.changed:
 mov [cursor],bx
 call seek
 jmp .write
%endif
.initial:
%endif
%ifdef PACED_LCD
 ; Use one data byte per pass as in 0.2. Re-anchor every 240-pixel
 ; scanline so a missed controller write cannot shift later rows.
 cmp bx,[row_start]
 jne .write
 add word [row_start],30
 call seek
%else
%ifdef PRESSURE_TRIAL
 ; Bound the cost of an LCD burst and avoid a full main-loop trip per byte.
 mov cx,8
%endif
 or bx,bx
 jz .seek
 cmp bx,240
 jne .write
.seek:
 call seek
 jmp .write
%endif
.write:
 mov dx,0x6004
 mov al,12
 out dx,al
 mov dx,0x6000
 mov al,[screen+bx]
 out dx,al
%ifdef ELASTIC_LCD
 mov [previous+bx],al
%endif
%ifdef PACED_LCD
 inc word [cursor]
%else
%ifdef PRESSURE_TRIAL
 inc bx
 loop .write
 mov [cursor],bx
%else
 inc word [cursor]
%endif
%endif
 cmp word [cursor],1920
 jb .done
%ifdef ELASTIC_LCD
.finished:
 mov word [cursor],1920
 mov byte [painted],1
%endif
 mov byte [dirty],0
.done:
 ret
seek:
 mov dx,0x6004
 mov al,10
 out dx,al
 mov dx,0x6000
 mov al,bl
 out dx,al
 mov dx,0x6004
 mov al,11
 out dx,al
 mov dx,0x6000
 mov al,bh
 out dx,al
 ret
%ifdef GATE
screen equ 0x2000
%else
screen: incbin "screen.bin"
%endif
%ifdef MONO_IN
spacing_hi: dw 0
return_offset: dw 0
long_read:
 mov ax,bx
 mov bx,[frames+2]
 sub ax,[spacing]
 sbb bx,[spacing_hi]
%ifdef VINTAGE
 shr bx,1
 rcr ax,1
%endif
 and bx,7
 add bx,8
 mov dx,0x40e0
 out dx,ax
 add dx,8
 mov ax,bx
 out dx,ax
 add dx,8
 push di
 mov cx,WET_BLOCK
 rep insw
 pop di
 ret
%endif
%ifdef AUDIO_LFO
; No glyphs above ASCII Z are used.
tiles: incbin "tiles.bin",0,59*8
%else
tiles: incbin "tiles.bin"
%endif
