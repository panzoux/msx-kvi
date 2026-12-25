;==============================================================
; command.asm - command line, ':' commands, load / save
;==============================================================

; cmd_clast: B = cmdbuf length (> 0) -> A = bytes in its last character:
;   2 for a Shift_JIS pair on the kanji screen, else 1.
;   Preserves B, which the caller still needs; destroys C, DE, HL.
;   cmdbuf is a plain RAM buffer, not the text buffer, so dbcs.asm's
;   clen_raw / char_start do not apply; only is_lead / is_trail do.
;   It scans forward because a trail byte can itself look like a lead
;   byte (93 FA is one character), so the last character cannot be
;   found by stepping back.
cmd_clast:
        ld a,(is_kanji)
        or a
        ld a,1
        ret z
        ld hl,cmdbuf
        ld c,b                  ; bytes left
        ld d,0
.lp:    ld e,1                  ; bytes in the character at HL
        ld a,c
        dec a
        jr z,.x                 ; a single byte is left
        ld a,(hl)
        call is_lead
        jr nc,.st
        inc hl
        ld a,(hl)
        dec hl
        call is_trail
        jr nc,.st
        inc e
.st:    add hl,de
        ld a,c
        sub e
        ld c,a
        jr nz,.lp
.x:     ld a,e
        ret

; read_cmdline: A = prompt. Line editor on the bottom row.
;   NC: cmdbuf holds the text (0 terminated), B = length.
;   C : cancelled (ESC, Ctrl-C, BS on empty line).
;   While it runs the bottom row and the cursor belong to the prompt
;   (bot_src), and MSX-JE has a setting of its own that starts off
;   (je_push / je_pop).
;   Invariant: cmdbuf holds whole characters. Committed text comes from
;   getkey a byte at a time, so a lead byte is stored only together with
;   its trail; nothing is left half done between two keys.
read_cmdline:
        ld (cmd_prompt),a
        call clear_msg
        call je_push
        xor a
        ld (hist_i),a
        inc a
        ld (bot_src),a
        ld hl,cmdbuf
        ld b,0
.lp:    push hl
        push bc
        call draw_cmd
        pop bc
        pop hl
        call getkey
        cp CR
        jp z,.done              ; jp: .done and .cancel are out of reach
                                ;   of a short jump from here
        cp ESC
        jp z,.cancel
        cp K_CTRLC
        jp z,.cancel
        cp BS
        jr z,.bs
        cp K_UP
        jr z,.hold
        cp K_CTRLP
        jr z,.hold
        cp K_DOWN
        jr z,.hnew
        cp K_CTRLN
        jr z,.hnew
        cp 20h
        jr c,.lp
        cp 7Fh
        jr z,.lp
        ld c,a                  ; C = the byte, E = bytes in its character
        ld e,1
        call is_lead
        jr nc,.sz
        call je_fed             ; a lead byte of committed text: its trail
        jr z,.sz                ;   is the next key. Take it now, so that
        call getkey             ;   the two go in or stay out together
        ld d,a
        inc e
.sz:    call cmd_max
        sub b                   ; room left
        jr c,.lp                ; (a recalled line can be over the limit)
        cp e
        jr c,.lp                ; line full: the whole character is dropped
        ld (hl),c
        inc hl
        inc b
        dec e
        jr z,.lp
        ld (hl),d
        inc hl
        inc b
        jr .lp
.bs:    ld a,b
        or a
        jr z,.cancel
        push hl
        call cmd_clast          ; 1, or 2 for a Shift_JIS pair
        ld e,a
        pop hl
        ld d,0
        or a
        sbc hl,de
        ld a,b
        sub e
        ld b,a
        jr .lp
.hold:  ld a,(hist_i)           ; older entry
        inc a
        ld c,a
        ld a,(hist_n)
        cp c
        jr c,.lp                ; none older
        ld a,(hist_i)
        or a
        jr nz,.ld0
        ld (hl),0               ; leaving the typed line: stash it
        push bc
        ld hl,cmdbuf
        ld de,hstash
        ld bc,HIST_SZ
        ldir
        pop bc
.ld0:   ld a,c
        jr .load
.hnew:  ld a,(hist_i)           ; newer entry / back to the typed line
        or a
        jp z,.lp
        dec a
.load:  ld (hist_i),a
        call hist_fetch
        jp .lp
.done:  ld (hl),0
        call hist_add
        or a                    ; NC
        jr .out
.cancel: scf
.out:   ld hl,bot_src           ; the prompt closes (LD keeps the carry)
        ld (hl),0
        jp je_pop

; hist_slot: A = slot -> HL = its address. Destroys A, DE.
hist_slot:
        ld hl,hist_buf
        and HIST_N-1
        ret z
        ld de,HIST_SZ
.ad:    add hl,de
        dec a
        jr nz,.ad
        ret

; hist_fetch: A = 0 stash, else the A-th newest entry -> cmdbuf.
;   Returns B = length, HL = end of the text in cmdbuf.
hist_fetch:
        ld hl,hstash
        or a
        jr z,.cp
        ld b,a
        ld a,(hist_w)
        sub b
        call hist_slot
.cp:    ld de,cmdbuf
        ld b,0
.c1:    ld a,(hl)
        ld (de),a
        or a
        jr z,.dn
        inc hl
        inc de
        inc b
        jr .c1
.dn:    ex de,hl
        ret

; hist_add: cmdbuf (0 terminated), B = length. A non-empty line that
;   differs from the newest entry is stored. Preserves B.
hist_add:
        ld a,b
        or a
        ret z
        push bc
        ld a,(hist_n)
        or a
        jr z,.new
        ld a,(hist_w)
        dec a
        call hist_slot
        ld de,cmdbuf
.cm:    ld a,(de)
        cp (hl)
        jr nz,.new
        or a
        jr z,.ret               ; same as the newest
        inc hl
        inc de
        jr .cm
.new:   ld a,(hist_w)
        call hist_slot
        ex de,hl
        ld hl,cmdbuf
        pop bc
        push bc
        ld c,b
        ld b,0
        inc bc
        ldir
        ld a,(hist_w)
        inc a
        and HIST_N-1
        ld (hist_w),a
        ld a,(hist_n)
        cp HIST_N
        jr nc,.ret
        inc a
        ld (hist_n),a
.ret:   pop bc
        ret

k_colon:
        ld a,':'
        call read_cmdline
        ret c
        ld hl,cmdbuf
        call skip_sp
        ld a,(hl)
        inc hl
        cp 'w'
        jr z,c_w
        cp 'q'
        jr z,c_q
        cp 'e'
        jp z,c_e
        cp 'f'
        jp z,c_f
        cp 's'
        jp z,c_s
        cp 'v'
        jp z,c_ve
        cp '%'
        jp z,c_pct
        or a
        ret z                   ; empty command line
bad_cmd: ld hl,msg_badcmd
        jp set_msg
bad_name: ld hl,msg_badname
        jp set_msg

c_q:    ld a,(hl)
        cp '!'
        jr z,.force
        call end_check
        jr nz,bad_cmd
        ld a,(modified)
        or a
        jr z,quit
        ld hl,msg_nowrite
        jp set_msg
.force: inc hl
        call end_check
        jr nz,bad_cmd
quit:   call scr_exit
        jp vi_exit

c_w:    ld a,(hl)
        cp 'q'
        ld a,0
        jr nz,.nq
        inc hl
        inc a
.nq:    ld (wq_flag),a
        call get_arg
        jr c,bad_name
        jr z,.cur
        ld a,(has_name)
        or a
        jr nz,.other
        call adopt_arg
.cur:   ld a,(has_name)
        or a
        ld hl,msg_nofile
        jp z,set_msg
        ld hl,fname
        call save_file
        ret c
        xor a
        ld (modified),a
        ld hl,fname
        jr .done
.other: ld hl,argname
        ld de,fname
        ld b,12
.cmp:   ld a,(de)
        cp (hl)
        jr nz,.diff
        inc hl
        inc de
        djnz .cmp
        jr .cur                 ; same as the current file
.diff:  ld hl,argname
        call save_file
        ret c
        ld hl,argname
.done:  ld a,(modified)          ; no "[Modified]" in the write message
        push af
        xor a
        ld (modified),a
        call build_info
        pop af
        ld (modified),a
        ld hl,str_written
        call strcpy
        call set_msg_stbuf
        ld a,(wq_flag)
        or a
        ret z
        jr quit

c_e:    xor a                   ; ":e! [NAME]" discards the changes
        ld (force_fl),a
        ld a,(hl)
        cp '!'
        jr nz,.nf
        inc hl
        ld a,1
        ld (force_fl),a
.nf:    call get_arg
        jp c,bad_name
        ld a,(modified)
        or a
        jr z,.ok
        ld a,(force_fl)
        or a
        jr z,.nw
.ok:    ld a,b                  ; B = 1 if a name was given
        or a
        jr z,.cur
        call adopt_arg
.cur:   ld a,(has_name)
        or a
        ld hl,msg_nofile
        jp z,set_msg
        call load_file
        jp set_full
.nw:    ld hl,msg_nowrite
        jp set_msg

c_f:    call end_check
        jp nz,bad_cmd
        ld hl,fname
        ld a,(has_name)
        or a
        jr nz,.n
        ld h,a
        ld l,a
.n:     call build_info
        jp set_msg_stbuf

c_set:  ld de,str_et        ; "et " already after 's'
        call match
        jp nz,bad_cmd
        call end_check
        jp z,bad_cmd            ; ":set" alone
; Items are separated by spaces and handled from the left; each ends in st_next.
st_item:
        call skip_sp
        ld a,(hl)
        cp 'c'
        jp z,set_co
        ld c,1
        cp 'k'
        jp z,set_kj
        cp 'n'
        jp nz,bad_cmd
        inc hl
        ld a,(hl)
        cp 'o'
        jr nz,.u
        dec c
        inc hl
        ld a,(hl)
        cp 'k'
        jr z,set_kj
        cp 'n'
        jp nz,bad_cmd
        inc hl
        ld a,(hl)
.u:     cp 'u'
        jp nz,bad_cmd
        inc hl
        ld a,(hl)
        cp 'm'
        jr nz,.end
        ld de,str_mber
        call match
        jp nz,bad_cmd
.end:   call it_end
        jp nz,bad_cmd
        ld a,c
        ld (opt_nu),a
        or a
        jr z,.w
        ld a,NUMW
.w:     ld (numw),a
        push hl
        call set_full
        pop hl
st_next:
        call end_check
        ret z
        jp st_item

; it_end: Z at the end of an item (a space or the end of the line).
it_end: ld a,(hl)
        or a
        ret z
        cp ' '
        ret

; ":set kanji" (the last kanji screen, k_num), "kanji=N" (N = 1 .. 8),
;   "kanji+" / "kanji-" (the next / previous one this machine has, round the
;   end) and "nokanji" (C = 1, or 0 for "no"). A screen that is not there
;   gives the reason and ends the command: neither the screen nor k_num change.
set_kj: ld de,str_kanji
        call match
        jp nz,bad_cmd
        call it_end
        jr z,.end
        dec c                   ; "nokanji" takes nothing more
        jp nz,bad_cmd
        inc hl
        cp '='
        jr z,.num
        ld d,1
        cp '+'
        jr z,.step
        ld d,-1
        cp '-'
        jp nz,bad_cmd
.step:  call it_end
        jp nz,bad_cmd
        ld a,(k_num)
        ld b,8                  ; (none at all: back at k_num, .go says why)
        ld c,a
        push hl
.sl:    ld a,c                  ; 1 .. 8 round the end
        dec a
        add a,d
        and 7
        inc a
        ld c,a
        call k_avail
        jr nz,.sf
        djnz .sl
.sf:    pop hl
        jr .go
.num:   call get_num
        jp c,bad_cmd
        call it_end
        jp nz,bad_cmd
        ld a,e
        dec a
        cp 8
        jp nc,bad_cmd
        ld c,e
        jr .go
.end:   ld a,c
        or a
        ld a,(k_num)
        ld c,a
        jr nz,.go
        push hl
        call sw_text
        pop hl
        jp st_next
.go:    push hl                 ; C = the screen
        call k_avail
        jr nz,.ok
        pop de
        jp set_msg
.ok:    ld a,c
        call sw_kanji
        ld de,stbuf             ; "kanji=7 80x17"
        ld hl,str_kanji
        call strcpy
        ld a,'='
        call .put
        ld a,(k_num)
        call dec_a
        ld a,' '
        call .put
        ld a,(scr_w)
        call dec_a
        ld a,'x'
        call .put
        ld a,(scr_h)
        call show_a
        pop hl
        jp st_next
.put:   ld (de),a
        inc de
        ret

; get_num: HL at digits. E = the value, HL after it. C if no digit or too big.
get_num:
        ld e,0                  ; value
        ld b,e                  ; digit count
.dl:    ld a,(hl)
        sub '0'
        cp 10
        jr nc,.de
        ld d,a
        ld a,e
        cp 26                   ; E*10+D would not fit in a byte
        jr nc,.bad
        add a,a
        ld c,a
        add a,a
        add a,a
        add a,c
        add a,d
        jr c,.bad
        ld e,a
        inc b
        inc hl
        jr .dl
.de:    ld a,b
        or a
        jr z,.bad
        ret                     ; NC
.bad:   scf
        ret

; ":set co[lumns]=N": the text screen's columns, N = 32..40 (MSX1) / 32..80
;   (MSX2). The kanji screens are picked with ":set kanji=N".
set_co: inc hl
        ld a,(hl)
        cp 'o'
        jp nz,bad_cmd
        inc hl
        ld a,(hl)
        cp '='
        jr z,.num
        call it_end
        jr z,.show              ; ":set co": show it
        ld de,str_lumns
        call match
        jp nz,bad_cmd
        call it_end
        jr z,.show              ; ":set columns"
        ld a,(hl)
        cp '='
        jp nz,bad_cmd
.num:   inc hl
        call get_num
        jp c,bad_cmd
        call it_end
        jp nz,bad_cmd
        ld a,(is_kanji)
        or a
        jr z,.txt
        ld hl,msg_usek
        jp set_msg
.txt:   ld a,e
        cp 32
        jp c,bad_cmd
        ld a,(is_msx2)
        or a
        ld a,40
        jr z,.mx
        ld a,80
.mx:    cp e
        jp c,bad_cmd
        ld a,e
        push hl
        call set_width
        pop hl
        jp st_next
.show:  push hl
        ld de,stbuf
        ld hl,str_co
        call strcpy
        ld a,(scr_w)
        call show_a
        pop hl
        jp st_next

; show_a: A in decimal at DE, the end of stbuf's text; stbuf is the message (the
;   status line, gone with the next key like the Ctrl+G one).
show_a: call dec_a
        xor a
        ld (de),a
        jp set_msg_stbuf

; dec_a: A in decimal at DE.
dec_a:  ld l,a
        ld h,0
        jp fmt_dec

; ":ve[rsion]": shows the version
c_ve:   ld a,(hl)
        cp 'e'
        jp nz,bad_cmd
        inc hl
        ld de,str_rsion
        push hl
        call match
        jr z,.ok
        pop hl                  ; ":ve" alone
        call end_check
        jp nz,bad_cmd
        jr .sh
.ok:    pop de                  ; (the old HL is not needed)
        call end_check
        jp nz,bad_cmd
.sh:    ld hl,ver_str
        jp set_msg

; match: HL = text, DE = literal (0 terminated). Z if it matches;
;   HL advanced past it.
match:  ld a,(de)
        or a
        ret z
        cp (hl)
        ret nz
        inc hl
        inc de
        jr match

; end_check: skip spaces, Z if at end of line.
end_check:
        call skip_sp
        ld a,(hl)
        or a
        ret

; skip_sp: HL past spaces.
skip_sp:
        ld a,(hl)
        cp ' '
        ret nz
        inc hl
        jr skip_sp

; get_arg: HL = text after the command word.
;   C: bad file name. Z (B=0): no argument. NZ (B=1): argname set.
;   Other syntax errors report INVALID COMMAND and return from the
;   ':' command itself (callers are reached by jumps from k_colon).
get_arg:
        ld b,0
        ld a,(hl)
        or a
        ret z
        cp ' '
        jr nz,.bad
        call end_check
        ret z
        ld de,argname
        call parse_name
        ret c
        call end_check          ; clears carry
        jr nz,.bad
        ld b,1
        inc b                   ; NZ, NC
        dec b
        ret
.bad:   pop af
        jp bad_cmd

; adopt_arg: argname becomes the current file name.
adopt_arg:
        ld hl,argname
        ld de,fname
        ld bc,12
        ldir
        ld a,1
        ld (has_name),a
        ret

;--------------------------------------------------------------
; build_info: HL = name (0 = none) -> stbuf = "NAME" nL, nC
;   DE returns at the terminating 0 so a suffix can be appended.
;--------------------------------------------------------------
build_info:
        ld de,stbuf
        ld a,'"'
        ld (de),a
        inc de
        ld a,h
        or l
        jr nz,.nm
        ld hl,str_noname
        call strcpy
        jr .q
.nm:    call fmt_name
.q:     ld hl,str_q
        call strcpy
        push de
        call get_len
        push hl                 ; bytes
        call lines_upto
        pop bc
        pop de
        push bc
        call fmt_dec
        ld hl,str_l
        call strcpy
        pop hl
        call fmt_dec
        ld hl,str_c
        call strcpy
        ld a,(modified)
        or a
        ret z
        ld hl,str_mod
; strcpy: HL = source (0 terminated) -> DE. DE ends at the copied 0.
strcpy: ld a,(hl)
        ld (de),a
        or a
        ret z
        inc hl
        inc de
        jr strcpy

;--------------------------------------------------------------
; load_file: read fname into the buffer with random block reads
;   (record size 1). Normally a chunk is read straight into the top
;   of the free area and converted (CR LF -> LF) in place down to the
;   write pointer; near the memory limit chunks go through recbuf.
;   A CR ending a chunk is pushed back and read again with the next.
;   Missing file: empty buffer, "[New File]".
;   C on failure (too large / read error): buffer empty, no name.
;--------------------------------------------------------------
load_file:
        call buf_clear
        ld hl,fname
        ld c,F_OPEN
        call dos_fcb
        jr z,.opened
        ld hl,fname
        call build_info
        ld hl,str_new
        call strcpy
        jp set_msg_stbuf
.opened:
        ld hl,(fcb+FCB_SIZE_LO+2)
        ld a,h
        or l
        jp nz,load_big
        ld hl,(fcb+FCB_SIZE_LO)
        ld (ld_rem),hl
        call blk_mode
        ld hl,(buf_start)
        ld (ld_wp),hl
        ld (ld_sp),sp
.rd:    ld hl,(ld_rem)
        ld a,h
        or l
        jp z,.eof
        ex de,hl                ; DE = bytes left in the file
        ld hl,(gap_end)
        ld bc,(ld_wp)
        or a
        sbc hl,bc               ; free bytes
        ld a,h
        or a
        jr nz,.big
        ld hl,128               ; little room: through recbuf
        call cmp_hl_de
        jr c,.sm
        ex de,hl
.sm:    ld de,recbuf
        jr .read
.big:   call cmp_hl_de          ; n = min(free, left)
        jr c,.n
        ex de,hl
.n:     ex de,hl
        ld hl,(gap_end)
        or a
        sbc hl,de               ; top of the free area
        ex de,hl
.read:  ld (ld_n),hl
        ld (ld_src),de
        ld c,F_SETDMA
        call bdos
        ld hl,(ld_n)
        ld de,fcb
        ld c,F_RDBLK
        call bdos               ; HL = bytes read
        cp 2
        jp nc,load_err
        ld a,h
        or l
        jr z,.eof
        ld b,h
        ld c,l
        ld hl,(ld_rem)
        or a
        sbc hl,bc
        ld (ld_rem),hl
        jr z,.conv              ; last chunk: a final CR stays a CR
        ld hl,(ld_src)          ; chunk ends with CR: read it again
        add hl,bc
        dec hl
        ld a,(hl)
        cp CR
        jr nz,.conv
        dec bc
        ld hl,(ld_rem)
        inc hl
        ld (ld_rem),hl
        ld hl,(fcb+FCB_RR)
        dec hl
        ld (fcb+FCB_RR),hl
.conv:  ld hl,(ld_src)
        ld de,(ld_wp)
        call ld_conv
        ld (ld_wp),de
        jp nc,.rd
.eof:   ld de,(ld_wp)
        ld hl,(buf_start)
        call cmp_hl_de
        jr z,.fin
        dec de
        ld a,(de)
        inc de
        cp LF
        ld a,LF
        call nz,ld_emit         ; last line had no LF
.fin:   ld (gap_start),de
        ld c,F_CLOSE
        call dos_fcb_again
        call dma_default
        xor a
        ld (modified),a
        ld hl,fname
        call build_info
        jp set_msg_stbuf

load_big:
        ld hl,msg_toolarge
        jr load_fail
load_err:
        ld hl,msg_read
load_fail:
        push hl
        ld c,F_CLOSE
        call dos_fcb_again
        call dma_default
        call buf_clear
        xor a
        ld (has_name),a
        pop hl
        call set_msg
        scf
        ret

; ld_conv: HL = source, DE = destination, BC = count. CR LF -> LF,
;   stops at 1Ah (C set).
ld_conv:
        ld a,b
        or c
        ret z
        ld a,(hl)
        inc hl
        dec bc
        cp CR
        jr z,.cr
        cp EOFCH
        jr z,.eof
.put:   call ld_emit
        jr ld_conv
.cr:    ld a,b
        or c
        ld a,CR
        jr z,.put
        ld a,(hl)
        cp LF
        jr z,ld_conv            ; CR LF: the LF is stored next
        ld a,CR
        jr .put
.eof:   scf
        ret

; ld_emit: store A at DE if there is room, else abort as too large.
ld_emit:
        push hl
        ld hl,(gap_end)
        or a
        sbc hl,de
        pop hl
        jr z,.full
        ld (de),a
        inc de
        ret
.full:  ld sp,(ld_sp)
        jr load_big

; blk_mode: fcb for random block I/O, record size 1, from byte 0.
blk_mode:
        ld hl,1
        ld (fcb+FCB_RECSZ),hl
        dec hl
        ld (fcb+FCB_RR),hl
        ld (fcb+FCB_RR+2),hl
        ret

dma_default:
        ld de,recbuf
        ld c,F_SETDMA
        jp bdos

;--------------------------------------------------------------
; save_file: HL = name. Writes via VITEMP.$$$ and keeps NAME.BAK.
;   Random block write (record size 1) sets the exact file size.
;   The gap is used as the staging buffer (recbuf if it is small).
;   C on failure (message set).
;--------------------------------------------------------------
save_file:
        ld (sv_name),hl
        ld de,tmpname           ; temp file on the same drive
        ld bc,12
        push hl
        ld hl,tmpname_rom
        ldir
        pop hl
        ld a,(hl)
        ld (tmpname),a
        ld hl,tmpname
        ld c,F_DELETE
        call dos_fcb
        ld hl,tmpname
        ld c,F_CREATE
        call dos_fcb
        ld hl,msg_create
        jp nz,.fail
        call blk_mode
        ld hl,(gap_end)
        ld de,(gap_start)
        or a
        sbc hl,de
        ld a,h
        or a
        jr nz,.buf              ; gap >= 256 bytes
        ld hl,128
        ld de,recbuf
.buf:
    IFDEF SAVE_CAP                      ; measurement builds only
        ld hl,SAVE_CAP
        ld de,(gap_start)
    ENDIF
        ld (wr_cap),hl
        ld (wr_buf),de
        call wr_reset
        ld hl,(gap_start)       ; text before gap
        call ofs_hl
        ld b,h
        ld c,l
        ex de,hl
        call wr_seg
        jr c,.werr
        ld hl,(buf_end)         ; text after gap
        ld de,(gap_end)
        call len_bc
        call wr_seg
        jr c,.werr
        call wr_flush
        jr c,.werr
        ld c,F_CLOSE
        call dos_fcb_again
        jr z,.closed
.werr:  ld c,F_CLOSE
        call dos_fcb_again
        ld hl,tmpname
        ld c,F_DELETE
        call dos_fcb
        call dma_default
        ld hl,msg_write
        jr .fail
.closed: call dma_default
        ld hl,(sv_name)         ; bakname = NAME.BAK
        ld de,bakname
        ld bc,9
        ldir
        ex de,hl
        ld (hl),'B'
        inc hl
        ld (hl),'A'
        inc hl
        ld (hl),'K'
        ld hl,bakname
        ld c,F_DELETE
        call dos_fcb
        ld hl,(sv_name)
        ld de,bakname
        call do_rename
        jr z,.ren
        ld hl,(sv_name)
        call file_exists
        jr z,.rerr              ; exists but could not be renamed
.ren:   ld hl,tmpname
        ld de,(sv_name)
        call do_rename
        ret z
.rerr:  ld hl,msg_rename
.fail:  call set_msg
        scf
        ret

; wr_seg: HL = address, BC = count. LF is written as CR LF.
wr_seg:
        ld a,b
        or c
        ret z
        ld a,(hl)
        inc hl
        dec bc
        cp LF
        jr nz,.put
        ld a,CR
        call wr_put
        ret c
        ld a,LF
.put:   call wr_put
        ret c
        jr wr_seg

; wr_put: A -> staging buffer, written out when full.
;   Preserves BC, HL. C on write error.
wr_put:
        push hl
        ld hl,(wr_ptr)
        ld (hl),a
        inc hl
        ld (wr_ptr),hl
        ld hl,(wr_cnt)
        inc hl
        ld (wr_cnt),hl
        push de
        ld de,(wr_cap)
        or a
        sbc hl,de
        pop de
        pop hl
        jr z,wr_flush
        or a
        ret

; wr_flush: write the staged bytes. Preserves BC, HL. C on error.
wr_flush:
        push hl
        push bc
        ld hl,(wr_cnt)
        ld a,h
        or l
        jr z,.ok
        push hl
        ld de,(wr_buf)
        ld c,F_SETDMA
        call bdos
        pop hl
        ld de,fcb
        ld c,F_WRBLK
        call bdos
        push af
        call wr_reset
        pop af
        or a
        jr z,.ok
        scf
.ok:    pop bc
        pop hl
        ret

wr_reset:
        ld hl,(wr_buf)
        ld (wr_ptr),hl
        ld hl,0
        ld (wr_cnt),hl
        ret

;--------------------------------------------------------------
; k_cg: Ctrl-G -> "NAME"  +  Line n/total  Col c  ("+" = modified)
;--------------------------------------------------------------
k_cg:
        ld de,stbuf
        ld a,'"'
        ld (de),a
        inc de
        ld a,(has_name)
        or a
        ld hl,str_noname
        jr z,.nn
        ld hl,fname
        call fmt_name
        ld hl,str_none
.nn:    call strcpy
        ld a,'"'
        ld (de),a
        inc de
        ld a,(modified)
        or a
        jr z,.nm
        ld hl,str_gmod
        call strcpy
.nm:    ld hl,str_gline
        call strcpy
        push de
        ld hl,(cursor)
        call lines_upto
        inc hl
        pop de
        call fmt_dec
        ld a,'/'
        ld (de),a
        inc de
        push de
        call get_len
        call lines_upto
        pop de
        call fmt_dec
        ld hl,str_gcol
        call strcpy
        push de
        ld hl,(cursor)
        call col_of
        inc hl
        pop de
        call fmt_dec
        xor a
        ld (de),a
        jp set_msg_stbuf
