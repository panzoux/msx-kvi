;==============================================================
; je.asm - MSX-JE (kana-kanji conversion) through its virtual terminal
;   interface (MSX Datapack vol.1 part 7 ch.5), as done by msx-wf:
;   - found through EXTBIO device 16 function 0. Each returned entry is
;     4 bytes: capability vector, slot, entry address (LSB, MSB); the
;     virtual terminal interface is supported when (capability & 3) = 0.
;   - every call: A = function, HL = work area (RAM, page 2/3), stack in
;     page 3, inter-slot call to the entry.
;       1 Inquiry (HL = max, DE = min work area size)
;       2 Invoke (DE = size)   3 Release   4 Clear
;       6 Dispatch: takes the keys from the BIOS key buffer itself.
;         A bit0: HL = STB (display commands for the conversion window)
;                 bit1: a result is ready (function 7 = Get Result gives
;                       HL = committed text, Shift_JIS, NUL terminated)
;                 bit2: the conversion session ended
;   - Ctrl+Space toggles JE (kanji screen only): je_on. Typed characters
;     go to Dispatch while it is on, in INSERT / REPLACE mode and in a
;     prompt. A prompt has a setting of its own that starts off: it keeps
;     the body's in je_keep while it is open (je_push / je_pop), so
;     je_on is always the setting of whoever is taking the keys.
;   - The committed text is returned to the editor byte by byte through
;     getkey, in whole characters: after a lead byte the next key is its
;     trail (je_fed tells such a byte from a typed one).
;   - The window (14 full-width characters) is drawn inline, from the
;     cursor cell on the cursor row. display.asm says where the cursor is
;     (csr_row, csr_x) and redraws its row (draw_cur, place_csr), in the
;     text and in a prompt alike; nothing here knows which it is, except
;     the gate in je_pre.
;   - No hardware cursor while the window shows text: the window starts on
;     the cursor cell and marks MSX-JE's own cursor by reversing a cell.
;     je_wdraw redraws the row, which takes the block off; je_restore puts
;     it back.
;   - A session never outlives the keys it was given: every way out of
;     the Dispatch loop that hands a key to the editor has closed it and,
;     unless MSX-JE ended it itself, sent Clear. So a prompt can only be
;     left with no session open and there is nothing to tear down.
;==============================================================

JE_WIN  equ 28
HOKVLD  equ 0FB20h
RAMAD0  equ 0F341h              ; RAM slot of page 0 .. 3 (set by the disk ROM)
RAMAD3  equ 0F344h
NEWKEY6 equ 0FBEBh
GETPNT  equ 0F3FAh
FNKSTR  equ 0F87Fh              ; function key strings, 10 x 16 bytes
FNKLEN  equ 160
PUTPNT  equ 0F3F8h
KEYBUF  equ 0FBF0h
KEYBEND equ 0FC18h

; je_detect: called from hw_detect. Sets je_ok, je_slot, je_entry, je_size.
je_detect:
        ld a,(HOKVLD)
        rrca
        ret nc
        ld hl,(TPATOP)          ; 32 bytes at the bottom of the stack area
        ld de,-STACK_SIZE       ; (page 3)
        add hl,de
        push hl
        ld a,(RAMAD3)
        ld b,a
        ld de,1000h             ; device 16, function 0
        call EXTBIO
        pop de                  ; DE = table, HL = end
.l:     ld a,e
        cp l
        jr nz,.a
        ld a,d
        cp h
        ret z
.a:     ld a,(de)
        and 3
        jr z,.f
        inc de
        inc de
        inc de
        inc de
        jr .l
.f:     inc de
        ld a,(de)
        ld (je_slot),a
        inc de
        ld a,(de)
        ld (je_entry),a
        inc de
        ld a,(de)
        ld (je_entry+1),a
        ld a,1                  ; Inquiry
        call je_call
        ld a,h                  ; HL = max, DE = min: max >= min?
        cp d
        ret c
        jr nz,.ok
        ld a,l
        cp e
        ret c
.ok:    dec de                  ; min <= 2560, which is what the specification
        ld a,d                  ;   tells an application to set aside (the
        cp 0Ah                  ;   Sony HBI-J1 asks for exactly that)
        inc de
        ret nc
        ld (je_size),de
        ld a,1
        ld (je_ok),a
        ; Where does the FEP itself live?  MSX-DOS1 cannot reserve memory,
        ; so a FEP that stays resident in the TPA can only ask to be left
        ; alone (msx-skk docs/DESIGN.md 19.8).  Function F0h is not in the MSX-JE
        ; specification and another FEP may answer anything, so the answer
        ; counts only when BC comes back as "SK".
        ;   A = 0, BC = "SK", DE = first RAM address, HL = first VRAM page
        ; Only a FEP that is in RAM is asked: one in a ROM has nothing to
        ; say, and may not come back from a function it does not know (the
        ; Sony HBI-J1 does not).  In RAM = its slot is the RAM slot of the
        ; page its entry is in.
        ld a,(je_entry+1)
        rlca
        rlca
        and 3
        ld e,a
        ld d,0
        ld hl,RAMAD0
        add hl,de
        ld a,(je_slot)
        cp (hl)
        ret nz
        ld a,0F0h
        call je_call
        or a
        ret nz
        ld a,b
        cp "S"
        ret nz
        ld a,c
        cp "K"
        ret nz
        ld (je_ram),de
        ld (je_vpage),hl
        ret

; mem_top: HL = one past the highest RAM address the editor may use: the end
;   of the TPA, or where a resident FEP sits if it told us (je_ram).
mem_top:
        ld hl,(TPATOP)
        ld de,(je_ram)
        ld a,d
        or e
        ret z                   ; nothing claimed
        push hl
        or a
        sbc hl,de
        pop hl
        ret c                   ; the claim is above the TPA: ignore it
        ex de,hl                ; HL = je_ram
        ret

; je_call: A = function, HL as the function needs it.
je_call:
        push af
        ld a,(je_slot)
        ld iyh,a
        pop af
        ld ix,(je_entry)
        call CALSLT
        ei
        ret

; je_fn: A = function on the work area.
je_fn:  ld hl,(je_work)
        jr je_call

; je_start: Invoke (first time) + Clear.
je_start:
        ld a,(je_inv)
        or a
        jr nz,.c
        ld de,(je_size)
        ld a,2
        call je_fn
        ld a,1
        ld (je_inv),a
.c:     ld a,4
        jp je_fn

; je_fsave: JE is about to go on: keep the function key strings, which
;   MSX-JE rewrites for itself while it is in use. Only the first call
;   after je_frest saves. Preserves BC, DE, HL.
je_fsave:
        ld a,(je_fsv)
        or a
        ret nz
        inc a
        ld (je_fsv),a
        push bc
        push de
        push hl
        ld hl,FNKSTR
        ld de,je_fbuf
.cp:    ld bc,FNKLEN
        ldir
        pop hl
        pop de
        pop bc
        ret

; je_frest: JE went off: put the function key strings back, if saved.
;   Preserves BC, DE, HL.
je_frest:
        ld a,(je_fsv)
        or a
        ret z
        xor a
        ld (je_fsv),a
        push bc
        push de
        push hl
        ld hl,je_fbuf
        ld de,FNKSTR
        jr je_fsave.cp

; je_release: at exit.
je_release:
        call je_frest
        ld a,(je_inv)
        or a
        ret z
        ld a,3
        call je_fn
        xor a
        ld (je_inv),a
        ret

; je_push: a prompt opens: MSX-JE starts off in it, and the body's
;   setting is kept. Destroys A, HL.
je_push:
        ld hl,je_on
        ld a,(hl)
        ld (hl),0
        ld (je_keep),a
        jr je_frest

; je_pop: the prompt closes: the body's setting is back. Preserves all
;   registers and the flags.
je_pop: push af
        ld a,(je_keep)
        ld (je_on),a
        or a
        call nz,je_fsave        ; back on: keep the strings again
        pop af
        ret

; je_fed: NZ if the byte getkey just returned was committed text and not
;   a key (je_pre clears je_rp before it lets a key through).
;   Preserves BC, DE, HL.
je_fed: push hl
        ld hl,(je_rp)
        ld a,h
        or l
        pop hl
        ret

; je_peek: A = next key in the BIOS key buffer without removing it, 0 if none.
je_peek:
        ld hl,(GETPNT)
        ld de,(PUTPNT)
        or a
        sbc hl,de
        jr nz,.k
        xor a
        ret
.k:     ld hl,(GETPNT)
        ld a,(hl)
        ret

; je_eat: remove the next key from the BIOS key buffer.
je_eat: ld hl,(GETPNT)
        inc hl
        ld de,KEYBEND
        or a
        sbc hl,de
        add hl,de
        jr nz,.s
        ld hl,KEYBUF
.s:     di
        ld (GETPNT),hl
        ei
        ret

; je_pre: called by getkey before CHGET. Handles the Ctrl+Space toggle and
;   the conversion session. Returns C with A = a byte of committed text, or
;   NC when a normal key is waiting in the buffer (CHGET returns at once).
je_pre:
.top:   ld hl,(je_rp)           ; committed text still to hand out
        ld a,h
        or l
        jr z,.nq
        ld a,(hl)
        or a
        jr z,.qe
        inc hl
        ld (je_rp),hl
        scf
        ret
.qe:    ld hl,0
        ld (je_rp),hl
.nq:    ld a,(je_busy)
        or a
        jr nz,.disp
.wait:  call je_peek
        or a
        jr nz,.key
        halt
        jr .wait
.key:   cp ' '
        jr nz,.nt
        ld a,(NEWKEY6)          ; CTRL down?
        and 2
        jr nz,.sp
        call je_eat             ; Ctrl+Space: toggle
        ld a,(je_on)
        xor 1
        ld (je_on),a
        jr z,.off
        call je_fsave           ; before MSX-JE touches them
        call je_start
        jr .ind
.off:   call je_frest
.ind:   call draw_bottom        ; the "JE" indicator; in a prompt that
        call place_csr          ;   is the cursor row, so the cursor too
        jr .top
.sp:    ld a,' '
.nt:    ld b,a
        ld a,(je_on)
        or a
        jp z,.pass
        ld a,(bot_src)          ; in a prompt, or in INSERT / REPLACE
        or a
        jr nz,.ok
        ld a,(mode)
        or a
        jp z,.pass
.ok:
        ld a,b
        cp 1                    ; GRAPH prefix
        jr z,.begin
        cp 20h
        jp c,.pass
        cp 7Fh
        jp z,.pass
        cp 0FFh
        jp z,.pass
.begin: ld a,1
        ld (je_busy),a
        ld a,1
        ld (je_wcx),a
        ld (je_wcur),a
        xor a
        call je_wclr
        call je_wdraw
.disp:  xor a
        ld (je_idle),a
.dl:    ld a,(INTFLG)           ; Ctrl+STOP: give up the session
        or a
        jr z,.nstop
        xor a
        ld (INTFLG),a
        jr .abort
.nstop: call je_peek            ; Ctrl+Space in a session: JE off
        cp ' '
        jr nz,.go
        ld a,(NEWKEY6)
        and 2
        jr nz,.go
        call je_eat
        xor a
        ld (je_on),a
.abort: ld a,4                  ; Clear: drop the reading
        call je_fn
        call je_done
        ld a,(je_on)            ; Ctrl+Space (not Ctrl+STOP): JE is off
        or a
        call z,je_frest
        jp .ind
.go:    ld a,6                  ; Dispatch
        call je_fn
        ld (je_stp),hl
        ld (je_st),a
        bit 0,a
        jr z,.n0
        ld hl,(je_stp)
        call je_stb
.n0:    ld a,(je_st)
        bit 1,a
        jr z,.n1
        ld a,7                  ; Get Result
        call je_fn
        ld (je_rp),hl
        ld a,(je_st)
        bit 2,a
        call nz,je_done
        jp .top
.n1:    bit 2,a
        jr z,.n2
        call je_done
        jp .top
.n2:    or a
        jr z,.n3
        xor a
        ld (je_idle),a
        jr .dl
.n3:    call je_peek            ; nothing happened: wait for a key; a
        or a                    ; key MSX-JE keeps refusing belongs to the
        jr nz,.n4               ; editor
        halt
        jp .dl
.n4:                            ; any key left in the buffer (Ctrl+Space,
                                ; ESC, ...) counts: after 3 refusals the
.ctl:   ld hl,je_idle           ; session closes and the editor gets it
        inc (hl)
        ld a,(hl)
        cp 3
        jp c,.dl
        ld a,4                  ; Clear: the reading is abandoned, so drop
        call je_fn              ;   it here too. Without this MSX-JE keeps
        call je_done            ;   it and the next session starts with it
                                ; falls into .pass: the key is still in the
                                ;   buffer and belongs to the editor. Going
                                ;   back to .top instead would re-open a
                                ;   session on it (.begin resets je_idle)
                                ;   and spin there until Ctrl+STOP
.pass:  or a
        ret

; je_done: the conversion session ended: close the window.
je_done:
        xor a
        ld (je_busy),a
        ; falls through into je_restore: do not insert anything here
; je_restore: draw the row the window was on plainly and show the cursor.
je_restore:
        call draw_cur
        jp place_csr

; je_nonempty: Z if the window text is blank.
je_nonempty:
        ld hl,je_wtxt
        ld b,JE_WIN
        ld a,' '
.l:     cp (hl)
        jr nz,.ne
        inc hl
        djnz .l
        xor a
        ret
.ne:    or 1
        ret

; je_len: A = cells the window covers: its text up to the last non-blank
;   cell, at least up to the JE cursor cell.
je_len: ld hl,je_wtxt+JE_WIN-1
        ld b,JE_WIN
        ld a,' '
.l:     cp (hl)
        jr nz,.f
        dec hl
        djnz .l
.f:     ld a,(je_wcur)
        cp JE_WIN+1
        jr c,.c
        ld a,JE_WIN
.c:     cp b
        jr c,.r
        ld b,a
.r:     ld a,b
        ret

; je_x0: A = first screen cell of the window: the cursor cell, moved left
;   only as far as the cells in use (je_wl, set by je_ovl) need to fit.
je_x0:  call csr_x
        ld e,a
        ld a,(je_wl)
        ld d,a
        ld a,(scr_w)
        sub d
        ld d,a
        ld a,e
        cp d
        ret c
        ld a,d
        ret

; je_ovl: B = screen row, rowbuf just built (called by draw_row and
;   draw_bottom). Lays the window over the cursor row; a 2-byte character
;   cut by either window edge loses both halves (they would pair up with
;   the wrong byte). Preserves BC, HL.
je_ovl: ld a,(je_busy)
        or a
        ret z
        call csr_row
        cp b
        ret nz
        push hl
        push bc
        call je_nonempty
        jr z,.x
        call je_len
        ld (je_wl),a
        call je_x0
        ld c,a
        ld a,(scr_w)
        ld d,a
        ld hl,rowbuf
        ld b,0                  ; B = cell index, C = window start
.sc:    call rt_at              ; kanji8: one cell, never cut
        jr nz,.one
        ld a,(hl)
        call is_lead
        jr nc,.one
        ld a,b
        inc a
        cp d
        jr nc,.one
        inc hl
        ld a,(hl)
        dec hl
        call is_trail
        jr nc,.one
        ld a,b                  ; a pair at B, B+1
        inc a
        cp c
        jr nz,.p2
        ld (hl),' '             ; its trail is covered: blank the lead
.p2:    ld a,(je_wl)
        dec a
        add a,c
        cp b
        jr nz,.p3
        inc hl
        ld (hl),' '             ; its lead is covered: blank the trail
        dec hl
.p3:    inc hl
        inc b
.one:   inc hl
        inc b
        ld a,b
        cp d
        jr c,.sc
        ld e,c
        ld d,0
        ld a,(k_nar)            ; kanji8: the covered cells hold no pair
        or a
        jr z,.nz
        ld a,(je_wl)
        or a
        jr z,.nz
        ld b,a
        ld hl,rowtr
        add hl,de
.z:     ld (hl),0
        inc hl
        djnz .z
.nz:    ld hl,rowbuf
        add hl,de
        ex de,hl
        ld hl,je_wtxt
        ld a,(je_wl)
        ld c,a
        ld b,0
        ldir
.x:     pop bc
        pop hl
        ret

; ---- conversion window: text / attribute image + STB interpreter ----

; je_wclr: A = first cell (0-based) to blank up to the window end.
je_wclr:
        cp JE_WIN
        ret nc
        ld e,a
        ld d,0
        ld a,JE_WIN
        sub e
        ld c,a
        ld b,a
        push hl
        ld hl,je_wtxt
        add hl,de
.t:     ld (hl),' '
        inc hl
        djnz .t
        ld hl,je_wrev
        add hl,de
        ld b,c
.r:     ld (hl),0
        inc hl
        djnz .r
        pop hl
        ret

; je_wput: A = byte at the write position (1-based je_wcx), which advances.
je_wput:
        ld c,a
        ld a,(je_wcx)
        ld b,a
        inc a
        ld (je_wcx),a
        ld a,b
        or a
        ret z
        cp JE_WIN+1
        ret nc
        dec a
        ld e,a
        ld d,0
        push hl
        ld hl,je_wtxt
        add hl,de
        ld (hl),c
        ld hl,je_wrev
        add hl,de
        ld (hl),0
        pop hl
        ret

; je_stb: HL = STB. Interprets it and redraws the window.
je_stb:
.lp:    ld a,(hl)
        inc hl
        or a
        jp z,je_wdraw
        cp 20h
        jr c,.ctl
        ld c,a
        call is_lead
        jr nc,.one
        ld a,(hl)
        or a
        jr z,.one
        ld a,(je_wcx)
        inc a
        cp JE_WIN+1
        jr c,.two
        inc hl                  ; does not fit: drop the pair
        jr .lp
.two:   ld a,c
        call je_wput
        ld a,(hl)
        inc hl
        call je_wput
        jr .lp
.one:   ld a,c
        call je_wput
        jr .lp
.ctl:   cp 5                    ; ^E clear to the end
        jr z,.c5
        cp 8                    ; ^H back
        jr z,.c8
        cp 12                   ; ^L clear all
        jr z,.c12
        cp 18                   ; ^R n: n reversed cells
        jr z,.c18
        cp 24                   ; ^X x: cursor / write position
        jr z,.c24
        cp 23
        jr z,.p1
        cp 25
        jr z,.p1
        cp 26
        jr z,.p1
        cp 16                   ; reserved: one parameter
        jr c,.lp
.p1:    inc hl
        jr .lp
.c5:    ld a,(je_wcx)
        dec a
        call je_wclr
        jr .lp
.c8:    ld a,(je_wcx)
        cp 2
        jr c,.c8b
        dec a
        ld (je_wcx),a
.c8b:   ld a,(je_wcx)
        dec a
        call je_wclr
        jr .lp
.c12:   ld a,1
        ld (je_wcx),a
        xor a
        call je_wclr
        jr .lp
.c18:   ld b,(hl)
        inc hl
        ld a,(je_wcx)
        dec a
        ld e,a
.rl:    ld a,b
        or a
        jp z,.lp
        ld a,e
        cp JE_WIN
        jp nc,.lp
        push hl
        ld hl,je_wrev
        ld d,0
        add hl,de
        ld (hl),1
        pop hl
        inc e
        dec b
        jr .rl
.c24:   ld a,(hl)
        inc hl
        ld (je_wcur),a
        or a
        jp z,.lp
        ld (je_wcx),a
        jp .lp

; je_wdraw: draw the window inline: the cursor row with the window text
;   laid over it from the cursor column (je_ovl, called by draw_row), then
;   the reversed cells (attributes + cursor cell; a 2-byte character is one
;   unit) by VDP XOR. An empty window just restores the row and the cursor.
je_wdraw:
        ld hl,je_wrev
        ld de,je_at
        ld bc,JE_WIN
        ldir
        xor a
        ld (de),a
        ld a,(je_wcur)
        or a
        jr z,.nc
        cp JE_WIN+1
        jr nc,.nc
        dec a
        ld e,a
        ld d,0
        ld hl,je_at
        add hl,de
        ld (hl),1
.nc:    ld hl,je_wtxt
        ld de,je_at
        ld b,JE_WIN
.pl:    ld a,(hl)
        call is_lead
        jr nc,.p1
        ld a,b
        cp 2
        jr c,.p1
        ld a,(de)
        inc de
        ld c,a
        ld a,(de)
        or c
        ld (de),a
        dec de
        ld (de),a
        inc hl
        inc de
        dec b
.p1:    inc hl
        inc de
        djnz .pl
        call je_nonempty
        jp z,je_restore         ; empty window: plain row and cursor block
        call draw_cur           ; the row, the window on it, no cursor
        call je_x0
        ld (je_x0v),a
        ld hl,je_at
        ld c,0
.rn:    ld a,c
        cp JE_WIN
        jr nc,je_ul
        ld a,(hl)
        or a
        jr z,.nx
        ld b,0
.rl:    inc b
        inc hl
        inc c
        ld a,c
        cp JE_WIN
        jr nc,.go
        ld a,(hl)
        or a
        jr nz,.rl
.go:    push hl
        push bc
        call je_xor
        pop bc
        pop hl
        jr .rn
.nx:    inc hl
        inc c
        jr .rn

; je_ul: underline the cells in use (je_wl from je_x0v): the text is not
;   committed yet (the FEP need not mark it; MSX-JE of HAL NOTE, SKK do not).
je_ul:  ld a,(je_wl)
        ld b,a
        ld a,(je_x0v)
        ld c,a
        call csr_row
        ld hl,k_ul
        ld (hl),1
        call kv_xor
        xor a
        ld (k_ul),a
        ret

; je_xor: invert B cells ending before window cell C on the cursor row.
je_xor: ld a,(je_x0v)
        add a,c
        sub b
        ld c,a                  ; first screen cell
        call csr_row            ; keeps BC
        jp kv_xor
