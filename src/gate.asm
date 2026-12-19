; Gate controls live after the MIDI FIFO. Threshold index 0 bypasses,
; 1..81 represent -80..0 dBFS. Rate is in tenths of a hertz.
%ifdef SYNC_LFO
threshold: dw 1
%else
threshold: dw 0
%endif
depth: dw 0
rate: dw 20
shape: dw 0
input_offset: dw 0
gate_hold: dw 0
%ifdef SYNC_LFO
gate_limit: dw 4
%else
gate_limit: dw 0
%endif
phase: dw 0
random_state: dw 0x61a7
db_table: incbin "db.bin"
sine: incbin "sine.bin"

init_gate:
 ; Silent input blocks for the existing ADC read paths (SS and ES zero).
 xor ax,ax
 mov di,0xa900
 mov cx,32
 rep stosw
 mov di,0xb900
 mov cx,32
 rep stosw
 push es
 push ds
 pop es
 mov di,screen
 mov cx,960
 rep stosw
 pop es
 mov si,labels
 mov bx,row_offsets
.row:
 mov di,[bx]
 mov cx,30
.char:
 lodsb
 call tile
 inc di
 loop .char
 add bx,2
 cmp bx,row_offsets+14
 jb .row
 mov di,screen
 mov cx,120
.inverse:
 not word [di]
 add di,2
 loop .inverse
 mov word [body_start],0
 ret

%ifdef SYNC_LFO
; One waveform cycle per note.
lfo_div: dw 6 ; quarter note, independent of the delay division
map_rate:
 cmp bx,26
 jne .done
 cmp word [sync],0
 je .done
 mov bx,30
.done:
 ret
sync_change:
 call position_request
 mov bx,30
 jmp gate_edit
next_pulse: dw 0
clock_life: db 0
%ifdef AUDIO_LFO
; Use the same measured quarter as the delay. Q16 phase per 128
; audio frames = 65536 * 128 * 24 / quarter / clocks per cycle.
clock_step: dw 0
set_clock_step:
 mov dx,3072
 xor ax,ax
 div word [quarter]
 mov bx,[lfo_div]
 xor cx,cx
 mov cl,[units+bx]
 xor dx,dx
 div cx
 shl dx,1
 cmp dx,cx
 jb .save
 inc ax
.save:
 mov [clock_step],ax
 ret

; The clock only anchors the cycle. The gate keeps moving between
; pulses and during transport pauses, even before the first clock.
pulse_lfo:
 mov byte [clock_life],86
 mov bx,[lfo_div]
 mov al,[units+bx]
 cmp word [next_pulse],0
 jne .count
 ; A wrap just before the anchor already advanced sample-and-hold.
 cmp word [phase],32768
 mov word [phase],0
 jb .count
 push ax
 call new_random
 pop ax
.count:
 inc byte [next_pulse]
 cmp [next_pulse],al
 jb .done
 mov byte [next_pulse],0
.done:
 ret
%else
pulse_lfo:
 mov bx,[lfo_div]
 xor cx,cx
 mov cl,[units+bx]
 mov dx,[next_pulse]
 xor ax,ax
 div cx
 mov [phase],ax
 mov byte [clock_life],86
 inc word [next_pulse]
 cmp [next_pulse],cx
 jb .level
 mov word [next_pulse],0
.level:
 or ax,ax
 jz new_random
 jmp gate_level
%endif
%endif
gate_edit:
%ifdef SYNC_LFO
 cmp bx,30
 jne .other
 mov word [next_pulse],0
 mov byte [clock_life],0
%ifdef AUDIO_LFO
 mov word [phase],0
 call set_clock_step
 mov bx,30
%endif
.other:
%endif
 mov byte [refresh],1
 cmp bx,22
 jne gate_level
 mov word [gate_hold],0
 jmp gate_level

; The two channels share a detector, phase and hold time. Only the left
; input can trigger mono. Neither the feedback histories nor the raw
; meter is silenced when a block falls below the threshold.
gate_input:
%assign g 0
%ifdef MONO_IN
%assign probes 1
%else
%assign probes 2
%endif
%rep probes
 xor cx,cx
%assign n 0
%rep 16
%if n=0 || n=7 || n=13
 mov ax,[es:si+0x88f6+4096*g+n*4]
 test ax,ax
 jns short $+4
 neg ax
 cmp ax,cx
 jbe short $+4
 mov cx,ax
%endif
%assign n n+1
%endrep
 cmp cx,[max_in+2*g]
 jbe .saved%+g
 mov [max_in+2*g],cx
.saved%+g:
%if g=0
 mov bx,cx
%endif
%assign g g+1
%endrep
%ifdef SYNC_LFO
 ; Timeout also runs with depth zero or gate bypassed.
 test byte [frames],127
 jnz .detect
 cmp byte [clock_life],0
 je .detect
 dec byte [clock_life]
 jnz .detect
 mov word [next_pulse],0
%ifndef AUDIO_LFO
 pusha
 call gate_level
 popa
%endif
.detect:
%endif
 cmp word [threshold],0
 je .send
 cmp word [stereo],0
 je .mono
 cmp cx,bx
 jbe .mono
 mov bx,cx
.mono:
 test byte [frames],127
 jnz .check
 cmp word [depth],0
 je .check
 push bx
 call advance_lfo
 pop bx
.check:
 cmp bx,[gate_limit]
 jb .quiet
 mov word [gate_hold],16
 jmp .send
.quiet:
 cmp word [gate_hold],0
 je .closed
 dec word [gate_hold]
 jmp .send
.closed:
 mov si,0xa900-0x88f6
.send:
 mov [input_offset],si
 ret

; 22050/128 ticks per second. One 0.1 Hz step is about 38 phase units.
advance_lfo:
%ifdef SYNC_LFO
 cmp word [sync],0
 je .free
%ifdef AUDIO_LFO
 mov ax,[clock_step]
 jmp .advance
%else
 ret
%endif
.free:
%endif
 imul ax,[rate],38
.advance:
 add [phase],ax
 jnc gate_level
new_random:
 imul ax,[random_state],25173
 add ax,13849
 mov [random_state],ax
gate_level:
 mov bx,[threshold]
 or bx,bx
 jz .store
 cmp word [depth],0
 je .lookup
%ifdef SYNC_LFO
 cmp word [sync],0
 je .active
%ifndef AUDIO_LFO
 cmp byte [clock_life],0
 je .lookup
%endif
.active:
%endif
 mov bx,[phase]
 cmp word [shape],1
 je .square
 ja .random
 shr bx,10
 mov al,[sine+bx]
 jmp .scale
.square:
 mov al,127
 test bh,128
 jz .scale
 neg al
 jmp .scale
.random:
 mov al,[random_state+1]
.scale:
 cbw
 imul word [depth]
 mov bx,127
 idiv bx
 add ax,[threshold]
 mov bx,ax
 cmp bx,1
 jge .upper
 mov bx,1
.upper:
 cmp bx,81
 jle .lookup
 mov bx,81
.lookup:
 shl bx,1
 mov bx,[db_table+bx-2]
.store:
 mov [gate_limit],bx
 ret

labels: incbin "labels.bin"
row_offsets: dw screen,screen+270,screen+540,screen+810,screen+1080,screen+1350,screen+1680
positions: dw screen+270,screen+280,screen+540,screen+550,screen+810,screen+820,screen+1080,screen+1090,screen+1350,screen+1360,screen+290,screen+560,screen+830,screen+1100
names_type: db ' SING DUAL  RAT QUAD'
names_sync: db ' FREE  CLK'
%ifndef QUALITY
names_in: db ' MONO STER'
%endif
names_wave: db ' SINE  SQR RAND'
names_off: db ' OFF '
names_note: db ' 1/32' ,'1/16T',' 1/16',' 1/8T','  1/8',' 1/8.','  1/4'
%ifdef SYNC_LFO
 db '  1/2','  1/1'
%endif
last_field: dw -1
values: times 14 dw -1
draw_fields:
 xor bx,bx
.field:
 cmp byte [painted],0
 je .field_ready
 pusha
 call capture
 popa
.field_ready:
 mov di,[positions+bx]
 mov ax,[selected]
 cmp ax,[last_field]
 je .value
 mov al,'>'
 cmp bx,[selected]
 je .marker
 cmp bx,[last_field]
 jne .value
 mov al,' '
.marker:
 call tile
.value:
 mov si,bx
 cmp bx,20
 jb .ordinary
 add si,2
.ordinary:
 mov si,[fields+si]
 mov ax,[si]
%ifdef SYNC_LFO
 cmp bx,24
 jne .delay_rate
 cmp word [sync],0
 je .cache
 mov ax,[lfo_div]
 or ax,0x8000
 jmp .cache
.delay_rate:
%endif
 cmp bx,4
 jne .cache
 cmp word [sync],0
 je .cache
 mov ax,[division]
 or ax,0x8000
.cache:
 cmp ax,[values+bx]
 je .next
 mov [values+bx],ax
 add di,5
 cmp bx,2
 jne .time
 mov si,names_type
 jmp .word
.time:
 cmp bx,4
 jne .sync
 dec di
 test ax,0x8000
 jz .ms
%ifdef MONO_IN
 and ax,15
%else
 and ax,7
%endif
 push ax
 mov al,' '
 call tile
 inc di
 pop ax
 mov si,names_note
 jmp .word
.sync:
 cmp bx,6
 jne .input
 mov si,names_sync
 jmp .word
.input:
 cmp bx,18
 jne .shape
%ifdef QUALITY
 mov si,names_quality
%else
 mov si,names_in
%endif
 jmp .word
.shape:
 cmp bx,26
 jne .gate
 mov si,names_wave
 jmp .word
.gate:
 cmp bx,20
 jne .depth
 or ax,ax
 jnz .db
 mov si,names_off
.word:
 imul ax,5
 add si,ax
 mov cx,5
.letter:
 lodsb
 call tile
 inc di
 loop .letter
 jmp .next
.db:
 neg ax
 add ax,81
 push ax
 mov al,'-'
 cmp word [threshold],81
 jne .sign
 mov al,' '
.sign:
 call tile
 inc di
 pop ax
 mov cx,2
 mov dx,'DB'
 jmp .number
.depth:
 cmp bx,22
 jne .rate
 mov cx,3
 mov dx,'DB'
 jmp .number
.rate:
 cmp bx,24
 jne .percent
%ifdef SYNC_LFO
 test ax,0x8000
 jz .hz
 and ax,15
 mov si,names_note
 jmp .word
.hz:
%endif
 mov dl,10
 div dl
 add ax,0x3030
 call tile
 inc di
 mov al,'.'
 call tile
 inc di
 mov al,ah
 call tile
 inc di
 mov dx,'HZ'
 jmp .suffix
.ms:
 mov cx,4
 mov dx,'MS'
 jmp .number
.percent:
 inc di
 mov cx,3
 mov dx,'%'
.number:
 add di,cx
 push di
 push dx
 mov si,10
.digit:
 dec di
 xor dx,dx
 div si
 push ax
 add dl,48
 mov al,dl
 call tile
 pop ax
 dec cx
 jz .digits_done
 or ax,ax
 jnz .digit
 mov al,' '
.blanks:
 dec di
 call tile
 loop .blanks
.digits_done:
 pop dx
 pop di
.suffix:
 mov al,dl
 call tile
 inc di
 mov al,dh
 or al,al
 jz .next
 call tile
.next:
 add bx,2
 cmp bx,28
 jb .field
 mov ax,[selected]
 mov [last_field],ax
 ret

%ifdef QUICK
; Indexed by stable field ID. Physical order is 0,2,20,4,6,22,8,10,24,12,14,26,16,18.
%ifdef QUALITY
 ; QUAL occupies the formerly read-only mono input cell.
%define FULL_NAV
%elifndef MONO_IN
%define FULL_NAV
%endif
%ifndef FULL_NAV
forward: dw 2,20,6,22,10,24,14,26,0,0,4,8,12,16
backward: dw 16,0,20,4,22,8,24,12,26,16,2,6,10,14
%else
forward: dw 2,20,6,22,10,24,14,26,18,0,4,8,12,16
backward: dw 18,0,20,4,22,8,24,12,26,16,2,6,10,14
%endif
arrow_left: db 0
arrow_next: dw 0
; Only two columns of eight pixels change. Serialize them with normal LCD
; transfers and keep the shadow in sync. No need to wait for the edit timer.
move_arrow:
 mov di,[positions+bx]
 mov [arrow_next],di
 mov al,'>'
 call tile
 xchg bx,[last_field]
 mov di,[positions+bx]
 mov al,' '
 call tile
 sub di,screen
 mov [cursor],di
%ifdef LEAN
 mov word [body_start],1680
%endif
 mov byte [arrow_left],16
 mov byte [dirty],1
 ret
arrow_byte:
 call seek
 mov dx,0x6004
 mov al,12
 out dx,al
 mov dx,0x6000
 mov al,[screen+bx]
 out dx,al
 mov [previous_base+bx],al
 add word [cursor],30
 dec byte [arrow_left]
 jz .done
 cmp byte [arrow_left],8
 jne .return
 mov ax,[arrow_next]
 sub ax,screen
 mov [cursor],ax
.return:
 ret
.done:
 mov byte [dirty],0
 mov word [cursor],1920
 ret
%endif
