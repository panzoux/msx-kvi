;==============================================================
; kanji2.asm - GRAPHIC2 kanji screen (:set kanji=1 / 2; the only kanji
;   screen on MSX1). 32 columns x 12 rows of 8x16 cells. The 12-dot screens
;   (the MSXView font; g12_*) are 40 x 24 cells of 6x8 (kanji=4, "kh=8" below) or
;   40 x 16 cells of 6x12 (kanji=3, "kh=12"): kh is the height, k_w12.
;   Each third of the screen (a pattern bank, 4 text rows) is a ring
;   of 4 slots: screen row r shows slot ((r & 3) + k_top) & 3 of bank
;   r >> 2, 512 contiguous VRAM bytes at bank * 2048 + slot * 512:
;   the top tile row, then the bottom one (g2_rowadr; the name table
;   is made from k_top by g2_name, the identity when k_top = 0).
;   A one line scroll turns the rings and draws 4 rows (g2_up /
;   g2_down) instead of 12. A kanji glyph comes out of the
;   kanji ROM in that order (top-left, top-right, bottom-left,
;   bottom-right): two INIR of 16 bytes.
;   The row is composed in RAM (2 pages at k_hi) and written with
;   38 T between OUTs (TMS9918: 29 T or more in the display; the 12-dot screen:
;   31 T, g12_out).
;   VRAM: patterns 0000h, names 1800h, sprite attributes 1B00h (D0h:
;   none), undo store 1B80h-1FFFh, colours 2000h (all F1h), BIOS font
;   copy 3800h (the unused sprite patterns).
;==============================================================

G2_PAGES equ 4                  ; RAM block on MSX1: row image 2 + CMPH, CMPL (the 12-dot
                                ;   screen kh=8: row image 1 + the ASCII glyph cache 3)
G2_SIZE  equ G2_PAGES*256+256   ; + up to 255 for page alignment
G2_PAGES12 equ 7                ; with the MSXView font: kh=12: row image 2 + the cache 12 * 95 = 1140 bytes
G2_SIZE12 equ G2_PAGES12*256+256
G2_FONT  equ 3800h
G2_UNDO  equ 1B80h
G2_UNDO_N equ 0480h

G2VEC:  jp g2_row
        jp g2_csr
        jp g2_coff
        jp g2_up
        jp g2_down
        jp g2_xor
        jp g2_off
        jp g2_ank
        jp g2_kanji
        jp g2_knar

; g2_on: switch to the GRAPHIC2 kanji screen (after k_setn).
g2_on:  ld a,2
        ld ix,CHGMOD            ; SCREEN 2 with the BIOS tables
        call call_bios
        ld a,(RG7SAV)
        ld (sv_rg7),a
        ld b,1                  ; black border
        ld c,7
        call k_wrvdp
        ld hl,0                 ; patterns: blank
        ld de,1800h             ; D = 24 blocks, E = 0
        call g2_fill
        ld hl,2000h             ; colours: white on black
        ld de,18F1h
        call g2_fill
        xor a                   ; the rings at the identity
        ld (k_top),a
        call g2_name
        ld a,(k_w12)
        or a
        call z,g2_cmp           ; (the 12-dot screen keeps its glyph cache there instead)
        ld hl,1B00h             ; sprites: none
        ld a,40h
        call vdp_adr
        ld a,(vdp_wr)
        ld c,a
        ld a,0D0h
        out (c),a
        ei
        ld hl,G2_FONT           ; after CHGMOD: it clears the sprite patterns
        call k_font
        ld hl,G2VEC
        call k_setvec
        ld a,1
        ld (is_kanji),a
        ld (k_g2),a
        xor a
        ld (k_cur_on),a
        ld (u_valid),a
        ld (vf_o),a             ; (the 12-dot screen kh=8 draws all rows from scanline 0)
        ld a,(k_w12)
        or a
        call nz,g12_cache
        ld a,(k_w12)
        or a
        ld bc,2008h             ; B = columns, C = cell width in dots: 32 of 8,
        ld a,12                 ;   12 rows (11 text + the status row)
        jr z,.g
        ld bc,2806h             ; 12-dot screen: 40 of 6, 24 rows (kh=8) or 16 (kh=12)
        ld a,(k_w12)
        cp 12
        ld a,24
        jr nz,.g
        ld a,16
.g:     ld (scr_h),a
        dec a
        ld (txt_rows),a
        ld a,b
        ld (scr_w),a
        ld a,c
        ld (k_cw),a
        jp vdp_init

; g2_off: leave the GRAPHIC2 screen state. The caller re-inits text.
g2_off: ld a,(sv_rg7)
        ld b,a
        ld c,7
        call k_wrvdp
        xor a
        ld (is_kanji),a
        ld (k_g2),a
        ld (k_nar),a
        ld (k_w12),a
        ld (k_cur_on),a
        ld (u_valid),a
        ret

; g2_fill: HL = VRAM address, D = 256-byte blocks, E = the byte.
;   33 T between OUTs; interrupts enabled between blocks.
g2_fill:
        ld a,40h
        call vdp_adr
        ld a,(vdp_wr)
        ld c,a
        ld b,0
.l:     out (c),e               ; 12
        nop                     ; 4
        nop                     ; 4
        djnz .l                 ; 13
        ei
        inc h
        dec d
        jr nz,g2_fill
        ret

; g2_name: the name table from the rings (k_top): tile row t (screen row
;   r = t >> 1) shows slot ((r & 3) + k_top) & 3 of its bank, whose 8 tiles
;   rows are 2 * slot + (t & 1): (t + 2 * k_top) & 7. On the 12-dot screen a
;   text row is a tile row (r = t) in a ring of 8: slot (t + k_top) & 7.
;   Keeps HL and DE.
g2_name:
        push hl
        push de
        ld hl,1800h
        ld a,40h
        call vdp_adr
        ld a,(vdp_wr)
        ld c,a
        ld d,0                  ; tile row
.t:     ld a,(k_w12)
        or a
        ld a,(k_top)
        jr nz,.h
        add a,a                 ; 2 * k_top: the ring of 4 turns by 2 tile rows
.h:     add a,d
        and 7                   ; (t + k_top) & 7, or (t + 2 * k_top) & 7
        rrca
        rrca
        rrca                    ; * 32: its first name in the bank
        ld e,a
        ld b,32
.c:     out (c),e               ; 12
        inc e                   ; 4
        nop                     ; 4
        djnz .c                 ; 13
        inc d
        ld a,d
        cp 24
        jr nz,.t
        ei
        pop de
        pop hl
        ret

; g2_rowadr: A = screen row -> H = the high byte of its 512 VRAM bytes
;   (bank * 8 + slot * 2); the 12-dot screen: of its 256 bytes (bank * 8 + slot).
;   Destroys A, D, E.
g2_rowadr:
        ld e,a                  ; E = r, D = k_top: on the 16-dot screens a text
        ld a,(k_top)            ;   row is 2 tile rows and the ring turns by 2 tile
        ld d,a                  ;   rows: 2r, 2 * k_top, in a ring of 8 as well
        ld a,(k_w12)
        or a
        jr nz,.w
        sla e
        sla d
.w:     ld a,e
        and 18h                 ; bank * 8
        ld h,a
        ld a,e
        add a,d
        and 7                   ; slot
        add a,h
        ld h,a
        ret

; g2_up: one line down, HL = the new top line. The rings turn; the rows
;   that get the slot of a bank's old first row are drawn (3, 7), and the
;   last text row (10, which gets the old status row's slot), then the
;   status row.
g2_up:  ld a,(k_w12)
        cp 12
        jp z,g12_up
        ld a,(k_top)
        inc a
        ld de,g2_uprows
        jr g2_scr

; g2_down: one line up, HL = the new top line: rows 0, 4, 8, the status row.
g2_down:
        ld a,(k_w12)
        cp 12
        jp z,g12_dn
        ld a,(k_top)
        dec a
        ld de,g2_dnrows
g2_scr: ld c,a
        ld a,(k_w12)
        or a
        jr z,.o
        inc de                  ; the 12-dot screen: its list, a ring of 8
        inc de
        inc de
        inc de
        ld a,1
.o:     add a,a
        add a,a
        or 3                    ; the ring: 3 or 7
        and c
        ld (k_top),a
        call g2_name
g2_dr:  ld b,0                  ; row; HL = its line
.lp:    ld a,(de)
        cp b
        jr nz,.skip
        push de
        push bc
        call calc_lnum
        call draw_row
        pop bc
        pop de
        inc de
        jr .nx
.skip:  push de
        push bc
        call adv_row
        pop bc
        pop de
.nx:    inc b
        ld a,(de)
        inc a
        jr nz,.lp               ; up to the list's FFh
        jp draw_bottom
; kh=12: a row is 12 scanlines, 1.5 tiles: a scroll by one row changes every tile (the
;   pattern bytes of the rows move by 12 scanlines = 1 tile row + 4 bytes: tile row M gets the
;   bytes 4-7 of the tile row M + 1 (up) and the bytes 0-3 of M + 2), so the patterns are
;   moved in the VRAM, through 2 pages of RAM (the row image): each tile row is read once (g12_sh
;   below, 240 bytes, tiles 1-30), the new one is written from the last two (the 8 byte tiles:
;   4 bytes of one, 4 of the other). Then the one new row and the status row are drawn.
;   The names stay the identity. HL = the new top line.
g12_up: ld iyl,1                ; the first tile row to read: 1, on; the rows 0-20 get written
        ld a,1                  ; the step
        ld de,g12r_up
        jr g12_sh
g12_dn: ld iyl,21               ; 21, down; the rows 22 - 1 get written
        ld a,0FFh
        ld de,g12r_dn
g12_sh: push hl
        push de
        ex af,af'               ; A' = the step
        ld iyh,0                ; the page of the tile row read, from the row image's: 0 / 1
.n:     ld a,iyl                ; N: read the tile row N (not -1: FFh)
        cp 23
        jr nc,.w
        ld h,a
        ld l,8
        xor a
        call vdp_adr
        ld a,(k_hi)
        add a,iyh
        ld h,a
        ld l,8
        ld a,(vdp_rd)
        ld c,a
        ld b,240
.r:     in a,(c)                ; 12, 36 T with the rest
        ld (hl),a
        inc l
        djnz .r
.w:     ex af,af'
        ld b,a                  ; B = the step
        ex af,af'
        ld a,iyl
        sub b
        sub b                   ; M = N - 2 * step: write the tile row M (not outside 0-22)
        cp 23
        jr nc,.x
        ld h,a
        ld l,8
        ld a,40h
        call vdp_adr
        ld a,(k_hi)
        ld e,a
        add a,iyh
        ld h,a                  ; H = the page of the row just read
        ld a,iyh
        xor 1
        add a,e
        ld d,a                  ; D = the page of the row before
        bit 7,b
        jr nz,.d                ; down: the one just read has the high halves (bytes 4-7)
        ld a,h
        ld h,d
        ld d,a                  ; up: the one before
.d:     ld l,12                 ; HL: the high halves: bytes 4-7 of tile 1
        ld e,8                  ; DE: the low halves: bytes 0-3
        ld a,(vdp_wr)
        ld c,a
        ld ixl,30
.t:     ld b,4
.a:     ld a,(hl)               ; 7 + 4 + 12 + 13 = 36 T
        inc l
        out (c),a
        djnz .a
        ld a,l
        add a,4
        ld l,a
        ld b,4
.b:     ld a,(de)
        inc e
        out (c),a
        djnz .b
        ld a,e
        add a,4
        ld e,a
        dec ixl
        jr nz,.t
.x:     ei
        ld a,iyh
        xor 1
        ld iyh,a
        ex af,af'
        ld b,a
        ex af,af'
        ld a,iyl
        add a,b
        ld iyl,a
        inc a
        cp 24                   ; (N = 23 up, -2 down: done)
        jp c,.n
        pop de
        pop hl
        jp g2_dr
g12r_up: db 14,0FFh             ; the rows to draw: the new last text row
g12r_dn: db 0,0FFh
g2_uprows: db 3,7,10,0FFh
g12_uprows: db 7,15,22,0FFh
g2_dnrows: db 0,4,8,0FFh
g12_dnrows: db 0,8,16,0FFh
; (the 12-dot screen: 3 banks of 8 rows, rings of 8. Down: rows 7, 15 (they get
;   the slot of the bank's old first row), 22 (the old status row's slot) and
;   the status row 23; up: rows 0, 8, 16 and 23. Its lists are 4 bytes on.)

; g2_row: C = screen row (0-based), rowbuf = scr_w cells -> its ring slot (g2_rowadr).
g2_row: call k_rowpre
        ld b,32                 ; 512 bytes (the 12-dot screen kh=8: 256; kh=12: 512)
        ld a,(k_w12)
        or a
        jr z,.c
        cp 12
        jr z,.c
        ld b,16
.c:     call k_clr
        ld a,(k_w12)
        or a
        jr z,.k
        cp 12
        jr z,g12_row12
        call g12_cells
        ld a,(k_rrow)
        call g2_rowadr
        ld l,8                  ; tiles 1-30: the margins stay blank
        ld a,40h
        call vdp_adr
        ld a,(k_hi)
        ld h,a
        ld l,8
        jp g12_out
.k:     call k_cells
        ld a,(k_rrow)
        call g2_rowadr
        ld l,0
        ld a,40h
        call vdp_adr
        ld a,(k_hi)
        ld h,a
        ld l,0
        ld a,(vdp_wr)
        ld c,a
        ld b,l
        ld d,2                  ; 2 x 256 bytes
.o:     ld a,(hl)               ; 7
        out (c),a               ; 12
        inc hl                  ; 6
        djnz .o                 ; 13
        dec d
        jr nz,.o
        ei
        ret

; g12_out: HL = the row image's tile 1: its tiles 1-30 (240 bytes) to the VRAM address
;   set. 31 T between the OUTs (TMS9918: 29 T or more in the display).
g12_out:
        ld a,(vdp_wr)
        ld c,a
        ld b,30
.o:     DUP 8
        ld a,(hl)               ; 7
        inc l                   ; 4
        nop                     ; 4
        nop                     ; 4
        out (c),a               ; 12
        EDUP
        djnz .o
        ei
        ret

; g12_row12: kh=12, the row (k_rrow) is composed in the 2 pages of the row image: the first
;   page has the tile bytes for the scanlines 0-7 of the 16 scanline strip (2 tiles high)
;   that starts at the row's first scanline in its tile, vf_o = 0 (an even row: the row
;   starts at a tile row, 12 * r = 8 * (3 * r / 2)) or 4 (an odd one: in the middle of
;   a tile); the second page has the scanlines 8-15. A row is 12 scanlines: an even row is the
;   page 1 whole + the first 4 bytes of each tile of page 2, an odd row the last 4 bytes of
;   page 1 and page 2 whole. g12_band writes each share, the bytes the neighbouring
;   rows own are not touched.
g12_row12:
        ld a,(k_rrow)
        and 1
        add a,a
        add a,a
        ld (vf_o),a             ; 4: an odd row starts in the middle of a tile
        call g12_cells
        ld a,(k_rrow)           ; the first tile row of the row: 12 * r / 8 = 3 * r >> 1
        ld b,a
        add a,a
        add a,b
        srl a
        ld d,a
        ld a,(k_hi)
        ld e,a
        ld a,(vf_o)
        or a
        jr nz,.odd
        ld ix,0008h             ; IXH = the first byte of each tile, IXL = how many
        call g12_band
        inc d
        inc e
        ld ix,0004h
        jr g12_band
.odd:   ld ix,0404h
        call g12_band
        inc d
        inc e
        ld ix,0008h

; g12_band: D = a VRAM tile row, E = the row image page: the bytes IXH to IXH + IXL - 1 of its
;   tiles 1-30 (the margins stay blank) from the page (the same place in it as in the VRAM). A
;   VRAM address for each tile; the bytes 31 T apart. Keeps D, E.
g12_band:
        ld h,d
        ld l,8
        ld a,40h
        call vdp_adr            ; (R#14 on MSX2, DI)
        ld a,(vdp_wr)
        ld c,a
        inc c                   ; the address port
        ld h,e
        ld a,ixh
        add a,8
        ld l,a
        ld iyl,30
.t:     out (c),l               ; 12 the address: the tile row D, the byte L
        ld a,d                  ; 4
        or 40h                  ; 7
        nop                     ; 4
        nop                     ; 4
        out (c),a               ; 12
        dec c                   ; 4 the data port
        ld b,ixl                ; 8
.b:     ld a,(hl)               ; 7
        inc l                   ; 4
        out (c),a               ; 12
        djnz .b                 ; 13
        inc c
        ld a,8
        sub ixl
        add a,l
        ld l,a                  ; the next tile's first byte
        dec iyl
        jr nz,.t
        ei
        ret

; g2_kanji: B = lead, C = trail, cell k_col: the 32 ROM bytes go to the
;   top page (top-left, top-right) and the bottom page (bottom-left,
;   bottom-right) of the row image, 16 contiguous bytes each.
g2_kanji:
        call k_setadr           ; C = the read port
        ret c
        ld a,(k_col)
        add a,a
        add a,a
        add a,a
        ld e,a
        ld l,a
        ld a,(k_hi)
        ld h,a
        ld b,16
        call k_inir
        ld l,e
        ld a,(k_hi)
        inc a
        ld h,a
        ld b,16
        call k_inir
        ret

; g2_ank: A = character, cell k_col. Not k_nar: 21h-7Eh and A1h-DFh come
;   from the kanji ROM's half-width glyphs (8x16: top-left and bottom-left
;   quadrants of the slot; ASCII slot = code - 20h, kana slot = code +
;   2C0h, i.e. row 9). The rest: the 8x8 font doubled vertically, font
;   lines 0-3 to the top page, 4-7 to the bottom page.
;   With k_nar the 8x8 font goes into the bottom tile row as it is.
g2_ank: ld b,a
        ld a,(k_nar)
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
        ld a,(k_col)
        add a,a
        add a,a
        add a,a
        ld e,a
        ld a,(k_hi)
        ld d,a
        ld h,a
        ld l,e
        ld c,0D9h
        ld b,8
        call k_inir             ; top-left to the top page
        ld hl,k_gly
        ld b,8
        call k_inir             ; top-right: not used
        ld l,e
        ld h,d
        inc h
        ld b,8
        call k_inir             ; bottom-left to the bottom page
        ret
.bios:  call g2_gly8
        ld a,(k_nar)
        or a
        jp nz,g2_ank8
; g2_dbl: k_gly doubled vertically into cell k_col.
g2_dbl: ld a,(k_col)
        add a,a
        add a,a
        add a,a
        ld e,a
        ld a,(k_hi)
        ld d,a
        ld hl,k_gly
        call .half
        inc d
.half:  ld b,4
.l:     ld a,(hl)
        ld (de),a
        inc e
        ld (de),a
        inc e
        inc hl
        djnz .l
        ld a,e
        sub 8
        ld e,a
        ret

; g2_gly8: A = character -> k_gly = its 8 font bytes (copy at G2_FONT).
g2_gly8:
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,G2_FONT
        add hl,de
        xor a
        call vdp_adr
        ld a,(vdp_rd)
        ld c,a
        ld hl,k_gly
        ld b,8
.l:     in a,(c)                ; 12
        ld (hl),a               ; 7
        inc hl                  ; 6
        djnz .l                 ; 13
        ei
        ret

; g2_csr: H = column, L = row (1-based): the cursor block (cells inverted
;   in VRAM). The old one is removed first.
g2_csr: push hl
        call g2_coff
        pop hl
        ld a,l
        dec a
        ld (k_cur_row),a
        ld b,a
        ld a,h
        dec a
        ld (k_cur_col),a
        call csr_cells
        ld c,a
        ld a,(k_cur_col)
        add a,c
        ld b,a
        ld a,(scr_w)
        cp b
        ld a,c
        jr nc,.w
        ld a,1                  ; no room for 2 cells at the right edge
.w:     ld (k_cur_w),a
        ld a,1
        ld (k_cur_on),a
g2_cinv:
        ld a,(k_cur_col)
        ld c,a
        ld a,(k_cur_w)
        ld b,a
        ld a,(k_cur_row)
        jp kv_xor

; g2_coff: remove the cursor block (invert the same cells again).
g2_coff:
        ld a,(k_cur_on)
        or a
        ret z
        xor a
        ld (k_cur_on),a
        jr g2_cinv

; g2_xor: A = screen row, C = first cell, B = cells: invert them (both
;   tile rows) by reading VRAM and writing it back.
;   B >= 1 and C + B <= 32 (the caller keeps it on the row).
g2_xor: ld hl,k_w12
        bit 3,(hl)              ; 8 or 12: the 12-dot screen
        jp nz,g12_xor
        call g2_rowadr          ; H = the row's top tile row
        ld a,c
        add a,a
        add a,a
        add a,a
        ld l,a                  ; L = cell * 8
        ld a,(k_ul)
        or a
        jr nz,g2_ul
.cell:  push bc
        push hl
        ld a,0FFh
        call g2_inv8
        inc h
        ld a,0FFh
        call g2_inv8
        pop hl
        ld a,l
        add a,8
        ld l,a
        pop bc
        djnz .cell
        ret

; g2_ul: g2_xor with k_ul: set the bottom line (byte 7 of each cell's lower tile).
g2_ul:  inc h
        ld a,l
        add a,7
        ld l,a
.c:     push bc
        ld a,0FFh
        call g2_set1
        pop bc
        ld a,l
        add a,8
        ld l,a
        djnz .c
        ret

; g2_inv8: HL = VRAM address, A = mask: the 8 bytes there XOR-ed with it
;   (FFh: inverted). Preserves HL. g2_invn: the E (1-8) bytes.
g2_inv8:
        ld e,8
g2_invn:
        push hl
        ld d,a
        xor a
        call vdp_adr
        ld a,(vdp_rd)
        ld c,a
        ld hl,k_gly
        ld b,e
.r:     in a,(c)                ; 12
        ld (hl),a               ; 7
        inc hl                  ; 6
        djnz .r                 ; 13
        pop hl
        push hl
        ld a,40h
        call vdp_adr
        ld a,(vdp_wr)
        ld c,a
        ld hl,k_gly
        ld b,e
.w:     ld a,(hl)               ; 7
        xor d                   ; 4
        out (c),a               ; 12
        inc hl                  ; 6
        djnz .w                 ; 13
        ei
        pop hl
        ret

; ---- the 12-dot screen (k_w12; g2_ank, g2_kanji and g2_xor hand over to these,
;   g2_row, g2_name, g2_rowadr and g2_scr know it too). 40 columns x 24 rows: a
;   text row is one tile row, 256 pattern bytes, composed in the row image at
;   k_hi as 32 tiles of 8 bytes (the 8 scanlines). A cell is 6 dots at
;   x = 8 + 6 * column: the 8 dot margin on the left, 240 dots, 8 on the right.
;   A glyph is 8 scanlines of 12 bits (vf_glyph, 12x8); a full-width one takes 2
;   cells, a half-width one the left 6 bits of 1. Each scanline is shifted right
;   by (6 * cell) & 7 into 3 bytes (3 tiles; 2 are enough for 6 dots) and OR-ed in.
; g12_cells: rowbuf (the 40 cells) -> the row image, like k_cells: spaces are
;   skipped, a lead byte without a trail byte (or in the last cell) is blank, 7Fh
;   is a '?'. Three kinds of glyph, drawn in this order (each one OR-ed in where it
;   shares a byte with a glyph on its left, and the ones on the right are not there
;   yet: g12_var stores what comes after the first byte of a scanline):
;   - kanji, half-width kana: a record for each (the ten / 1-byte code, the ku (0:
;     1-byte; a kanji: its trail and lead byte), the cell + 1) goes to the list vf_list; g12_flush opens the window
;     to the cartridge once for the whole list (VF_CHUNK of them: the address in
;     the ROM, the shifts: all there)
;   - a 1-byte code the font has no glyph for (00h-1Fh, 80h, FDh-FFh): the BIOS font
;     copy in VRAM (g12_bios: the left 6 dots of the 8x8 glyph) between two groups
;   - ASCII, last: from the cache (g12_cache) and OR-ed all the way (g12_ascii),
;     the list (cell + 1, code) g12_al.
;   HL = the next rowbuf cell, B = its cell + 1, C = the records the list has
;   room for, DE = its end, IY = the end of g12_al. The cell 40 is a 00h: it ends
;   the row (g12_bios sees B > 40).
g12_cells:
        ld hl,rowbuf
        ld de,vf_list
        ld bc,VF_CHUNK          ; B = 0
        ld iy,g12_al
        xor a
        ld (de),a               ; the list is empty
        ld (rowbuf+40),a
.sk:    ld a,(hl)
        inc hl
        inc b
        cp ' '
        jr z,.sk
        cp 7Fh
        jr nc,.hi
        cp 20h
        jr c,.bios
.asc:   ld (iy+0),b             ; ASCII: (cell + 1, code)
        ld (iy+1),a
        inc iy
        inc iy
        jr .sk
.kana:  ld (de),a               ; 1-byte: the code, ku 0, the cell + 1
        inc de
        xor a
        ld (de),a
        inc de
        ld a,b
        ld (de),a
        inc de
.rc:    xor a
        ld (de),a
        dec c
        jr nz,.sk
        push hl                 ; the list is full
        push bc
        call g12_flush
        pop bc
        pop hl
        ld de,vf_list
        ld c,VF_CHUNK
        jr .sk
.hi:    jr nz,.h2
        ld a,'?'                ; 7Fh
        jr .asc
.h2:    cp 81h
        jr c,.bios
        cp 0A0h
        jr c,.lead
        cp 0E0h
        jr c,.kana
        cp 0FDh
        jr nc,.bios
.lead:  ex af,af'
        ld a,b
        cp 40                   ; the cell 39: no room for 2 cells
        jr nc,.sk
        ld a,(hl)
        cp 40h                  ; not a trail byte (is_trail): blank
        jr c,.sk
        cp 7Fh
        jr z,.sk
        cp 0FDh
        jr nc,.sk
        inc hl
        ld (de),a               ; the record: trail, lead, the cell + 1 (g12_flush: k_kuten)
        inc de
        ex af,af'
        ld (de),a
        inc de
        ld a,b
        ld (de),a
        inc de
        inc b                   ; the second cell
        jr .rc
.bios:  ex af,af'
        ld a,b
        cp 41
        jr nc,.done
        ex af,af'
        call g12_bios           ; (flushes the list: it starts again)
        ld de,vf_list
        ld c,VF_CHUNK
        jp .sk
.done:  call g12_flush
        ld (iy+0),0
        jp g12_ascii

; g12_flush: the glyphs of the list into the row image (k_hi), and the list is
;   empty. Page 1 is the cartridge from vf_open to vf_close (DI: about 5 ms for a
;   full list): this code, the variables it reads (vf_vars) and the stack are
;   below 4000h or in page 3, the row image above 8000h (the top of the TPA).
;   Preserves IY.
g12_flush:
        ld hl,vf_list
        ld a,(hl)
        or a
        ret z
        push iy
        ld a,(k_hi)             ; (a variable above 4000h: before the window)
        ld ixh,a
        ld (vf_lp),hl
        call vf_open
.rec:   ld hl,(vf_lp)
        ld e,(hl)
        inc hl
        ld a,e
        or a
        jr z,.end
        ld d,(hl)
        inc hl
        ld a,(hl)
        inc hl
        ld (vf_lp),hl
        push af                 ; the cell + 1
        ld a,d
        or a
        jr z,.one
        ld b,d                  ; a kanji: B = lead, C = trail
        ld c,e
        call k_kuten            ; D = ku, E = ten
.one:   ld a,(k_w12)            ; the height: 8 or 12
        ld b,a
        call vf_addr            ; D = the bank, HL = the address
        jr c,.no
        ld a,d
        call vf_bank            ; 4000h-5FFFh = the bank, 6000h-7FFFh = the next
        ex de,hl                ; DE = the glyph
        pop af
        call g12_dk
        call g12_var
        jr .rec
.no:    ld hl,(vf_lp)           ; the record (trail / code, lead, cell + 1) just read
        dec hl
        dec hl
        dec hl
        ld c,(hl)
        inc hl
        ld b,(hl)
        inc b
        dec b
        jr z,.skip              ; a 1-byte code: blank
        call vf_close           ; a kanji the font lacks: made from the 16x16 kanji ROM, drawn with the
        call k_kuten            ;   window closed (left to right: g12_var does not OR), then the window again
        ld a,(k_w12)
        ld b,a
        call vf_synth
        jr c,.nos
        ld a,(k_hi)
        ld ixh,a
        pop af
        call g12_dk
        ld de,vf_buf
        call g12_var
        call vf_open
        jr .rec
.nos:   call vf_open
.skip:  pop af
        jr .rec
.end:   call vf_close
        xor a
        ld (vf_list),a
        pop iy
        ret

; g12_dk: A = cell + 1 -> IXL = where the glyph starts in the row image: the tile *
;   8 (x = 8 + 6 * cell: tile 1 + (6 * cell >> 3)) + vf_o, A = the phase (cell & 3: the
;   dots start at bit 7 - (6 * cell & 7) = 0, 6, 4, 2 of it). Destroys C, HL.
g12_dk: dec a
        ld c,a
        add a,a
        add a,c
        add a,a                 ; 6 * cell
        and 0F8h
        add a,8
        ld ixl,a
        ld a,(vf_o)
        add a,ixl
        ld ixl,a
        ld a,c
        and 3
        ret

; g12_var: A = the phase, DE = the glyph (kh=8: 12 bytes; kh=12: 18), IX = its first tile in
;   the row image (+ vf_o) -> g12_v8 for its first 8 scanlines. kh=12: then g12_v8 again for the
;   rest, into the second page (the tile's byte 0 on): the glyph's scanlines 8-11 in an even row,
;   4-11 in an odd one (the first pass wrote its scanlines 0-3 into the bytes 4-7 of the tile
;   and 4-7 into the next tile's bytes 0-3, which an odd row does not use; an even row's second
;   pass writes 4 more scanlines than the glyph has, into the bytes 4-7 it does not use).
;   Destroys A, BC, DE, HL, IX.
g12_var:
        ld hl,k_w12
        bit 2,(hl)              ; 12 (8 has no bit 2)
        jr z,g12_v8
        push af
        call g12_v8
        ld a,(vf_o)             ; the second 8 scanlines: the second page, the tile's byte 0
        ld b,a
        or a
        jr z,.e
        ld hl,-6                ; an odd row: they start at the glyph's scanline 4
        add hl,de
        ex de,hl
.e:     ld a,ixl
        sub b
        sub 8                   ; g12_v8 went 8 bytes on
        ld ixl,a
        inc ixh
        pop af
        call g12_v8
        dec ixh                 ; the first page again (the caller goes on with the next glyph)
        ret
; g12_v8: A = the phase, DE = the glyph (12 bytes: 4 groups of 3, 2 scanlines
;   each, 12 bits a scanline, the left one first), IX = the first tile in the
;   row image -> its 8 scanlines into the tiles (a full-width glyph and a
;   half-width one: that has 0 bits on the right). The glyph's first byte of a
;   scanline is OR-ed in (the glyph before it ends in that byte, unless the phase
;   is 0), the ones after it are stored: nothing is there yet (the glyphs come
;   in order). A group (A B C) is S0 = A:B>>4 and S1 = B&Fh:C. The dots
;   start at bit 7 - phase: 0, 6, 4, 2 for the cells 0, 1, 2, 3 (mod 4).
;   Destroys A, BC, DE, HL, IX.
g12_v8:
        ld b,4
        or a
        jp z,g12_v0
        dec a
        jp z,g12_v1
        dec a
        jr z,g12_v2
g12_v3: ld a,(de)               ; phase 2: S0 >> 2, S1 >> 2
        inc de
        rrca
        rrca                    ; A >> 2 | A << 6
        ld c,a
        and 3Fh
        or (ix+0)
        ld (ix+0),a
        ld a,c
        and 0C0h
        ld c,a                  ; A << 6
        ld a,(de)
        inc de
        ld l,a
        and 0F0h
        rrca
        rrca                    ; (B & F0h) >> 2
        or c
        ld (ix+8),a
        ld a,l
        and 0Fh
        add a,a
        add a,a                 ; (B & Fh) << 2
        ld l,a
        ld a,(de)
        inc de
        rlca
        rlca                    ; C << 2 | C >> 6
        ld c,a
        and 3
        or l
        or (ix+1)
        ld (ix+1),a
        ld a,c
        and 0FCh
        ld (ix+9),a
        inc ix
        inc ix
        djnz g12_v3
        ret
g12_v2: ld a,(de)               ; phase 4: S0 >> 4, S1 >> 4
        inc de
        rrca
        rrca
        rrca
        rrca
        ld c,a
        and 0Fh
        or (ix+0)
        ld (ix+0),a
        ld a,c
        and 0F0h
        ld c,a                  ; A << 4
        ld a,(de)
        inc de
        ld l,a
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        or c
        ld (ix+8),a
        ld a,l
        and 0Fh
        or (ix+1)
        ld (ix+1),a
        ld a,(de)
        inc de
        ld (ix+9),a
        inc ix
        inc ix
        djnz g12_v2
        ret
g12_v1: ld a,(de)               ; phase 6: S0 >> 6, S1 >> 6 (3 bytes each)
        inc de
        rlca
        rlca                    ; A << 2 | A >> 6
        ld c,a
        and 3
        or (ix+0)
        ld (ix+0),a
        ld a,c
        and 0FCh
        ld c,a                  ; A << 2
        ld a,(de)
        inc de
        ld l,a
        rlca
        rlca                    ; B << 2 | B >> 6
        ld h,a
        and 3
        or c
        ld (ix+8),a
        ld a,h
        and 0C0h
        ld (ix+16),a            ; (B << 2) & C0h
        ld a,l
        rrca
        rrca                    ; B >> 2 | B << 6
        ld h,a
        and 3
        or (ix+1)
        ld (ix+1),a
        ld a,h
        and 0C0h
        ld l,a                  ; (B & 3) << 6
        ld a,(de)
        inc de
        rrca
        rrca                    ; C >> 2 | C << 6
        ld c,a
        and 3Fh
        or l
        ld (ix+9),a
        ld a,c
        and 0C0h
        ld (ix+17),a
        inc ix
        inc ix
        djnz g12_v1
        ret
g12_v0: ld a,(de)               ; phase 0: stores only
        inc de
        ld (ix+0),a
        ld a,(de)
        inc de
        ld l,a
        and 0F0h
        ld (ix+8),a
        ld a,l
        rrca
        rrca
        rrca
        rrca
        and 0F0h
        ld h,a                  ; B << 4
        ld a,(de)
        inc de
        rrca
        rrca
        rrca
        rrca
        ld l,a
        and 0Fh
        or h
        ld (ix+1),a
        ld a,l
        and 0F0h
        ld (ix+9),a
        inc ix
        inc ix
        djnz g12_v0
        ret
; g12_bios: A = a 1-byte code the font has no glyph for, HL = the next cell, B = its
;   cell + 1: the left 6 dots of the BIOS font's 8x8 glyph (the copy in VRAM), made
;   into the 12 byte form (12 bits a scanline: g & FCh, left aligned) in vf_buf + 3 and
;   drawn by g12_var; kh=12: in the middle of the 18 bytes of a 12x12 glyph, the 2 scanlines
;   above and below blank. The list is flushed first. Preserves HL, B, IY.
g12_bios:
        push hl
        push iy
        push bc
        push af
        call g12_flush
        pop af
        call g2_gly8            ; k_gly = the 8 bytes
        call g12_bconv
        pop bc
        push bc
        ld a,(k_hi)
        ld ixh,a
        ld a,b
        call g12_dk
        ld de,vf_buf+3
        ld hl,k_w12
        bit 2,(hl)              ; 12 (8 has no bit 2)
        jr z,.d
        ld de,vf_buf
.d:     call g12_var
        pop bc
        pop iy
        pop hl
        ret

; g12_bconv: k_gly (the 8 bytes of a BIOS font glyph) -> vf_buf: the 12 byte form (12 bits a
;   scanline, g & FCh, left aligned) in vf_buf + 3, the rest of the 18 bytes blank. (Also the
;   SCREEN 6 12-dot screen, kanji.asm.) Destroys A, BC, DE, HL.
g12_bconv:
        ld hl,vf_buf            ; the 18 bytes blank
        ld de,vf_buf+1
        ld bc,17
        ld (hl),0
        ldir
        ld hl,k_gly
        ld de,vf_buf+3
        ld b,4
.c:     ld a,(hl)               ; scanline 0: A = g0 & FCh
        inc hl
        and 0FCh
        ld (de),a
        inc de
        ld a,(hl)               ; scanline 1: B = g1 >> 4, C = (g1 & 0Ch) << 4
        inc hl
        ld c,a
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        ld (de),a
        inc de
        ld a,c
        and 0Ch
        rlca
        rlca
        rlca
        rlca
        ld (de),a
        inc de
        djnz .c
        ret

; g12_cache: the half-width ASCII glyphs 20h-7Eh from the font into the 3 pages after the
;   row image (k_hi + 1 ...: the 8 bytes of a glyph, a scanline each, the left 6 dots
;   at bits 7-2, the right ones 0: what g12_ascii shifts), 95 * 8 = 760 bytes. In
;   windows of 24 glyphs (DI about 5 ms). Called when the 12-dot screen is set up.
g12_cache:
        ld a,(k_hi)
        inc a
        ld ixh,a
        ld a,(k_w12)
        cp 12
        jr nz,.b
        inc ixh                 ; kh=12: after the 2 pages of the row image
.b:     ld ixl,0
        ld c,0                  ; the glyph - 20h
.w:     call vf_open
        ld a,(k_w12)
        add a,4
        ld b,a                  ; glyphs in a window: 12 / 16 (DI about 7 / 9 ms)
.g:     ld a,c
        add a,20h
        ld e,a
        ld d,0
        push bc
        ld a,(k_w12)
        ld b,a
        call vf_addr            ; D = the bank, HL = the address
        pop bc
        ld a,d
        call vf_bank
        ld a,(k_w12)
        rrca
        ld iyl,a                ; 4 / 6 groups
.s:     ld a,(hl)               ; 3 bytes: S0 = A:B>>4, S1 = B&Fh:C
        inc hl
        and 0FCh
        ld (ix+0),a             ; the left 6 dots of S0
        ld a,(hl)
        inc hl
        rrca
        rrca
        rrca
        rrca
        and 0F0h                ; (B & Fh) << 4
        ld d,a
        ld a,(hl)
        inc hl
        rrca
        rrca
        rrca
        rrca
        and 0Ch                 ; C >> 6 << 2
        or d
        ld (ix+1),a             ; the left 6 dots of S1
        inc ix
        inc ix
        dec iyl
        jr nz,.s
        inc c
        ld a,c
        cp 95
        jr z,.x
        djnz .g
        call vf_close
        jr .w
.x:     call vf_close
        jr g12_cfix
g12_win_end:
        ASSERT g12_win_end <= 4000h     ; the code that runs with page 1 = the cartridge
        ASSERT vf_win_end <= 4000h

; g12_cfix: a glyph of the cache that is blank (and not the space 20h) is the font's way of having none (HAL NOTE's
;   12x12 7Eh is empty): it becomes the BIOS font's, as for the codes the font has no glyph for (g12_bios: the left 6 dots
;   of the 8x8 glyph; kh=12: 2 blank scanlines above and below). (The kana go through the list, vf_list: the only blank
;   one, A0h, is a space.)
g12_cfix:
        ld a,(k_hi)
        inc a
        ld h,a
        ld a,(k_w12)
        ld e,a                  ; E = the glyph's size: 8 / 12 bytes
        cp 12
        jr nz,.b
        inc h                   ; kh=12: after the 2 pages of the row image
.b:     ld l,0
        ld d,0
        ld c,0                  ; the glyph - 20h
.n:     inc c
        add hl,de               ; (the space is skipped)
        push hl
        ld b,e
        xor a
.z:     or (hl)
        inc hl
        djnz .z
        pop hl
        or a
        jr nz,.k
        push hl
        push bc
        ld a,c
        add a,20h
        call g2_gly8            ; k_gly = the 8 bytes
        pop bc
        pop hl
        push hl
        ex de,hl                ; DE = the glyph in the cache
        ld hl,k_gly
        ld b,8
        ld a,(k_w12)
        cp 12
        jr nz,.f
        inc de                  ; kh=12: 2 blank scanlines first
        inc de
.f:     ld a,(hl)
        and 0FCh
        ld (de),a
        inc hl
        inc de
        djnz .f
        pop hl
        ld a,(k_w12)
        ld e,a
        ld d,0
.k:     ld a,c
        cp 94
        jr nz,.n
        ret

; vf_synth: B = the height (12 or 8), D = ku, E = ten (1..94) -> vf_buf = the kanji ROM's 16x16
;   glyph shrunk to the 12-dot form (3 bytes per 2 scanlines, 12 bits a scanline, left = MSB):
;   18 bytes (12x12) or 12 (12x8); HL = vf_buf. NC. Carry: the kanji ROM has no such glyph (ku 9-15, 85-94, ku 1-47
;   without k_ok, ku 48-84 without k_jis2). Runs with the cartridge window closed (any page 1).
;   Horizontal, 16 -> 12 dots: every 4 dots a b c d -> a, b|c, d (.n). Vertical, 16 -> 12
;   scanlines: every 4 scanlines r0 r1 r2 r3 -> r0, r1|r2, r3; 16 -> 8: r0|r1, r2|r3, ... (each scanline
;   made is the OR of the source scanlines a to b, see .row). Destroys everything but IX, IY.
vf_synth:
        ld a,d
        or a
        jr z,.none
        cp 85
        jr nc,.none             ; JIS rows above 74h
        cp 48
        jr nc,.l2
        cp 9
        jr c,.l1
        cp 16
        jr c,.none              ; ku 9-15: the ROM has no glyphs there
.l1:    ld a,(k_ok)
        jr .have
.l2:    ld a,(k_jis2)
.have:  or a
        jr nz,.go
.none:  scf
        ret
.go:    push bc
        ld a,d
        cp 55h                  ; (carry: valid)
        call k_setad2           ; the ROM's address is set; C = the data port
        ld hl,k_kbuf            ; ROM order: top-left, top-right, bottom-left, bottom-right (8 bytes each)
        ld b,32
        call k_inir
        pop bc
        ld a,b
        ld bc,0C03h             ; B = the scanlines to make, C = sy_m
        cp b
        jr z,.go2
        ld bc,0801h
.go2:   ld h,c
        ld l,0
        ld (sy_a),hl            ; sy_a = 0, sy_m
        ld hl,vf_buf
        ld (sy_op),hl
.row:   push bc                 ; make a scanline from the source scanlines a to b (a = sy_a; b = a + 1 when
        ld a,(sy_a)             ;   a & sy_m = sy_m >> 1: kh=12 (3, 1): a mod 4 = 1; kh=8 (1, 0): a even;
        ld c,a                  ;   else b = a); the next one starts at b + 1
        ld a,(sy_m)
        and c
        ld d,a
        ld a,(sy_m)
        srl a
        cp d
        ld a,c
        jr nz,.nd
        inc a
.nd:    push af                 ; b
        inc a
        ld (sy_a),a
        ld a,c
        call .rw
        pop af
        push de
        call .rw
        pop hl
        ld a,h
        or d
        ld d,a
        ld a,l
        or e
        ld e,a                  ; DE = the scanlines OR-ed: 16 dots
        call .h                 ; HL = 12 dots
        pop bc
        ld de,(sy_op)
        bit 0,b
        jr nz,.odd
        ld a,l                  ; the first of two: byte 0 = S >> 4, byte 1 = (S & Fh) << 4
        rrca
        rrca
        rrca
        rrca
        and 0Fh
        ld c,a
        ld a,h
        rlca
        rlca
        rlca
        rlca
        or c
        ld (de),a
        inc de
        ld a,l
        rlca
        rlca
        rlca
        rlca
        and 0F0h
        ld (de),a
        ld (sy_op),de
        dec b
        jr .row
.odd:   ld a,(de)               ; the second: byte 1 |= S >> 8, byte 2 = S & FFh
        or h
        ld (de),a
        inc de
        ld a,l
        ld (de),a
        inc de
        ld (sy_op),de
        djnz .row
        ld hl,vf_buf
        or a
        ret
; .rw: A = a scanline of the 16x16 glyph -> D = its left 8 dots, E = its right 8. In the ROM's
;   order the left byte is at (y & 7) + (y & 8) * 2 = y + (y & 8), the right one 8 on. Keeps BC.
.rw:    ld e,a
        and 8
        add a,e
        ld hl,k_kbuf
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld d,(hl)
        ld a,8
        add a,l
        ld l,a
        jr nc,.q
        inc h
.q:     ld e,(hl)
        ret
; .h: DE = 16 dots -> HL = 12 dots
.h:     ld hl,0
        ld a,d
        rrca
        rrca
        rrca
        rrca
        call .n
        ld a,d
        call .n
        ld a,e
        rrca
        rrca
        rrca
        rrca
        call .n
        ld a,e
.n:     add hl,hl               ; HL = HL * 8 + the nibble a b c d -> a, b|c, d (3 bits)
        add hl,hl
        add hl,hl
        and 0Fh
        ld c,a                  ; n
        srl a
        ld b,a                  ; m = n >> 1
        or c
        and 2                   ; bit 1: b|c
        or l
        ld l,a
        ld a,b
        and 4                   ; bit 2: a
        or l
        ld l,a
        ld a,c
        and 1                   ; bit 0: d
        or l
        ld l,a
        ret


; g12_ascii: g12_al = (cell + 1, code), ... 0: the glyphs from the cache into the row
;   image: the 8 bytes of a glyph (a 6 bit scanline each, left aligned) are shifted by
;   the phase and OR-ed into 1 or 2 bytes a scanline. H = IXH = k_hi, L = IXL = the row
;   image at the glyph's first tile (the first byte of each scanline: (HL), + 1 a
;   scanline; the second: (IX + 8 + the scanline)), DE = the glyph in the cache (at
;   k_hi * 256 + code * 8). Each variant goes on to the next glyph (g12_an).
g12_ascii:
        ld a,(k_hi)
        ld h,a
        ld ixh,a
        ld iy,g12_al
g12_an: ld a,(iy+0)
        or a
        ret z
        dec a                   ; the cell
        ld b,a
        add a,a
        add a,b
        add a,a                 ; 6 * cell
        and 0F8h
        add a,8                 ; the first tile * 8
        ld c,a
        ld a,(vf_o)
        add a,c
        ld l,a
        ld ixl,a
        ld a,(k_w12)
        cp 12
        ld a,(iy+1)
        jr z,.t12
        rlca
        rlca
        rlca                    ; code * 8: the page in bits 0-2, the byte in bits 3-7
        ld e,a
        and 7
        add a,h
        ld d,a
        ld a,e
        and 0F8h
        ld e,a
        jr .go
.t12:   push hl                 ; kh=12: 12 bytes a glyph, (code - 20h) * 12 from the page 2 on
        sub 20h
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl               ; * 4
        ld d,h
        ld e,l
        add hl,hl               ; * 8
        add hl,de               ; * 12
        ld a,(k_hi)
        add a,2
        add a,h
        ld d,a
        ld e,l
        pop hl
.go:    inc iy
        inc iy
        call g12_asc            ; 8 scanlines
        ld a,(k_w12)
        cp 12
        jr nz,g12_an
        ld a,(vf_o)             ; kh=12: the scanlines 8-11 (and 4 that are not part of the row) into
        ld c,a                  ;   the second page; an odd row starts at the glyph's scanline 4
        or a
        jr z,.e
        dec de
        dec de
        dec de
        dec de
.e:     ld a,ixl
        sub c
        ld l,a
        ld ixl,a
        inc h
        inc ixh
        call g12_asc
        dec h
        dec ixh
        jr g12_an
; g12_asc: 8 scanlines of the glyph at DE into the row image at HL (= IX, the first tile), by
;   the phase (B = the cell)
g12_asc:
        ld a,b
        and 3
        jp z,g12_a0
        dec a
        jp z,g12_a1
        dec a
        jp z,g12_a2

g12_a3: DUP 8                   ; phase 2: >> 2, in the 1 byte
        ld a,(de)
        inc de
        rrca
        rrca
        and 3Fh
        or (hl)
        ld (hl),a
        inc l
        EDUP
        ret
g12_a0: DUP 8                   ; phase 0: the 6 dots are the high 6 bits of the byte
        ld a,(de)
        inc de
        or (hl)
        ld (hl),a
        inc l
        EDUP
        ret
g12_a2: DUP 8, yy               ; phase 4: >> 4 (the byte), << 4 (the next)
        ld a,(de)
        inc de
        rrca
        rrca
        rrca
        rrca
        ld c,a
        and 0Fh
        or (hl)
        ld (hl),a
        inc l
        ld a,c
        and 0F0h
        or (ix+8+yy)
        ld (ix+8+yy),a
        EDUP
        ret
g12_a1: DUP 8, yy               ; phase 6: >> 6 (the byte), << 2 (the next)
        ld a,(de)
        inc de
        rlca
        rlca
        ld c,a
        and 3
        or (hl)
        ld (hl),a
        inc l
        ld a,c
        and 0FCh
        or (ix+8+yy)
        ld (ix+8+yy),a
        EDUP
        ret

; g12_xor: A = screen row, C = first cell, B = cells: invert their dots, one
;   at a time (x = 8 + 6 * cell; the cursor and the MSX-JE window are small).
g12_xor:
        ld d,a                  ; the row
        ld iyl,0
        ld a,(k_w12)
        cp 12
        ld a,d
        jr z,.t12
        call g2_rowadr          ; kh=8: H = the row's 256 bytes
        jr .hs
.t12:   and 1                   ; kh=12: the first tile row of the row, 3 * r >> 1, and
        add a,a                 ;   the first scanline in it, 4 * (r & 1) (as g12_row12)
        add a,a
        ld iyl,a
        ld a,d
        add a,a
        add a,d
        srl a
        ld h,a
.hs:    ld a,h
        ld iyh,a
        ld a,c
        add a,a
        add a,c
        add a,a
        add a,8
        ld c,a                  ; C = x of the first dot
        ld a,b
        add a,a
        add a,b
        add a,a
        ld b,a                  ; B = dots
.d:     ld a,c
        and 0F8h
        ld l,a                  ; the tile
        ld a,iyh
        ld h,a
        ld a,c
        and 7
        ld e,80h
        jr z,.m
.s:     srl e                   ; E = the bit of the dot
        dec a
        jr nz,.s
.m:     ld a,e
        push bc
        call g12_inv
        pop bc
        inc c
        djnz .d
        ret

; g12_inv: A = mask, HL = a tile of the row (H = the row's first VRAM tile row, L = tile * 8), IYL
;   = the row's first scanline in it (kh=12: 0 / 4; kh=8: 0): the dots of the row in that tile
;   XOR-ed with the mask: kh=8 the 8 bytes; kh=12 the 12 scanlines: the last 8 - IYL bytes of the
;   tile and the first 4 + IYL of the one below it.
g12_inv:
        ld e,a
        ld a,(k_ul)
        or a
        ld a,e
        jr nz,g12_ul
        ld e,8
        ld ixl,a
        ld a,(k_w12)
        cp 12
        ld a,ixl
        jp nz,g2_invn
        ld a,iyl
        add a,l
        ld l,a
        ld a,8
        sub iyl
        ld e,a
        ld a,ixl
        call g2_invn
        ld a,l
        sub iyl
        ld l,a
        inc h
        ld a,iyl
        add a,4
        ld e,a
        ld a,ixl
        jp g2_invn

; g12_ul: g12_inv with k_ul: set the dot in the row's bottom scanline: kh=8 byte 7
;   of the tile; kh=12 byte IYL + 3 of the tile below.
g12_ul: ld e,a
        ld a,(k_w12)
        cp 12
        ld a,7
        jr nz,.a
        inc h
        ld a,iyl
        add a,3
.a:     add a,l
        ld l,a
        ld a,e
                                ; (fall through)
; g2_set1: HL = VRAM address, A = mask: the byte there OR-ed with it. Preserves HL.
g2_set1:
        ld d,a
        xor a
        call vdp_adr
        ld a,(vdp_rd)
        ld c,a
        in e,(c)
        ld a,40h
        call vdp_adr
        ld a,(vdp_wr)
        ld c,a
        ld a,e
        or d
        out (c),a
        ei
        ret

; g2_ank8: k_gly (8x8) into the bottom tile row of cell k_col (kanji8).
g2_ank8:
        ld a,(k_col)
        add a,a
        add a,a
        add a,a
        ld e,a
        ld a,(k_hi)
        inc a
        ld d,a
        ld hl,k_gly
        ld bc,8
        ldir
        ret

; g2_knar: B = lead, C = trail, cell k_col: a 2-byte character in one cell
;   (kanji8). Full-width letters and kana: the 1-byte glyph doubled, with a
;   voiced mark OR-ed in; the rest: the kanji ROM glyph squeezed to 8 dots.
g2_knar:
        push bc
        call k_kuten            ; D = ku, E = low
        pop bc
        ld a,d
        cp 3
        jr z,.al
        cp 4
        jr z,.hi
        cp 5
        jp nz,g2_sq
        ld a,e                  ; katakana: 2521h + index
        dec a
        cp 56h
        jr nc,g2_sq
        call kana_ent
        jr z,g2_sq
        jr .mk
.hi:    ld a,e                  ; hiragana: the same order, 83 of them
        dec a
        cp 53h
        jr nc,g2_sq
        call kana_ent
        jr z,g2_sq
        cp 0C0h
        jr nc,.h2
        sub 20h                 ; MSX hiragana: A6-BF -> 86-9F
        jr .mk
.h2:    add a,20h               ;   C0-DD -> E0-FD
        jr .mk
.al:    ld a,e                  ; letters and digits: 2330h-237Ah = ASCII
        add a,20h
        cp '0'
        jr c,g2_sq
        cp 'z'+1
        jr nc,g2_sq
        cp '9'+1                ; only digits and letters: JIS 233Ah-2340h
        jr c,.dg                ;   and 235Bh-2360h are not defined
        cp 'A'
        jr c,g2_sq
        cp 'Z'+1
        jr c,.dg
        cp 'a'
        jr c,g2_sq
.dg:    ld c,0
.mk:    push bc                 ; A = 1-byte character, C = mark
        call g2_gly8
        pop bc
        ld a,c
        or a
        jp z,g2_dbl
        dec a
        ld e,a
        add a,a
        add a,e
        ld e,a
        ld d,0
        ld hl,g2_marks
        add hl,de
        ld de,k_gly
        ld b,3
.m:     ld a,(de)
        or (hl)
        ld (de),a
        inc hl
        inc de
        djnz .m
        jp g2_dbl

; kana_ent: A = index -> A = half-width katakana, C = mark (0 none,
;   1 voiced, 2 semi-voiced). Z: no 1-byte glyph (squeeze it). Destroys HL.
kana_ent:
        ld hl,g2_kana
        add a,l
        ld l,a
        ld a,0
        adc a,h
        ld h,a
        ld a,(hl)
        or a
        ret z
        ld c,a
        rlc c
        rlc c
        push af
        ld a,c
        and 3
        ld c,a
        pop af
        and 3Fh
        add a,0A0h              ; NZ
        ret

; g2_sq: B = lead, C = trail, cell k_col: the 16x16 glyph squeezed to 8
;   dots (each pair of dots OR-ed: CMPH of the left byte | CMPL of the right).
g2_sq:  call k_setadr
        ret c
        ld hl,k_kbuf
        ld b,32
        call k_inir
        ld a,(k_col)
        add a,a
        add a,a
        add a,a
        ld e,a
        ld a,(k_hi)
        ld d,a                  ; DE = the cell in the top page
        ld ix,k_kbuf
        call .half
        inc d
        ld ix,k_kbuf+16
.half:  ld a,(k_hi)
        add a,2
        ld h,a                  ; CMPH (CMPL is the next page)
        ld b,8
.r:     ld l,(ix+0)
        ld c,(hl)
        inc h
        ld l,(ix+8)
        ld a,(hl)
        dec h
        or c
        ld (de),a
        inc e
        inc ix
        djnz .r
        ld a,e
        sub 8
        ld e,a
        ret

; g2_cmp: the squeeze tables. v -> u = v | v >> 1; its bits 6, 4, 2, 0 are
;   the 4 dots: CMPH[v] (page k_hi + 2) in the high nibble, CMPL[v] (page
;   k_hi + 3) in the low one.
g2_cmp: ld a,(k_hi)
        add a,2
        ld h,a
        ld l,0
.l:     ld a,l
        ld c,a
        srl a
        or c
        ld b,0
        ld e,4
.b:     add a,a
        add a,a
        rl b
        dec e
        jr nz,.b
        ld a,b
        inc h
        ld (hl),a
        dec h
        rlca
        rlca
        rlca
        rlca
        ld (hl),a
        inc l
        jr nz,.l
        ret

g2_marks: db 05h,05h,00h        ; voiced: two ticks at the top right
        db 02h,05h,02h          ; semi-voiced: a small ring
; full-width katakana 2521h-2576h (and hiragana 2421h-2473h, the same
; order): half-width katakana - A0h | mark << 6; 0 = none (squeeze)
g2_kana:
        db 07h,11h,08h,12h,09h,13h,0Ah,14h,0Bh,15h,16h,56h,17h,57h,18h,58h
        db 19h,59h,1Ah,5Ah,1Bh,5Bh,1Ch,5Ch,1Dh,5Dh,1Eh,5Eh,1Fh,5Fh,20h,60h
        db 21h,61h,0Fh,22h,62h,23h,63h,24h,64h,25h,26h,27h,28h,29h,2Ah,6Ah
        db 0AAh,2Bh,6Bh,0ABh,2Ch,6Ch,0ACh,2Dh,6Dh,0ADh,2Eh,6Eh,0AEh,2Fh,30h,31h
        db 32h,33h,0Ch,34h,0Dh,35h,0Eh,36h,37h,38h,39h,3Ah,3Bh,00h,3Ch,00h
        db 00h,06h,3Dh,53h,00h,00h
