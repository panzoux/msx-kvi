;==============================================================
; vfont.asm - MSXView-compatible kanji font cartridge and HAL NOTE (12-dot kanji,
;   6-dot half-width; e.g. k12x8shn.rom). ROM only, 240KB, ASCII8
;   mapper: bank registers at 6000h (4000h-5FFFh), 6800h (6000h-7FFFh),
;   7000h, 7800h; 30 banks of 8KB; bank 0 after reset (header 'AB' at
;   4000h, 'MSXViewKROM' at 4010h). A glyph is 3 bytes per 2 rows (12
;   bits a row, left = MSB): 18 bytes for 12x12, 12 bytes for 12x8.
;   Layout (file offset; ku/ten = JIS - 2020h, 96 slots a ku):
;                    12x12                      12x8
;     20h-7Fh        2000h + (c-20h)*18         24000h + (c-20h)*12
;     ku 1-8         26C0h + idx*18             24480h + idx*12
;     A0h-DFh        5CC0h + (c-A0h)*18         26880h + (c-A0h)*12
;     ku 16-47       6800h + idx*18             27000h + idx*12
;     ku 48-84       14000h + idx*18            30000h + idx*12
;   idx = (ku - first ku of the range) * 96 + ten. None for ku 9-15,
;   85-94 and the half-width codes 00h-1Fh, 80h-9Fh, E0h-FFh.
;   HAL NOTE (HAL Laboratory 1987, 1MB; header 'AB' at 4000h, 'HN' at 4010h in bank
;   0): the same glyph format, other places (file offsets; 12x12: 2E000h, 2E6C0h,
;   31CC0h, 32800h, no ku 48-84; 12x8: F4000h, F4480h, F6880h, F7000h, no ku
;   48-84). Its mapper has 8KB banks too, the registers at 4FFFh (4000h-5FFFh),
;   6FFFh (6000h-7FFFh), 8FFFh and AFFFh. Bit 7 of 4FFFh would put SRAM in page 0
;   and bit 7 of 6FFFh would make 2KB sub-banks; the banks only go up to 7Fh, so
;   the plain bank numbers never set it. A write to 4FFFh while page 1 shows the
;   cartridge is a register write and nothing else.
;   Needs no RAM block. The 12-dot screen (kanji2.asm) reads its glyphs a group at
;   a time: vf_open, then for each glyph vf_addr and vf_bank, vf_close;
;   vf_glyph reads one (into vf_buf) for the tests. Everything that runs between
;   vf_open and vf_close lies below 4000h (page 1 is the cartridge then).
;   The font descriptor: what differs between font cartridges is only the places
;   of the two bank registers and the range tables. vf_find sets them for the
;   cartridge it finds: the register addresses are patched into the two
;   "ld (nnnn),a" of vf_bank (the code runs from RAM), vf_tab points at the tables.
;   A table has 5 entries, one a range in the order 20h-7Fh, ku 1-8, A0h-DFh, ku
;   16-47, ku 48-84 (VFENT: the bank, the offset in it); bank FFh = the range is
;   not in the font. vf_tab holds the addresses of the 12x12 table and the 12x8 one.
;==============================================================

; The variables. The code that switches page 1 to the cartridge runs in
; page 0 and may only touch memory outside page 1, so the area (vf_vars,
; the first thing in the workspace, see vars.asm) must lie below 4000h.
VF_CHUNK equ 9                  ; glyphs of the 12-dot screen read in one window (kanji2.asm): DI for 10 ms at kh=12
VF_VARS_SIZE equ 26+3*VF_CHUNK+1+2+4+1
vf_buf  equ vf_vars             ; glyph, 18 bytes
vf_slot equ vf_vars+18          ; slot of the cartridge (bit 7: expanded), FFh: none
vf_p1   equ vf_vars+19          ; its primary slot, in the page 1 position of port A8h
vf_p3   equ vf_vars+20          ; the same in the page 3 position
vf_s1   equ vf_vars+21          ; its subslot, in the page 1 position of the subslot register
vf_sv   equ vf_vars+22          ; port A8h before the switch
vf_sv2  equ vf_vars+23          ; subslot register before the switch
vf_lp   equ vf_vars+24          ; (word) the 12-dot screen's glyph list: where it is while the window is open
vf_list equ vf_vars+26          ; 3 bytes a glyph: ten / 1-byte code, ku, cell + 1; a 0 byte ends the list
k_w12   equ vf_vars+26+3*VF_CHUNK+1     ; the 12-dot screen's height: 8 / 12 (0: not that screen). Read in the window
vf_o    equ k_w12+1             ; kh=12: the first scanline of the row being drawn in its tile: 0 (even rows) / 4 (odd)
vf_kind equ vf_o+5              ; 0: MSXView font cartridge, 1: HAL NOTE, 2: direct-read cartridge (kfont.asm) (set by vf_find with vf_slot)
vf_tab  equ vf_o+1              ; (2 words) the font's range tables: the 12x12 one, the 12x8 one (5 * 3 bytes each)

; vf_find: look for a font cartridge in every slot, the subslots of expanded
;   slots too: 'AB' at 4000h and 'MSXViewKROM' or 'HN' at 4010h. Sets vf_slot
;   (FFh: none), vf_kind and the values vf_glyph switches with, and the font
;   descriptor (vf_tab, the bank register addresses in vf_bank).
vf_find:
        ld c,0                  ; primary slot
.pri:   ld hl,EXPTBL
        ld e,c
        ld d,0
        add hl,de
        ld a,(hl)
        and 80h                 ; expanded: 4 subslots
        ld b,1
        jr z,.n
        ld b,4
.n:     or c
        ld d,a                  ; slot id
.sub:   ld a,d
        ld (vf_slot),a          ; the slot being tried
        push bc
        push de
        call vf_chk
        pop de
        pop bc
        jr z,.found
        ld a,d
        add a,4                 ; next subslot
        ld d,a
        djnz .sub
        inc c
        ld a,c
        cp 4
        jr c,.pri
        call vf_tgk             ; none: a direct-read cartridge's copy of the font? (kfont.asm)
        ret nc
        ld a,0FFh
        ld (vf_slot),a
        ret
.found: ld a,c
        add a,a
        add a,a
        ld (vf_p1),a
        ld a,c
        rrca
        rrca
        ld (vf_p3),a
        ld a,d
        and 0Ch
        ld (vf_s1),a
        ld a,(vf_kind)
        or a
        jr nz,.hn
        ld hl,vf_t12_msxview    ; the font descriptor of the MSXView cartridge
        ld (vf_tab),hl
        ld hl,vf_t8_msxview
        ld (vf_tab+2),hl
        ld hl,6000h             ; its bank registers
        ld (vf_bank+1),hl
        ld hl,6800h
        ld (vf_bank2+1),hl
        ret
.hn:    ld hl,vf_t12_halnote    ; HAL NOTE
        ld (vf_tab),hl
        ld hl,vf_t8_halnote
        ld (vf_tab+2),hl
        ld hl,4FFFh
        ld (vf_bank+1),hl
        ld hl,6FFFh
        ld (vf_bank2+1),hl
        ret

; vf_chk: Z if the slot in vf_slot holds a font cartridge (vf_kind: which). RDSLT one
;   byte at a time.
vf_chk: ld hl,4000h
        ld de,vf_sig
        ld b,2
        call vf_cmp
        ret nz
        ld hl,4010h
        ld b,11
        push hl
        push de
        call vf_cmp
        pop de                  ; (the flags stay)
        pop hl
        jr nz,.hn
        xor a                   ; MSXView
        ld (vf_kind),a
        ret
.hn:    ld de,vf_sig_hn
        ld b,2
        call vf_cmp
        ret nz
        ld a,1                  ; HAL NOTE (the flags stay: Z)
        ld (vf_kind),a
        ret
; vf_cmp: B bytes at HL (in slot vf_slot) = those at DE? Z if equal.
vf_cmp: push bc
        push de
        push hl
        ld a,(vf_slot)
        call RDSLT
        ei
        pop hl
        pop de
        ld c,a
        ld a,(de)
        cp c
        pop bc
        ret nz
        inc hl
        inc de
        djnz vf_cmp
        ret
vf_sig: db "ABMSXViewKROM"
vf_sig_hn: db "HN"

; vf_addr: B = the height (12 or 8), D = ku (JIS high - 20h, as k_kuten gives it;
;   0 = a 1-byte code), E = ten (JIS low - 20h) or the 1-byte code -> D = the bank
;   the glyph starts in, HL = its address in page 1 (4000h-5FFFh), BC = its size
;   (18 or 12 bytes). NC. Carry: no such glyph (ku 9-15, 85 and up, 00h-1Fh,
;   80h-9Fh, E0h-FFh, or a range the font lacks: bank FFh in its table). Destroys A, E.
;   Page 1 must show the glyph as 4000h-5FFFh = that bank and 6000h-7FFFh = the
;   next one (vf_bank), so one that crosses a bank boundary is read in one piece.
vf_addr:
        ld a,b
        cp 12
        ld c,18                 ; C = the glyph's size
        ld hl,(vf_tab)          ; the 12x12 table
        jr z,.t12
        ld c,12
        ld hl,(vf_tab+2)        ; the 12x8 table
.t12:   ld a,d
        or a
        jr z,.half
        cp 85                   ; ku 85-94: none (carry)
        ccf
        ret c
        ld b,4                  ; B = the range: 0 20h-7Fh, 1 ku 1-8, 2 A0h-DFh,
        cp 48                   ;   3 ku 16-47, 4 ku 48-84
        jr c,.k2
        sub 48
        jr .go
.k2:    ld b,3
        cp 16
        jr c,.k1
        sub 16
        jr .go
.k1:    cp 9                    ; ku 9-15
        ccf
        ret c
        ld b,1
        dec a
        jr .go
.half:  ld a,e
        sub 20h
        ld b,0
        cp 60h
        jr c,.h
        ld a,e
        sub 0A0h
        ld b,2
        cp 40h
        ccf
        ret c
.h:     ld e,a                  ; slot in the range
        xor a
; A = ku - first ku of the range, E = ten: idx = A * 96 + E, offset =
;   the range's base + idx * 18
.go:    ld d,a
        ld a,b
        add a,a
        add a,b                 ; 3 bytes a table entry
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        push hl                 ; the entry: bank, offset in it (word)
        ld b,e
        ld l,d
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl               ; * 32
        ld d,h
        ld e,l
        add hl,hl
        add hl,de               ; * 96
        ld e,b
        ld d,0
        add hl,de               ; idx
        add hl,hl
        ld d,h
        ld e,l
        add hl,hl
        add hl,de               ; * 6
        ld d,h
        ld e,l
        add hl,hl               ; * 12
        bit 4,c
        jr z,.sz
        add hl,de               ; * 18
.sz:    pop de
        ld a,(de)
        inc a
        scf
        ret z                   ; FFh: the font lacks the range
        dec a
        ld b,a                  ; bank of the base
        inc de
        ld a,(de)
        add a,l
        ld l,a
        inc de
        ld a,(de)
        adc a,h
        ld h,a                  ; offset from that bank's start (< 10000h)
        rlca
        rlca
        rlca
        and 7
        add a,b
        ld d,a                  ; bank
        ld a,h
        and 1Fh
        or 40h
        ld h,a                  ; HL = address in page 1 (4000h-5FFFh); NC
        ld b,0                  ; BC = C = the size
        ret

; vf_open: DI; page 1 = the cartridge (until vf_close); the caller sets the
;   banks (vf_bank).
;   Destroys A, E. The page 3 slot is the cartridge's for a moment when it is in an
;   expanded slot, to switch its subslot register at FFFFh: no PUSH or CALL then
;   (the stack is in page 3); the RET is after it, with page 3 back.
vf_open:
        ld a,(vf_kind)
        cp 2
        jp z,vf_topen           ; direct-read cartridge: no slot to switch (kfont.asm)
        ld a,(vf_slot)
        add a,a                 ; carry: expanded slot
        di
        in a,(0A8h)
        ld (vf_sv),a
        jr nc,.p1
        and 3Fh                 ; expanded: page 3 = its primary slot for a
        ld e,a                  ;   moment, FFFFh is then its subslot register
        ld a,(vf_p3)            ;   (reads back inverted)
        or e
        out (0A8h),a
        ld a,(0FFFFh)
        cpl
        ld (vf_sv2),a
        and 0F3h
        ld e,a
        ld a,(vf_s1)
        or e
        ld (0FFFFh),a
        ld a,(vf_sv)
.p1:    and 0F3h
        ld e,a
        ld a,(vf_p1)
        or e
        out (0A8h),a            ; page 1 = the cartridge
        ret

; vf_close: the banks back at 0 (vf_find reads the header at 4000h), then the
;   slots (and the subslot register) as they were; EI. Destroys A, E.
vf_close:
        ld a,(vf_kind)
        cp 2
        jp z,vf_tclose
        xor a
        call vf_bank            ; the first window 0 (the second 1 for a moment)
        xor a
        call vf_bank2           ; the second window 0
        ld a,(vf_slot)
        add a,a
        jr nc,.r1
        ld a,(vf_sv)
        and 3Fh
        ld e,a
        ld a,(vf_p3)
        or e
        out (0A8h),a
        ld a,(vf_sv2)
        ld (0FFFFh),a
.r1:    ld a,(vf_sv)
        out (0A8h),a
        ei
        ret

; vf_glyph: B = height (12 or 8), D = ku, E = ten or the 1-byte code (as vf_addr)
;   -> HL = vf_buf: the glyph, 18 bytes (12x12) or 12 bytes (12x8; the rest
;   of vf_buf is left as it was). NC. Carry: no such glyph (or no
;   cartridge): vf_buf is all zero. Destroys AF, BC, DE. Interrupts are
;   enabled when it returns after a glyph was read (not after "none").
;   (One glyph at a time, for the tests: the 12-dot screen reads several in a
;   window, kanji2.asm.)
vf_glyph:
        ld a,(vf_slot)
        inc a
        jr z,.none
        call vf_addr
        jr c,.none
        call vf_open
        ld a,d
        call vf_bank
        ld de,vf_buf
        ldir
        call vf_close
        ld hl,vf_buf
        or a
        ret
.none:  ld hl,vf_buf
        ld de,vf_buf+1
        ld bc,17
        ld (hl),0
        ldir
        ld hl,vf_buf
        scf
        ret

; vf_bank: A = a bank -> 4000h-5FFFh = it, 6000h-7FFFh = the next one. The addresses
;   of the two bank registers are the operands of the two LDs (vf_find patches
;   them: self-modifying). vf_bank2 alone sets only the second window to the A it
;   gets (vf_close). Destroys A. Runs with page 1 = the cartridge, so below 4000h.
vf_bank:
        ld (6000h),a
        inc a
vf_bank2:
        ld (6800h),a
        ret

; the range tables: bank, offset in the bank (= file offset >> 13, & 1FFFh)
        MACRO VFENT ofs
        db (ofs)>>13
        dw (ofs)&1FFFh
        ENDM
        MACRO VFNONE            ; the font lacks the range
        db 0FFh
        dw 0
        ENDM
vf_t12_msxview:
        VFENT 2000h             ; 12x12: 20h-7Fh
        VFENT 26C0h             ; ku 1-8
        VFENT 5CC0h             ; A0h-DFh
        VFENT 6800h             ; ku 16-47
        VFENT 14000h            ; ku 48-84
vf_t8_msxview:
        VFENT 24000h            ; 12x8: 20h-7Fh
        VFENT 24480h            ; ku 1-8
        VFENT 26880h            ; A0h-DFh
        VFENT 27000h            ; ku 16-47
        VFENT 30000h            ; ku 48-84
vf_t12_halnote:                 ; HAL NOTE (no ku 48-84)
        VFENT 2E000h            ; 12x12: 20h-7Fh
        VFENT 2E6C0h            ; ku 1-8
        VFENT 31CC0h            ; A0h-DFh
        VFENT 32800h            ; ku 16-47
        VFNONE                  ; ku 48-84
vf_t8_halnote:
        VFENT 0F4000h           ; 12x8: 20h-7Fh
        VFENT 0F4480h           ; ku 1-8
        VFENT 0F6880h           ; A0h-DFh
        VFENT 0F7000h           ; ku 16-47
        VFNONE                  ; ku 48-84

vf_win_end:                     ; (vf_addr with its tables, vf_bank, vf_open and vf_close must lie below 4000h: they run with page 1 = the cartridge)
