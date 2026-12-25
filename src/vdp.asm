;==============================================================
; vdp.asm - direct VRAM access (display backend only)
;   Ports come from the main ROM (0006h/0007h), table addresses
;   from NAMBAS/CGPBAS after INITXT. MSX2 VRAM >16KB via R#14.
;   Also provides the VRAM area after the text-mode tables as
;   auxiliary storage (used for undo).
;==============================================================

; vdp_init: call after INITXT.
vdp_init:
        ld a,(EXPTBL)
        ld hl,VDP_RD
        call RDSLT
        ld (vdp_rd),a
        ld a,(EXPTBL)
        ld hl,VDP_WR
        call RDSLT
        ld (vdp_wr),a
        ei
        ld hl,(NAMBAS)
        ld (vnam),hl
        ld hl,(CGPBAS)          ; storage starts after the font
        ld de,0800h
        add hl,de
        ld (ust_base),hl
        ex de,hl
        ld a,(is_msx2)          ; MSX1: 16KB VRAM, MSX2: 64KB+ usable
        or a
        ld hl,0                 ; MSX2: 10000h - base
        jr nz,.cap
        ld hl,4000h
        or a
        sbc hl,de
        jr nc,.ok
        ld hl,0
        jr .ok
.cap:   sbc hl,de               ; carry is clear (or a above)
.ok:    ld a,(is_kanji)
        or a
        jr z,.st
        ld a,(k_g2)
        or a
        jr nz,.g2
        ld hl,8800h             ; SCREEN 6: page 0 + font in page 1
        ld (ust_base),hl
        ld hl,7800h
        jr .st
.g2:    ld a,(is_msx2)
        or a
        ld hl,G2_UNDO           ; GRAPHIC2, MSX1: the gap after the sprite table
        ld de,G2_UNDO_N
        jr z,.g1
        ld hl,4000h             ; MSX2: everything above the 16KB screen,
        ld de,0C000h            ;   up to 64KB as on the text screen
.g1:    ld (ust_base),hl
        ex de,hl
.st:    call je_vram_cap
        ld (ust_cap),hl
        ret

; je_vram_cap: HL = how much VRAM we want for the undo storage; returns it
;   cut down so that it stays below any VRAM a resident MSX-JE FEP says it
;   uses (je.asm, function F0h).  A page of 100h or more is at 64KB and
;   above, past everything this editor touches.
je_vram_cap:
        ld de,(je_vpage)
        ld a,d
        or e
        ret z                   ; the FEP claims none
        ld a,d
        or a
        ret nz                  ; 64KB or above: nothing to give up
        ld d,e
        ld e,0                  ; DE = the first VRAM byte it uses
        push hl                 ; what we wanted
        ld hl,(ust_base)
        ex de,hl                ; HL = the claim, DE = our base
        or a
        sbc hl,de               ; HL = the room below it
        jr nc,.room
        ld hl,0                 ; it starts below us: no room at all
.room:  pop de                  ; DE = what we wanted
        push hl
        or a
        sbc hl,de
        pop hl                  ; HL = the room
        ret c                   ; less than we wanted: take the room
        ex de,hl                ; otherwise keep what we wanted
        ret

; vdp_adr: HL = VRAM address, A = 40h (write) / 00h (read).
;   Returns with interrupts disabled. Destroys A, C.
vdp_adr:
        ld (vflag),a
        ld a,(vdp_wr)
        inc a
        ld c,a
        di
        ld a,(is_msx2)
        or a
        jr z,.lo
        ld a,h                  ; R#14 = A16..A14
        rlca
        rlca
        and 3
        out (c),a
        ld a,8Eh
        out (c),a
.lo:    out (c),l
        ld a,h
        and 3Fh
        push hl
        ld hl,vflag
        or (hl)
        pop hl
        out (c),a
        ret

; vram_put: HL = VRAM address, DE = source, BC = count.
vram_put:
        ld a,40h
        jr vram_xfer
; vram_get: HL = VRAM address, DE = destination, BC = count.
vram_get:
        xor a
; transfers in chunks of up to 256 bytes, interrupts enabled between
vram_xfer:
        ld (vdir),a
.lp:    ld a,b
        or c
        ret z
        push bc                 ; remaining
        ld a,b
        or a
        jr z,.lt
        ld bc,256
.lt:    push bc                 ; chunk
        ld a,(vdir)
        call vdp_adr
        pop bc
        push bc
        ld b,c                  ; 0 = 256
        ld a,(vdir)
        or a
        jr z,.rd
        ld a,(vdp_wr)
        ld c,a
.wl:    ld a,(de)
        out (c),a
        inc de
        djnz .wl
        jr .nx
.rd:    ld a,(vdp_rd)
        ld c,a
.rl:    in a,(c)
        ld (de),a
        inc de
        djnz .rl
.nx:    ei
        pop bc                  ; chunk
        add hl,bc
        ex (sp),hl              ; HL = remaining
        or a
        sbc hl,bc
        ld b,h
        ld c,l
        pop hl                  ; VRAM address
        jr .lp
