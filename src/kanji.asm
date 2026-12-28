;==============================================================
; kanji.asm - the SCREEN 6 kanji screen (MSX2 and later; no kanji
;   driver needed). The GRAPHIC2 kanji screen is in kanji2.asm.
;   SCREEN 6 (512x212, 4 colours): 64 columns x 13 rows of 8x16
;   cells. ANK = BIOS 8x8 font doubled vertically (font copy in VRAM
;   page 1), kanji = 16x16 read straight from the kanji ROM
;   (ports D8h/D9h = JIS level 1 + symbols, DAh/DBh = level 2).
;   A text row is k_rh scanlines x 128 bytes (16: 2048) contiguous VRAM
;   bytes, composed in RAM (k_hi page) and written in one burst.
;   Scrolling is the VDP vertical scroll register R#23 over a ring
;   of 256 scanlines (k_ln: row r is at (k_top + r) * k_rh, modulo
;   256): a one line scroll only draws the new row and the status row.
;   80 columns of 6 dots: with the kanji ROM (kanji=6: the 16 dot glyphs
;   squeezed to 12) or the MSXView font (kanji=8 / 7, k_w12 = 8 / 12: rows of
;   8 / 12 scanlines, 26 / 17 rows; k_ank12, k_kanji12). A row of 12 or
;   8 scanlines can cross the end of the ring: k_row and k_vcmd go on
;   at scanline 0 (not into page 1, the font).
;   RAM block (ENG_SIZE, reserved at startup when a kanji ROM is
;   present): row image 2048 bytes at k_hi<<8, expand tables TL/TR
;   (256 bytes each) at k_hi+8 / k_hi+9. On MSX1 the block is G2_SIZE
;   (kanji2.asm: the GRAPHIC2 row image only).
;==============================================================

K_COLS  equ 64
K_ROWS  equ 13
ENG_PAGES equ 12                ; SCREEN 6 block: row image 8 pages + 4 tables
ENG_SIZE equ ENG_PAGES*256+256  ; + up to 255 for page alignment

; hw_detect: VDP ports, MSX version, kanji ROM. Sets vdp_rd/vdp_wr,
;   is_msx2, k_ok, k_jis2.
hw_detect:
        ld a,(EXPTBL)
        ld hl,VDP_WR
        call RDSLT
        ei
        ld (vdp_wr),a
        ld a,(EXPTBL)
        ld hl,VDP_RD
        call RDSLT
        ei
        ld (vdp_rd),a
        ld a,(EXPTBL)
        ld hl,MSXVER
        call RDSLT
        ei
        ld (is_msx2),a
        call vf_find            ; font cartridge (before the kanji ROM checks return)
        ld a,(vf_slot)
        inc a
        jr z,.nohn
        ld a,(vf_kind)
        dec a                   ; HAL NOTE only (not 0 MSXView, 2 direct-read cartridge)
        jr nz,.nohn
        ; HAL NOTE has a kanji ROM of its own on ports D8h-DBh, off after a reset and switched on by
        ; a write to C000h (bit 0: level 1, bit 1: level 2). Never on for a level the machine has: both
        ; ROMs would drive the bus. hn_boot = the levels HAL NOTE had on when VI started (restored at exit).
        call k_levels
        ld (hn_boot),a          ; p: the levels that answer now
        xor a
        call hn_wr              ; HAL NOTE's off
        call k_levels           ; q: the machine's own
        cpl
        and 3
        ld b,a                  ; the levels the machine lacks
        ld a,(hn_boot)
        and b
        ld (hn_boot),a          ; p AND NOT q
        ld a,b
        call hn_wr              ; those on
.nohn:  call k_levels
        or a
        call z,k_cartfind       ; no kanji ROM: a direct-read cartridge's font (A = 3)
        rrca                    ; carry: level 1; A bit 0: level 2
        jr c,.k
        ld a,(vf_slot)          ; no kanji ROM: MSX-JE does not need one (its window is VI's own text, drawn on
        inc a                   ;   whatever kanji screen there is), so with a 12-dot font cartridge it can be used
        ret z
        jp je_detect
.k:     and 1
        push af
        ld a,1
        ld (k_ok),a
        call je_detect          ; MSX-JE (kana-kanji conversion)
        pop af
        ld (k_jis2),a           ; (only with level 1)
        ret

; k_levels: the kanji ROMs that answer on ports D8h-DBh now -> A: bit 0 = level 1, bit 1 = level 2. A ROM is
;   there when the 32 bytes of a glyph that is a kanji in every ROM (level 1: ku 16 ten 1, glyph 1025; level 2: glyph 1,
;   ku 48 ten 1) are not all alike: an absent one reads FFh (or something as constant), whatever the typeface (HAL
;   NOTE's own ROM need not be the machine's). Destroys C, D, E.
k_levels:
        ld e,0
        ld a,1
        out (0D8h),a
        ld a,16
        out (0D9h),a
        ld c,0D9h
        call k_glyph
        jr z,.l2
        inc e
.l2:    ld a,1
        out (0DAh),a
        xor a
        out (0DBh),a
        ld c,0DBh
        call k_glyph
        jr z,.r
        set 1,e
.r:     ld a,e
        ret

; k_glyph: C = a kanji ROM's data port, its address set -> Z if the 32 bytes of the glyph are all the same. Destroys A, B, D.
k_glyph:
        in a,(c)
        ld d,a
        ld b,31
.l:     in a,(c)
        cp d
        jr nz,.d
        djnz .l
        ret                     ; Z: all the same
.d:     or 1                    ; NZ
        ret

; hn_wr: A = the value for HAL NOTE's kanji ROM switch (write only, C000h). Page 3 is HAL NOTE's slot
;   for the write (the subslot register at FFFFh too, if the slot is expanded: read inverted). The stack
;   is in page 3, so no PUSH / POP / CALL / RET between the two OUTs; the code and the variables are
;   below C000h. DI, then EI. Destroys A, BC, DE.
hn_wr:  di
        ld b,a
        in a,(0A8h)
        ld c,a                  ; C = port A8h before
        and 3Fh
        ld e,a
        ld a,(vf_p3)
        or e
        out (0A8h),a            ; page 3 = HAL NOTE's primary slot
        ld a,(vf_slot)
        add a,a
        jr nc,.w
        ld a,(0FFFFh)           ; expanded: its subslot register
        cpl
        ld d,a                  ; D = before
        and 3Fh
        ld e,a
        ld a,(vf_s1)            ; its subslot, in the page 1 position (bits 3-2): to the page 3 one
        rlca
        rlca
        rlca
        rlca
        and 0C0h
        or e
        ld (0FFFFh),a
.w:     ld a,b
        ld (0C000h),a
        ld a,(vf_slot)
        add a,a
        jr nc,.r
        ld a,d
        ld (0FFFFh),a
.r:     ld a,c
        out (0A8h),a
        ei
        ret

; hn_restore: HAL NOTE's kanji ROM switch as it was at the start (hn_boot), if HAL NOTE is there.
hn_restore:
        ld a,(vf_slot)
        inc a
        ret z
        ld a,(vf_kind)
        dec a
        ret nz
        ld a,(hn_boot)
        jr hn_wr

; vi_exit: back to DOS (the one way out: the screen is already restored).
vi_exit:
        call hn_restore
        jp 0

; k_scan: NZ if the first 4KB of the text has a Shift_JIS 2-byte character.
k_scan: ld hl,(gap_start)
        call ofs_hl
        call k_cap
        ld hl,(buf_start)
        call k_seg
        ret nz
        ld hl,(buf_end)
        ld de,(gap_end)
        or a
        sbc hl,de
        call k_cap
        ld hl,(gap_end)
; k_seg: HL = address, BC = count. NZ if a lead byte + trail byte is found.
k_seg:  ld a,b
        or c
        ret z
        ld a,(hl)
        inc hl
        dec bc
        cp 81h
        jr c,k_seg
        call is_lead
        jr nc,k_seg
        ld a,b
        or c
        ret z
        ld a,(hl)
        call is_trail
        jr nc,k_seg
        or 1
        ret
; k_cap: HL = length -> BC = min(HL, 1000h)
k_cap:  ld a,h
        cp 10h
        jr c,.o
        ld hl,1000h
.o:     ld b,h
        ld c,l
        ret

; k_font: HL = VRAM address: the BIOS font (CGTBL, 2048 bytes) is copied
;   there, 64 bytes at a time through rowbuf (vram_put keeps the TMS9918
;   pace). RDSLT destroys HL, BC and DE.
k_font: push hl
        ld hl,0004h             ; CGTBL: BIOS font pointer
        ld a,(EXPTBL)
        call RDSLT
        ei
        ld (k_fp),a
        ld hl,0005h
        ld a,(EXPTBL)
        call RDSLT
        ei
        ld (k_fp+1),a
        pop hl
        ld b,32                 ; 32 x 64 bytes
.blk:   push bc
        push hl
        ld de,rowbuf
        ld b,64
.f:     push bc
        push de
        ld hl,(k_fp)
        ld a,(EXPTBL)
        call RDSLT
        ei
        pop de
        ld (de),a
        inc de
        ld hl,(k_fp)
        inc hl
        ld (k_fp),hl
        pop bc
        djnz .f
        pop hl
        push hl
        ld de,rowbuf
        ld bc,64
        call vram_put
        pop hl
        ld de,64
        add hl,de
        pop bc
        djnz .blk
        ret

; k_prep: BIOS font (2KB) -> VRAM 8000h, expand tables TL/TR.
k_prep: ld c,0                  ; TL[v] / TR[v]: hi / lo nibble as 4 pixels
.g:     ld a,c
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        call .ex
        ld d,a
        ld a,c
        and 0Fh
        call .ex
        ld e,a
        ld a,(k_hi)
        add a,8
        ld h,a
        ld l,c
        ld (hl),d
        inc h
        ld (hl),e
        ld a,c                  ; SQH/SQL[v]: one half of a 2-byte character row
        ld b,a                  ; squeezed to 6 dots (a, b|c, d, e, f|g, h) and
        add a,a                 ; expanded to 12 bits of 2bpp
        or b
        ld e,a                  ; u = v | v<<1
        ld a,b
        and 80h
        rrca
        rrca
        ld d,a
        ld a,e
        and 40h
        rrca
        rrca
        or d
        ld d,a
        ld a,b
        and 18h
        rrca
        or d
        ld d,a
        ld a,e
        and 04h
        rrca
        or d
        ld d,a
        ld a,b
        and 1
        or d
        ld d,a                  ; 6 bits
        srl a
        srl a
        call .ex
        ld e,a                  ; SQH = first 4 pixels
        ld a,d
        and 3
        add a,a
        add a,a
        call .ex
        and 0F0h
        ld d,a                  ; SQL = last 2 pixels in the high nibble
        ld a,(k_hi)
        add a,10
        ld h,a
        ld l,c
        ld (hl),e
        inc h
        ld (hl),d
        inc c
        jr nz,.g
        ld hl,8000h             ; BIOS font -> VRAM page 1
        call k_font
        ld a,1
        ld (k_fontok),a
        ret
.ex:    ld hl,exptab
        add a,l
        ld l,a
        ld a,0
        adc a,h
        ld h,a
        ld a,(hl)
        ret

exptab: db 00h,03h,0Ch,0Fh,30h,33h,3Ch,3Fh,0C0h,0C3h,0CCh,0CFh,0F0h,0F3h,0FCh,0FFh
pal_k:  db 00h,00h, 22h,02h, 55h,05h, 77h,07h  ; black, greys, white
pal_d:  db 00h,00h, 00h,00h, 11h,06h, 33h,07h  ; MSX2 default entries 0-3
clr_cmd: dw 0,0,512,256         ; HMMV: clear page 0
        db 0,0,0C0h

; k_geom: columns / cell width from k_m80 (0 = 64 x 8 dots, 1 = 80 x 6 dots), the
;   rows from k_w12 (0: 16 scanlines, 13 rows; the 12-dot screens: 12 / 8 scanlines, 17 / 26 rows).
k_geom: ld a,(k_m80)
        or a
        ld a,K_COLS
        ld c,8
        jr z,.g
        ld a,80
        ld c,6
.g:     ld (scr_w),a
        ld (vstride),a
        ld a,c
        ld (k_cw),a
        ld a,(k_w12)
        ld bc,0D0Fh             ; B = rows, C = the mask of k_top: 16 scanlines, 13 rows
        or a
        jr z,.h
        ld c,63
        ld b,17
        cp 12
        jr z,.h
        ld b,26
.h:     ld a,(k_w12)
        or a
        jr nz,.r
        ld a,16
.r:     ld (k_rh),a
        ld a,c
        ld (k_tm),a
        ld a,b
        ld (scr_h),a
        dec a
        ld (txt_rows),a
        ret

; k_mulcw: A = cells -> HL = dots (cell width 8 or 6). Destroys A, DE.
k_mulcw:
        ld l,a
        ld h,0
        ld a,(k_m80)
        or a
        jr nz,.six
        add hl,hl
        add hl,hl
        add hl,hl
        ret
.six:   ld d,h
        ld e,l
        add hl,hl
        add hl,de
        add hl,hl
        ret

; k_reset: new geometry while on the kanji screen: clear, ring at 0.
k_reset:
        ld hl,clr_cmd
        call k_vcmd
        xor a
        ld (k_top),a
        ld (k_cur_on),a
        ld b,a
        ld a,(vdp_wr)
        inc a
        ld c,a
        di
        out (c),b
        ld a,80h+23
        out (c),a
        ei
        ret

; SCREEN 6 backend (this file); GRAPHIC2 is G2VEC in kanji2.asm.
K6VEC:  jp k_row
        jp k_csr
        jp k_cur_off
        jp k_scr_up
        jp k_scr_down
        jp k6_xor
        jp k_off
        jp k_ank
        jp k_kanji
        jp k_kanji              ; kv_knar: not used on SCREEN 6

; k_setvec: HL = K6VEC / G2VEC -> k_vec.
k_setvec:
        ld de,k_vec
        ld bc,k_vec_end-k_vec
        ldir
        ret

; The kanji screens, k_num (:set kanji=N):
;   1  GRAPHIC2 32 x 12   16-dot glyphs                          kanji ROM
;   2  GRAPHIC2 32 x 12   a 2-byte character in one cell         kanji ROM
;   3  GRAPHIC2 40 x 16   12 x 12 dots                           12-dot font
;   4  GRAPHIC2 40 x 24   12 x 8 dots                            12-dot font
;   5  SCREEN 6 64 x 13   16-dot glyphs                          MSX2, kanji ROM
;   6  SCREEN 6 80 x 13   16-dot glyphs squeezed to 12           MSX2, kanji ROM
;   7  SCREEN 6 80 x 17   12 x 12 dots                           MSX2, 12-dot font
;   8  SCREEN 6 80 x 26   12 x 8 dots                            MSX2, 12-dot font

; k_defs: the kanji screen at start: 2 on MSX1, 5 on MSX2 and later; without a
;   kanji ROM but with a 12-dot font 3 / 7.
k_defs: ld bc,0205h
        ld a,(k_ok)
        or a
        jr nz,.s
        ld a,(vf_slot)
        inc a
        jr z,.s
        ld bc,0307h
.s:     ld a,(is_msx2)
        or a
        ld a,b
        jr z,.w
        ld a,c
.w:     ld (k_num),a
        ret

; k_avail: C = 1 .. 8: NZ if this machine has that screen, else Z and HL = the
;   message that says why not. Keeps BC, DE.
k_avail:
        ld a,c
        cp 5
        jr c,.g2
        ld a,(is_msx2)
        or a
        ld hl,msg_msx1
        ret z
.g2:    ld a,c
        dec a
        and 2                   ; 3, 4, 7, 8: the 12-dot font
        ld hl,msg_nokanji
        ld a,(k_ok)
        jr z,.r
        ld hl,msg_nofont
        ld a,(vf_slot)
        inc a
.r:     or a
        ret

; k_setn: k_num -> k_m80 (80 columns), k_nar (one cell) and k_w12 (the 12-dot
;   screens' height, 0 on the others). C if it is a GRAPHIC2 one. Keeps DE, HL.
k_setn: ld a,(k_num)
        ld c,a
        cp 6
        ccf
        ld a,0
        adc a,a
        ld (k_m80),a
        ld a,c
        cp 2
        ld a,0
        jr nz,.n
        inc a
.n:     ld (k_nar),a
        ld a,c
        dec a
        and 3
        sub 2
        ld a,0
        jr c,.w
        ld a,12
        jr z,.w
        ld a,8
.w:     ld (k_w12),a
        ld a,c
        cp 5
        ret

; k_auto: show the kanji screen k_num (from another mode).
k_auto: call k_setn
        jp c,g2_on
; k_on: switch to the SCREEN 6 kanji screen (after k_setn). k_auto runs into it.
k_on:   ld a,(k_fontok)
        or a
        call z,k_prep
        ld a,(RG8SAV)
        ld (sv_rg8),a
        ld a,(RG9SAV)
        ld (sv_rg9),a
        ld a,6
        ld ix,CHGMOD
        call call_bios
        ld a,(sv_rg8)           ; sprites off: faster VDP commands
        or 2
        ld b,a
        ld c,8
        call k_wrvdp
        ld a,(sv_rg9)           ; 212 lines
        or 80h
        ld b,a
        ld c,9
        call k_wrvdp
        ld a,(RG7SAV)           ; colour 0 shows the backdrop: make it black
        ld (sv_rg7),a
        ld b,0
        ld c,7
        call k_wrvdp
        ld hl,pal_k
        call k_pal
        ld hl,clr_cmd
        call k_vcmd
        ld a,1
        ld (is_kanji),a
        xor a
        ld (k_g2),a
        ld (k_top),a
        ld (k_cur_on),a
        ld (u_valid),a
        ld hl,K6VEC
        call k_setvec
        call k_geom             ; (also the rows: scr_h, txt_rows)
        jp vdp_init

; k_off: leave the kanji screen state (VDP registers, palette). The
;   caller re-initialises a text screen.
k_off:  ld hl,pal_d
        call k_pal
        ld a,(sv_rg9)
        ld b,a
        ld c,9
        call k_wrvdp
        ld a,(sv_rg8)
        ld b,a
        ld c,8
        call k_wrvdp
        ld a,(sv_rg7)
        ld b,a
        ld c,7
        call k_wrvdp
        ld b,0                  ; R#23 = 0
        ld c,23
        call k_wrvdp
        xor a
        ld (is_kanji),a
        ld (k_cur_on),a
        ld (k_w12),a
        ld (k_fontok),a         ; the undo store may overwrite VRAM page 1
        ld (u_valid),a
        ret

; k_wrvdp: B = data, C = register (BIOS WRTVDP keeps the shadow).
k_wrvdp:
        ld ix,WRTVDP
        jp call_bios

; k_pal: HL = 8 bytes: palette entries 0-3.
k_pal:  ld a,(vdp_wr)
        inc a
        ld c,a
        di
        xor a
        out (c),a
        ld a,90h                ; R#16 = 0
        out (c),a
        inc c                   ; palette port
        ld b,8
        otir
        ei
        ret

; k_wait: wait for the VDP command engine.
k_wait: ld a,(vdp_wr)
        inc a
        ld c,a
        di
        ld a,2
        out (c),a
        ld a,8Fh
        out (c),a
        in a,(c)
        push af
        xor a
        out (c),a
        ld a,8Fh
        out (c),a
        ei
        pop af
        rra
        jr c,k_wait
        ret

; k_vcmd: HL = 11 bytes for R#36..46 (DX DY NX NY CLR ARG CMD). A rectangle that goes past
;   scanline 255 (the end of page 0: the 12-dot screens' rows of 12 / 8 scanlines in the
;   ring of 256) is sent as two, to 255 and from 0; the 11 bytes are left as they were.
k_vcmd: push hl
        pop ix
        ld a,(ix+2)             ; DY
        add a,(ix+6)            ; + NY
        jr nc,k_vc1
        jr z,k_vc1              ; (ends at 255)
        ld e,a                  ; E = the scanlines past 255
        ld b,(ix+2)
        ld c,(ix+6)
        push bc                 ; DY, NY
        ld a,c
        sub e
        ld (ix+6),a
        push de
        push ix
        call k_vc1              ; HL = the 11 bytes: DY to 255
        pop ix
        pop de
        ld (ix+2),0
        ld (ix+6),e
        push ix
        pop hl
        call k_vc1              ; from 0, E scanlines
        pop bc
        ld (ix+2),b
        ld (ix+6),c
        ret
k_vc1:  push hl
        call k_wait
        pop hl
        ld a,(vdp_wr)
        inc a
        ld c,a
        di
        ld a,36
        out (c),a
        ld a,80h+17             ; R#17 = 36, auto increment
        out (c),a
        inc c
        inc c
        ld b,11
        otir
        ei
        ret


; k_setadr: B = lead byte, C = trail byte (Shift_JIS) -> kanji ROM
;   address set; C = read port (D9h / DBh). Carry: no such glyph.
;   ROM slot = ku*96 + low (ku = JIS high - 20h, low = JIS low - 20h);
;   level 1 kanji (ku >= 10h) sit 512 lower, level 2 (ku >= 30h) on
;   ports DAh/DBh starting at slot 0.
k_setadr:
        call k_kuten
        ld a,d
        cp 55h                  ; JIS rows above 74h: none
        jr k_setad2
; k_kuten: B = lead, C = trail (Shift_JIS) -> D = ku (JIS high - 20h),
;   E = low (JIS low - 20h). Destroys A.
k_kuten:
        ld a,b
        cp 0E0h
        jr c,.a
        sub 40h
.a:     sub 81h
        add a,a
        inc a
        ld d,a                  ; ku
        ld a,c
        cp 9Fh
        jr c,.l
        inc d
        sub 9Eh
        jr .k
.l:     cp 80h
        jr c,.l2
        sub 40h
        jr .k
.l2:    sub 3Fh
.k:     ld e,a                  ; low
        ret
k_setad2:
        jr nc,.none
        cp 30h
        jr nc,.j2
        push de
        call .mul
        pop de
        ld a,d
        cp 10h
        jr c,.p1
        dec h
        dec h
.p1:    ld b,0D8h
        jr .out
.j2:    ld a,(k_jis2)
        or a
        jr z,.none
        ld a,d
        sub 30h
        ld d,a
        call .mul
        ld b,0DAh
.out:   ld a,(k_cart)
        or a
        jr nz,.cart
        ld a,l
        and 3Fh
        ld c,b
        out (c),a
        add hl,hl
        add hl,hl
        inc c
        out (c),h
        or a
        ret
.cart:  ld a,b                  ; HL = glyph number within the level
        cp 0DAh
        jp nz,k_cfetch
        set 4,h                 ; level 2: + 4096
        jp k_cfetch
.mul:   ld l,d
        ld h,0
        ld b,h
        ld c,l
        add hl,hl
        add hl,bc               ; * 3
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl               ; * 96
        ld d,0
        add hl,de
        ret
.none:  scf
        ret

; k_gly8: A = character -> k_gly = its 8 font bytes (font copy in VRAM).
k_gly8: ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        ld a,(vdp_wr)
        inc a
        ld c,a
        di
        ld a,2                  ; R#14 = 2: VRAM 8000h..BFFFh
        out (c),a
        ld a,8Eh
        out (c),a
        out (c),l
        ld a,h
        and 3Fh
        out (c),a
        ld a,(vdp_rd)
        ld c,a
        ld hl,k_gly
        ld b,8
        inir
        ei
        ret

; k_ank: A = character, cell column in k_col. 64 columns: 21h-7Eh and
;   A1h-DFh from the kanji ROM's half-width glyphs (as g2_ank); the rest,
;   and 80 columns: the 8x8 font doubled to 8x16.
k_ank:  ld hl,k_w12
        bit 3,(hl)              ; 8 or 12: the 12-dot screen
        jp nz,k_ank12
        ld b,a
        ld a,(k_m80)
        or a
        ld a,b
        jr nz,.bios
        ld hl,-20h
        cp 21h
        jr c,.bios
        cp 7Fh
        jr c,.rom
        ld hl,2C0h
        cp 0A1h
        jr c,.bios
        cp 0E0h
        jr nc,.bios
.rom:   ld e,a
        ld d,0
        add hl,de               ; slot
        call k_romadr           ; slot >> 6 to D9h, or the cartridge's glyph
        ld hl,k_kbuf
        ld bc,08D9h
        call k_inir             ; top-left: lines 0-7
        ld b,8
        call k_inir             ; top-right: overwritten
        ld hl,k_kbuf+8
        ld b,8
        call k_inir             ; bottom-left: lines 8-15
        ld a,(k_hi)
        ld ixh,a
        ld iyh,a
        ld a,(k_col)
        add a,a
        ld ixl,a
        add a,128
        ld iyl,a
        ld a,(k_hi)
        add a,8
        ld b,a                  ; B = TL page
        ld hl,k_kbuf
        ld e,8
.r:     ld c,(hl)               ; even line to ix, odd line to iy
        inc hl
        ld a,(bc)
        ld (ix+0),a
        inc b
        ld a,(bc)
        dec b
        ld (ix+1),a
        ld c,(hl)
        inc hl
        ld a,(bc)
        ld (iy+0),a
        inc b
        ld a,(bc)
        dec b
        ld (iy+1),a
        inc ixh
        inc iyh
        dec e
        jr nz,.r
        ret
.bios:  call k_gly8
        ld a,(k_m80)
        or a
        jp nz,k_ank6
        ld a,(k_hi)
        ld ixh,a
        ld iyh,a
        ld a,(k_col)
        add a,a
        ld ixl,a
        add a,128
        ld iyl,a
        ld a,(k_hi)
        add a,8
        ld b,a                  ; B = TL page
        ld hl,k_gly
        ld e,8
.l:     ld c,(hl)
        inc hl
        ld a,(bc)
        ld (ix+0),a
        ld (iy+0),a
        inc b
        ld a,(bc)
        dec b
        ld (ix+1),a
        ld (iy+1),a
        inc ixh
        inc iyh
        dec e
        jr nz,.l
        ret

; k_kanji: B = lead, C = trail, cell column in k_col. ROM order of the
;   32 glyph bytes: top-left, top-right, bottom-left, bottom-right.
k_kanji:
        ld hl,k_w12
        bit 3,(hl)
        jp nz,k_kanji12
        call k_setadr
        ret c
        ld hl,k_kbuf
        ld b,32
        call k_inir
        ld a,(k_m80)
        or a
        jp nz,k_kanji6
        ld a,(k_hi)
        ld iyh,a
        add a,8
        ld b,a                  ; B = TL page
        ld a,(k_col)
        add a,a
        ld iyl,a
        ld hl,k_kbuf
        ld de,0
        call .q
        ld de,2
        call .q
        ld de,1024
        call .q
        ld de,1026
.q:     push iy
        pop ix
        add ix,de
        ld e,8
.r:     ld c,(hl)
        inc hl
        ld a,(bc)
        ld (ix+0),a
        inc b
        ld a,(bc)
        dec b
        ld (ix+1),a
        ld a,e
        ld de,128
        add ix,de
        ld e,a
        dec e
        jr nz,.r
        ret

; k_clr: the first B * 16 bytes of the RAM block = 0 (PUSH fill).
;   B = 128 (SCREEN 6 row, 2048 bytes) or 32 (GRAPHIC2 row, 512 bytes).
k_clr:  di
        ld (k_sp),sp
        ld a,b
        rrca
        rrca
        rrca
        rrca
        and 0Fh                 ; pages
        ld hl,k_hi
        add a,(hl)
        ld h,a
        ld l,0
        ld sp,hl
        ld hl,0
.l:     push hl
        push hl
        push hl
        push hl
        push hl
        push hl
        push hl
        push hl
        djnz .l
        ld sp,(k_sp)
        ei
        ret

; k_rowpre: C = screen row about to be redrawn: it loses the cursor block.
k_rowpre:
        ld a,(k_cur_row)
        cp c
        jr nz,.nc
        xor a
        ld (k_cur_on),a
.nc:    ld a,c
        ld (k_rrow),a
        ret

; rt_at: HL = a rowbuf cell -> A = its trail byte in rowtr; NZ if the cell
;   holds a whole 2-byte character (only with k_nar). Preserves BC, DE, HL.
rt_at:  ld a,(k_nar)
        or a
        ret z
        push hl
        push de
        ld de,rowtr-rowbuf
        add hl,de
        ld a,(hl)
        pop de
        pop hl
        or a
        ret

; k_cells: rowbuf (scr_w cells) -> the row image through kv_ank (A =
;   character) and kv_kanji (B = lead, C = trail); k_col = the cell. Spaces
;   are skipped (the image starts blank). A lead byte without a trail byte
;   (or in the last cell) is blank.
k_cells:
        ld hl,rowbuf
        xor a
        ld (k_col),a
.cell:  call rt_at              ; kanji8: a 2-byte character in this cell?
        jr z,.cw
        ld c,a
        ld b,(hl)
        push hl
        call kv_knar
        pop hl
        jr .n1
.cw:    ld a,(hl)
        cp ' '
        jr z,.n1
        call is_lead
        jr nc,.ank
        ld a,(scr_w)
        dec a
        ld b,a
        ld a,(k_col)
        cp b
        jr nc,.n1
        inc hl
        ld a,(hl)
        dec hl
        call is_trail
        jr nc,.n1
        push hl
        ld b,(hl)
        inc hl
        ld c,(hl)
        call kv_kanji
        pop hl
        inc hl
        inc hl
        ld a,(k_col)
        add a,2
        ld (k_col),a
        jr .chk
.ank:   cp 7Fh                  ; 7Fh: shown as '?' like the text screen
        jr nz,.g
        ld a,'?'
.g:     push hl
        call kv_ank
        pop hl
.n1:    inc hl
        ld a,(k_col)
        inc a
        ld (k_col),a
.chk:   ld b,a
        ld a,(scr_w)
        cp b
        ret z
        jr nc,.cell
        ret

; k_row: C = screen row (0-based), rowbuf = K_COLS cells -> its ring slot.
k_row:  call k_rowpre
        ld a,(k_rh)             ; the row image: rh * 128 bytes, B = rh * 8 (16 bytes each)
        add a,a
        add a,a
        add a,a
        ld b,a
        call k_clr
        call k_cells
        ld a,(k_rrow)
        call k_ln               ; A = its first scanline in the ring of 256
        ld d,a
        ld a,(k_rh)
        ld e,a                  ; E = the scanlines still to write
        ld a,(k_hi)
        ld h,a
        ld l,0
.seg:   push hl                 ; the row image
        ld a,d                  ; VRAM address = scanline * 128
        srl a
        ld h,a
        ld a,0
        rra
        ld l,a
        ld a,40h
        call vdp_adr
        pop hl
        ld a,d                  ; the scanlines to the end of the page (256 - D), at most E
        neg
        jr z,.all
        cp e
        jr c,.n
.all:   ld a,e
.n:     ld ixl,a
        ld b,a
        ld a,(vdp_wr)
        ld c,a
.o:     push bc
        ld b,128                ; a scanline
        otir
        pop bc
        djnz .o
        ei
        ld d,0                  ; on at scanline 0
        ld a,e
        sub ixl
        ld e,a
        jr nz,.seg
        ret

; k_ln: A = a screen row -> A = its first scanline in the ring of 256 scanlines of page 0:
;   (k_top + row) * k_rh, modulo 256. Destroys D, E.
k_ln:   ld e,a
        ld a,(k_top)
        add a,e
        ld e,a
        ld a,(k_rh)
        ld d,a
        xor a
.l:     add a,e
        dec d
        jr nz,.l
        ret

; csr_cells: B = cursor screen row (0-based) -> A = cells under the cursor:
;   2 on a Shift_JIS pair in a text row, else 1. Destroys HL.
csr_cells:
        ld a,b
        ld hl,txt_rows
        cp (hl)
        jr nc,.one
        ld hl,(cursor)
        call char_at
        call is_lead
        jr nc,.one
        inc hl
        call char_at
        call is_trail
        jr nc,.one
        ld a,(k_nar)            ; one cell on the kanji8 screen
        or a
        ld a,2
        ret z
.one:   ld a,1
        ret

; k_csr: H = column, L = row (1-based): show the cursor as an inverted
;   block (VDP logical XOR). The old one is removed first.
k_csr:  push hl
        call k_cur_off
        pop hl
        ld a,l
        dec a
        ld (k_cur_row),a
        ld b,a                  ; (csr_cells)
        call k_ln
        ld (k_cmd+2),a          ; DY
        xor a
        ld (k_cmd+3),a
        ld a,h                  ; DX = (column - 1) * cell width
        dec a
        call k_mulcw
        ld (k_cmd),hl
        call csr_cells          ; width: 2 cells on a 2-byte character
        ld c,a
        ld a,(k_cw)
        dec c
        jr z,.w
        add a,a
.w:     ld (k_cmd+4),a
        ld hl,k_cmd+5
        ld (hl),0
        inc hl
        ld a,(k_rh)
        ld (hl),a               ; NY
        inc hl
        ld (hl),0
        inc hl
        ld (hl),3               ; CLR
        inc hl
        ld (hl),0               ; ARG
        inc hl
        ld (hl),83h             ; LMMV, XOR
        ld a,1
        ld (k_cur_on),a
        ld hl,k_cmd
        jp k_vcmd

; k6_xor: A = screen row (0-based), C = first cell, B = cells: invert them
;   (VDP logical XOR, k_rh lines). The kv_xor of SCREEN 6.
k6_xor: call k_ln
        ld (k_cmd2+2),a         ; DY
        xor a
        ld (k_cmd2+3),a
        ld a,c
        call k_mulcw            ; destroys A, DE; keeps BC
        ld (k_cmd2),hl          ; DX
        ld a,b
        call k_mulcw
        ld (k_cmd2+4),hl        ; NX
        ld hl,xor_tail
        ld de,k_cmd2+6
        ld bc,5
        ldir
        ld a,(k_rh)
        ld (k_cmd2+6),a         ; NY
        ld hl,k_ul
        bit 0,(hl)
        jr z,.go
        dec a                   ; underline (k_ul): set the bottom line only
        ld hl,k_cmd2+2
        add a,(hl)
        ld (hl),a
        ld a,1
        ld (k_cmd2+6),a
        ld a,82h                ; LMMV OR: set, a reversed cell stays solid
        ld (k_cmd2+10),a
.go:    ld hl,k_cmd2
        jp k_vcmd
xor_tail: db 16,0,3,0,83h       ; NY = k_rh, CLR = 3, ARG = 0, LMMV XOR

; k_cur_off: remove the cursor block (same XOR rectangle again).
k_cur_off:
        ld a,(k_cur_on)
        or a
        ret z
        xor a
        ld (k_cur_on),a
        ld hl,k_cmd
        jp k_vcmd

; k_scr_up: HL = new top (moved down by one line). The ring advances,
;   the new bottom text row and the status row are drawn.
k_scr_up:
        ld a,(k_top)
        inc a
        ld b,a
        ld a,(k_tm)
        and b
        ld (k_top),a
        ld a,(txt_rows)
        dec a
        ld b,a                  ; row of the new line
        ld c,a
.a:     ld a,c
        or a
        jr z,.d
        push bc
        call adv_row
        pop bc
        dec c
        jr .a
.d:     call calc_lnum
        call draw_row
        jr k_scr_end

; k_scr_down: HL = new top (moved up by one line): its row is new.
k_scr_down:
        ld a,(k_top)
        dec a
        ld b,a
        ld a,(k_tm)
        and b
        ld (k_top),a
        ld b,0
        call calc_lnum
        call draw_row
k_scr_end:
        call draw_bottom
        ld a,(scr_h)            ; blank the scanlines below the last row (8: 4 or 8 of
        call k_ln               ;   them are shown; the rest belongs to a hidden row)
        push af
        ld hl,strip_cmd
        ld de,k_cmd2
        ld bc,11
        ldir
        pop af
        ld (k_cmd2+2),a
        ld hl,k_cmd2
        call k_vcmd
        xor a                   ; R#23: vertical scroll, k_top * k_rh
        call k_ln
        ld b,a
        ld a,(vdp_wr)
        inc a
        ld c,a
        di
        out (c),b
        ld a,80h+23
        out (c),a
        ei
        ret
strip_cmd: dw 0,0,512,8
        db 0,0,0C0h

; sw_kanji: go to the kanji screen A = 1 .. 8 (k_avail has said it is there), from the text
;   screen or another kanji screen. Within SCREEN 6, and between 1 and 2, the mode stays as
;   it is (the undo store too); else the old one is left first.
sw_kanji:
        ld c,a
        ld hl,k_num
        ld b,(hl)               ; B = the old one
        ld (hl),a
        ld a,(is_kanji)
        or a
        jr z,.on
        ld a,b
        cp c
        ret z                   ; the same screen
        cp 5
        jr c,.g2
        ld a,c
        cp 5
        jr c,.swap
        call k_setn             ; SCREEN 6: the width, the rows change
        call k_geom
        call k_reset
        jp set_full
.g2:    cp 3
        jr nc,.swap
        ld a,c
        cp 3
        jr nc,.swap
        call k_setn             ; 1, 2: only the kanji width changes
        jp set_full
.swap:  call kv_off
.on:    call k_auto
        jp set_full

; sw_text: the text screen (:set nokanji). A message about the kanji screen goes with it.
sw_text:
        ld a,(is_kanji)
        or a
        ret z
        call kv_off
        call scr_text
        call clear_msg
        jp set_full

; k_ank6: 80 columns: 6 dot cell, the 6 left font bits doubled vertically.
;   A cell is 12 bits of 2bpp: an even cell starts a 3-byte group, an odd
;   one its low nibble; bytes are OR-ed in.
k_ank6: ld a,(k_hi)
        ld ixh,a
        ld iyh,a
        ld a,(k_col)
        srl a
        ld d,a
        add a,a
        add a,d                 ; 3 * (col >> 1)
        ld ixl,a
        add a,128
        ld iyl,a
        ld a,(k_hi)
        add a,8
        ld b,a                  ; TL page
        ld hl,k_gly
        ld a,8
        ld (k_cnt),a
.l:     ld c,(hl)
        inc hl
        ld a,(bc)
        ld d,a                  ; TL
        inc b
        ld a,(bc)
        dec b
        ld e,a                  ; TR
        ld a,(k_col)
        rrca
        jr c,.odd
        ld a,d
        ld (k_v),a
        ld a,e
        and 0F0h
        ld (k_v+1),a
        xor a
        ld (k_v+2),a
        jr .w
.odd:   xor a
        ld (k_v),a
        ld a,d
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        ld (k_v+1),a
        ld a,d
        rlca
        rlca
        rlca
        rlca
        and 0F0h
        ld d,a
        ld a,e
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        or d
        ld (k_v+2),a
.w:     ld a,(k_v)
        or (ix+0)
        ld (ix+0),a
        ld a,(k_v)
        or (iy+0)
        ld (iy+0),a
        ld a,(k_v+1)
        or (ix+1)
        ld (ix+1),a
        ld a,(k_v+1)
        or (iy+1)
        ld (iy+1),a
        ld a,(k_v+2)
        or (ix+2)
        ld (ix+2),a
        ld a,(k_v+2)
        or (iy+2)
        ld (iy+2),a
        inc ixh
        inc iyh
        ld a,(k_cnt)
        dec a
        ld (k_cnt),a
        jp nz,.l
        ret

; k_kanji6: 80 columns: the 16 dot glyph squeezed to 12 dots (of every 4
;   columns the middle 2 are OR-ed). Each scanline: 24 bits from the left and
;   right half byte; an odd cell shifts them right by a nibble (4 bytes).
k_kanji6:
        call k_dst6
        ld a,(k_hi)
        add a,10
        ld b,a                  ; SQH page (SQL = next)
        ld hl,k_kbuf
        call .half
        ld hl,k_kbuf+16
.half:  ld a,8
        ld (k_cnt),a
.r:     ld c,(hl)
        ld a,(bc)
        ld (k_v),a              ; v0 = SQH[L]
        inc b
        ld a,(bc)
        ld (k_v+1),a            ; SQL[L]
        dec b
        push hl
        ld de,8
        add hl,de
        ld c,(hl)
        pop hl
        ld a,(bc)
        ld d,a                  ; SQH[R]
        inc b
        ld a,(bc)
        dec b
        ld e,a                  ; SQL[R]
        ld a,d
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        ld c,a
        ld a,(k_v+1)
        or c
        ld (k_v+1),a            ; v1 = SQL[L] | SQH[R] >> 4
        ld a,d
        and 0Fh
        rlca
        rlca
        rlca
        rlca
        ld d,a
        ld a,e
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        or d
        ld (k_v+2),a            ; v2 = (SQH[R] & 15) << 4 | SQL[R] >> 4
        call k_put6
        inc hl
        ld a,(k_cnt)
        dec a
        ld (k_cnt),a
        jp nz,.r
        ret

; k_put6: the 12 dots (3 bytes of 2bpp) of a scanline in k_v OR-ed into the row image at
;   IY (k_dst6): an even cell is 3 bytes, an odd one starts a nibble in, 4 bytes. IY goes
;   on to the next scanline. Destroys A, C, DE.
k_put6: ld a,(k_col)
        and 1
        jr nz,.odd
        ld a,(k_v)
        or (iy+0)
        ld (iy+0),a
        ld a,(k_v+1)
        or (iy+1)
        ld (iy+1),a
        ld a,(k_v+2)
        or (iy+2)
        ld (iy+2),a
        jr .nx
.odd:   ld a,(k_v)
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        or (iy+0)
        ld (iy+0),a
        ld a,(k_v)
        rlca
        rlca
        rlca
        rlca
        and 0F0h
        ld c,a
        ld a,(k_v+1)
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        or c
        or (iy+1)
        ld (iy+1),a
        ld a,(k_v+1)
        rlca
        rlca
        rlca
        rlca
        and 0F0h
        ld c,a
        ld a,(k_v+2)
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        or c
        or (iy+2)
        ld (iy+2),a
        ld a,(k_v+2)
        rlca
        rlca
        rlca
        rlca
        and 0F0h
        or (iy+3)
        ld (iy+3),a
.nx:    ld de,128
        add iy,de
        ret

; k_dst6: IY = the row image at the cell k_col (3 * (col >> 1), + 1 on an odd cell: k_put6).
;   Destroys A, D, E.
k_dst6: ld a,(k_col)
        ld d,a
        srl a
        ld e,a
        add a,a
        add a,e
        ld e,a
        ld a,d
        and 1
        add a,e
        ld iyl,a
        ld a,(k_hi)
        ld iyh,a
        ret

; ---- the 12-dot screen of SCREEN 6 (k_w12 = 8 / 12: kanji=8 / 7). The glyphs are the
;   MSXView font's (vf_glyph: 12 bits a scanline, the left one first, 3 bytes for 2 scanlines),
;   drawn where k_cells says (k_col), like k_kanji6: 2 cells of 6 dots, 12 dots = 24 bits of
;   2bpp. Each nibble of the glyph is 4 dots, the table TL / TR (k_hi + 8, + 9: a byte's high /
;   low nibble as 4 pixels of 2bpp) makes a byte of it, so a scanline is 3 bytes in k_v for
;   k_put6.
; k_ank12: A = a 1-byte character: the font's glyph, or (00h-1Fh, 80h-9Fh, E0h-FFh, or a blank glyph) the left
;   6 dots of the BIOS font's (the copy in VRAM page 1), in the middle of the 12 scanlines.
k_ank12:
        ld e,a
        ld d,0
        ld a,(k_w12)
        ld b,a
        push de
        call vf_glyph           ; HL = vf_buf
        pop de
        jr c,.bios
        ld a,e                  ; a blank glyph that is not a space is the font's way of having none (HAL NOTE's
        cp 20h                  ;   12x12 7Eh): the BIOS font's, as below
        jr z,k_put12
        cp 0A0h
        jr z,k_put12
        ld b,12                 ; the glyph's bytes
        ld a,(k_w12)
        cp 12
        jr nz,.s
        ld b,18
.s:     xor a
.z:     or (hl)
        inc hl
        djnz .z
        ld hl,vf_buf
        or a
        jr nz,k_put12
.bios:  ld a,e
        call k_gly8             ; k_gly = the 8 bytes
        call g12_bconv          ; vf_buf: the 12 dots form (kh=12: 18 bytes; kh=8: from vf_buf+3)
        ld hl,k_w12
        bit 2,(hl)              ; 12 (8 has no bit 2)
        ld hl,vf_buf+3
        jr z,k_put12
        dec hl
        dec hl
        dec hl
        jr k_put12

; k_kanji12: B = lead, C = trail: the font's glyph, or (it has none) the kanji ROM's 16x16 one shrunk
;   (vf_synth), nothing if the ROM has none either.
k_kanji12:
        call k_kuten            ; D = ku, E = ten
        ld a,(k_w12)
        ld b,a
        push de
        call vf_glyph
        pop de
        jr nc,k_put12
        ld a,(k_w12)
        ld b,a
        call vf_synth           ; HL = vf_buf
        ret c
; k_put12: HL = the glyph (k_w12 scanlines: k_w12 / 2 groups of 3 bytes A B C, 2 scanlines: S0 = A:B>>4,
;   S1 = B&Fh:C) at the cell k_col: TL[A] TR[A] TL[B] | TR[B] TL[C] TR[C].
k_put12:
        call k_dst6
        ld a,(k_hi)
        add a,8
        ld b,a                  ; TL page (TR is the next)
        ld a,(k_w12)
        srl a
        ld (k_cnt),a
.l:     ld c,(hl)               ; A
        inc hl
        ld a,(bc)
        ld (k_v),a
        inc b
        ld a,(bc)
        ld (k_v+1),a
        dec b
        ld c,(hl)               ; B
        ld a,(bc)
        ld (k_v+2),a
        call k_put6
        ld c,(hl)
        inc hl
        inc b
        ld a,(bc)
        ld (k_v),a
        dec b
        ld c,(hl)               ; C
        inc hl
        ld a,(bc)
        ld (k_v+1),a
        inc b
        ld a,(bc)
        ld (k_v+2),a
        dec b
        call k_put6
        ld a,(k_cnt)
        dec a
        ld (k_cnt),a
        jr nz,.l
        ret
