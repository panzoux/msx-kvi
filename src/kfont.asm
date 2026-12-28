;==============================================================
; kfont.asm - where the 16x16 kanji glyphs come from.
;
; Version 3 and later of the cartridge (7BD6h) tell the font's first bank at
; 7FC0h: then VI reads the glyph straight from the font's bank, with page 1
; switched to the cartridge for each k_inir (DI; k_dopen / k_dclose, like
; vfont.asm's window). The code, k_dvars and the destinations (k_kbuf, k_gly
; in main.asm; the row image above 8000h) are outside page 1. Older ones: the
; inter-slot call (7853h) and a copy from page 3.
;
; The kanji ROM on ports D8h-DBh, as always; or, when the machine has none,
; the font of a direct-read cartridge: a font cartridge with the signature
; k_csig and calls that return glyphs (k_cart = its slot OR 40h). The
; cartridge's DRV_DIRECT1 (inter-slot call to 7853h) takes HL = the glyph
; number sent to the ports (0-8191, 4096 up: level 2) and returns HL = the
; 32 bytes in port order, in page 3 (0: no glyph).
;
; The glyph readers keep their shape: k_setad2 / k_romadr set the address
; (ports) or fetch the glyph (cartridge), then k_inir reads like INIR.
; With a kanji ROM the instructions run are the old ones, plus a CALL and a
; test of k_cart.
;==============================================================

K_DVARS_SIZE equ 11
k_direct equ k_dvars            ; 1: read the font's banks directly
k_dbase  equ k_dvars+1          ; the font's first bank (7FC0h)
k_dmain  equ k_dvars+2          ; the kernel's main bank (40FFh: 0, or 3 in MSX-DOS 1 mode)
k_dbank  equ k_dvars+3          ; the bank of the glyph being read
k_dsrc   equ k_dvars+4          ; (word) its next byte, in page 1
k_dp1    equ k_dvars+6          ; the slot's primary, in the page 1 position of port A8h
k_dp3    equ k_dvars+7          ;   in the page 3 position
k_ds1    equ k_dvars+8          ; its subslot, in the page 1 position of the subslot register
k_dsv    equ k_dvars+9          ; port A8h before the switch
k_dsv2   equ k_dvars+10         ; subslot register before the switch

; k_romadr: HL = glyph number (level 1) -> the address is set, as
;   "out (0D8h),low 6 bits / out (0D9h),the rest" did. Destroys A, HL.
k_romadr:
        ld a,(k_cart)
        or a
        jr nz,k_cfetch
        ld a,l
        and 3Fh
        out (0D8h),a
        add hl,hl
        add hl,hl
        ld a,h
        out (0D9h),a
        ret

; k_inir: like INIR (HL = destination, B = count, C = the data port) from
;   the glyph source. B = 0 after. Destroys A.
k_inir:
        ld a,(k_cart)
        or a
        jr nz,.c
        inir
        ret
.c:     ld a,(k_direct)
        or a
        jp nz,k_dread
        push de
        push bc
        ld c,b
        ld b,0
        ex de,hl
        ld hl,(k_cptr)
        ldir
        ld (k_cptr),hl
        ex de,hl
        pop bc
        pop de
        ld b,0
        ret

; k_cfetch: HL = glyph number -> k_cptr = its 32 bytes (cartridge).
;   Cy = 1 if there is none. Keeps BC, DE, IX, IY, the second register set
;   (the kernel's bank calls use AF'; the drawing code keeps values there)
;   and the interrupt state.
k_cfetch:
        ld a,(k_direct)
        or a
        jr z,.call
        ld a,h                  ; direct: bank = k_dbase + n / 512,
        cp 20h                  ;   k_dsrc = 4000h + (n AND 511) * 32
        ccf
        ret c                   ; (8192 and up: none)
        srl a
        push hl
        ld hl,k_dbase
        add a,(hl)
        pop hl
        ld (k_dbank),a
        ld a,h
        and 1
        ld h,a
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        set 6,h
        ld (k_dsrc),hl
        or a                    ; NC
        ret
.call:  push ix
        push iy
        push de
        push bc
        ex af,af'
        push af
        ex af,af'
        exx
        push bc
        push de
        push hl
        exx
        ld a,i                  ; P/V = IFF2
        push af
        ld a,(k_cart)
        and 8Fh
        ld (k_ciy+1),a
        ld iy,(k_ciy)
        ld ix,7853h
        call CALSLT
        pop af
        jp po,.di
        ei
.di:    exx
        pop hl
        pop de
        pop bc
        exx
        ex af,af'
        pop af
        ex af,af'
        pop bc
        pop de
        pop iy
        pop ix
        ld (k_cptr),hl
        ld a,h
        or l                    ; Cy = 0
        ret nz
        scf
        ret

; k_cartfind: (no kanji ROM) a direct-read cartridge with a 16x16 font?
;   -> A = 3 (both levels) and k_cart set, or A = 0. Its kernel has
;   the signature, version, capabilities (bit 0: font) at 7BD0h, readable by
;   RDSLT.
k_cartfind:
        ld c,0                  ; primary slot
.p:     ld hl,EXPTBL
        ld a,c
        add a,l
        ld l,a
        ld a,(hl)
        and 80h
        or c
        ld b,a                  ; slot id, secondary 0
.s:     push bc
        ld a,b
        call .chk
        pop bc
        jr nc,.yes
        bit 7,b
        jr z,.np
        ld a,b
        add a,4
        ld b,a
        and 0Ch
        jr nz,.s
.np:    inc c
        ld a,c
        cp 4
        jr c,.p
        xor a
        ret
.yes:   ld a,b
        or 40h
        ld (k_cart),a
        ld a,b
        call k_dinit
        ld a,3
        ret
; A = slot -> Cy = 0 if the signature is there with bit 0 of the capabilities
.chk:   ld hl,7BD0h
        ld de,k_csig
        ld b,6
.l:     push af
        push bc
        push de
        push hl
        call RDSLT
        ei
        pop hl
        pop de
        pop bc
        ld c,a
        ld a,(de)
        cp c
        jr nz,.no
        pop af
        inc hl
        inc de
        djnz .l
        inc hl                  ; 7BD7h: capabilities
        call RDSLT
        ei
        rra                     ; bit 0 -> Cy
        ccf
        ret
.no:    pop af
        scf
        ret

k_csig: db "TGKROM"
k_ciy:  dw 0

; ---- the 12-dot font (vfont.asm, vf_kind 2) ----
; The direct-read cartridge has the MSXView kanji cartridge image too, behind
; its DRV_DIRECT4 (785Ch): D = the image's 8KB bank, HL = address in
; 4000h-5FFFh (what vf_addr gives), C = bytes -> HL = them, in page 3 (0:
; none). With it vf_open and vf_close switch no slot, and vf_bank is patched
; into a jump to vf_tbank, which leaves HL at the glyph's copy: the readers
; (kanji2.asm) go on reading at HL as from the window.

; vf_tgk: (no font cartridge) a direct-read cartridge with the 12-dot font
;   (capabilities bit 2)? -> NC and vf_slot, vf_kind = 2, the MSXView tables,
;   vf_bank patched. Carry: none.
vf_tgk:
        ld c,0                  ; primary slot
.p:     ld hl,EXPTBL
        ld a,c
        add a,l
        ld l,a
        ld a,(hl)
        and 80h
        or c
        ld b,a                  ; slot id, secondary 0
.s:     push bc
        ld a,b
        call .chk
        pop bc
        jr nc,.yes
        bit 7,b
        jr z,.np
        ld a,b
        add a,4
        ld b,a
        and 0Ch
        jr nz,.s
.np:    inc c
        ld a,c
        cp 4
        jr c,.p
        scf
        ret
.yes:   ld a,b
        ld (vf_slot),a
        ld a,2
        ld (vf_kind),a
        ld hl,vf_t12_msxview    ; the same image, the same places
        ld (vf_tab),hl
        ld hl,vf_t8_msxview
        ld (vf_tab+2),hl
        ld a,0C3h               ; vf_bank: jp vf_tbank
        ld (vf_bank),a
        ld hl,vf_tbank
        ld (vf_bank+1),hl
        or a
        ret
; A = slot -> NC if the signature is at 7BD0h with bit 2 of the capabilities
.chk:   ld hl,7BD0h
        ld de,k_csig
        ld b,6
.l:     push af
        push bc
        push de
        push hl
        call RDSLT
        ei
        pop hl
        pop de
        pop bc
        ld c,a
        ld a,(de)
        cp c
        jr nz,.no
        pop af
        inc hl
        inc de
        djnz .l
        inc hl                  ; 7BD7h: capabilities
        call RDSLT
        ei
        and 4
        ret nz                  ; NC
        scf
        ret
.no:    pop af
        scf
        ret

vf_topen:
        di                      ; (as the window does; vf_tbank keeps it)
        ret
vf_tclose:
        ei
        ret

; vf_tbank: A = the 8KB bank, HL = the glyph's address (vf_addr) -> HL = its 18
;   bytes (page 3). Keeps BC, DE, IX, IY, the second register set and the
;   interrupt state; destroys A.
vf_tbank:
        push ix
        push iy
        push de
        push bc
        ex af,af'
        push af
        ex af,af'
        exx
        push bc
        push de
        push hl
        exx
        ld d,a
        ld c,18                 ; 12x12; 12x8 uses the first 12
        ld a,i                  ; P/V = IFF2
        push af
        ld a,(vf_slot)
        and 8Fh
        ld (k_ciy+1),a
        ld iy,(k_ciy)
        ld ix,785Ch
        call CALSLT
        pop af
        jp po,.di
        ei
.di:    exx
        pop hl
        pop de
        pop bc
        exx
        ex af,af'
        pop af
        ex af,af'
        pop bc
        pop de
        pop iy
        pop ix
        ret

; ---- direct reads (version 3) ----

; k_dinit: A = the cartridge's slot. Version 3 or later with a 16x16 font:
;   k_direct = 1, k_dbase, k_dmain and the slot's values for k_dopen.
k_dinit:
        ld c,a                  ; (RDSLT destroys BC: kept around each call)
        ld hl,7BD6h             ; version
        call .rd
        cp 3
        ret c
        ld hl,7FC0h             ; the font's first bank (0: none)
        call .rd
        or a
        ret z
        ld (k_dbase),a
        ld hl,40FFh             ; the kernel's main bank: what page 1 shows now
        call .rd
        ld (k_dmain),a
        ld a,c
        and 3
        add a,a
        add a,a
        ld (k_dp1),a            ; primary << 2
        ld a,c
        and 3
        rrca
        rrca
        ld (k_dp3),a            ; primary << 6
        ld a,c
        and 0Ch
        ld (k_ds1),a            ; subslot << 2
        ld a,1
        ld (k_direct),a
        ret
; C = slot, HL = address -> A = the byte there. Keeps C.
.rd:    push bc
        ld a,c
        call RDSLT
        ei
        pop bc
        ret

; k_dread: like INIR from the glyph (k_dbank, k_dsrc): B bytes to HL ->
;   HL += B, k_dsrc += B, B = 0. Keeps C, DE and the interrupt state; DI while
;   page 1 is the cartridge.
k_dread:
        push de
        push bc
        ld a,i                  ; P/V = IFF2
        push af
        di
        ld a,(k_cart)
        add a,a
        jr c,.exp
        in a,(0A8h)             ; not expanded (the usual case): page 1 here
        ld (k_dsv),a
        and 0F3h
        ld e,a
        ld a,(k_dp1)
        or e
        out (0A8h),a
        call .read
        ld a,(k_dsv)
        out (0A8h),a
        jr .end
.exp:   call k_dopen
        call .read
        call k_dclose
.end:   pop af
        jp po,.di
        ei
.di:    pop bc
        ld b,0
        pop de
        ret
.read:  ld a,(k_dbank)
        ld (6000h),a            ; the font's bank in page 1 (ASCII16-X)
        ex de,hl
        ld hl,(k_dsrc)
        ld c,b
        ld b,0
        ldir
        ld (k_dsrc),hl
        ex de,hl
        ld a,(k_dmain)
        ld (6000h),a            ; the kernel's bank back
        ret

; k_dopen / k_dclose: page 1 = the cartridge and back (as vf_open / vf_close).
;   Destroys A, E. In an expanded slot page 3 is the cartridge's primary slot for
;   a moment, to reach its subslot register at FFFFh: no PUSH or CALL then.
k_dopen:
        ld a,(k_cart)
        add a,a                 ; carry: expanded slot
        in a,(0A8h)
        ld (k_dsv),a
        jr nc,.p1
        and 3Fh
        ld e,a
        ld a,(k_dp3)
        or e
        out (0A8h),a
        ld a,(0FFFFh)
        cpl
        ld (k_dsv2),a
        and 0F3h
        ld e,a
        ld a,(k_ds1)
        or e
        ld (0FFFFh),a
        ld a,(k_dsv)
.p1:    and 0F3h
        ld e,a
        ld a,(k_dp1)
        or e
        out (0A8h),a
        ret
k_dclose:
        ld a,(k_cart)
        add a,a
        jr nc,.r1
        ld a,(k_dsv)
        and 3Fh
        ld e,a
        ld a,(k_dp3)
        or e
        out (0A8h),a
        ld a,(k_dsv2)
        ld (0FFFFh),a
.r1:    ld a,(k_dsv)
        out (0A8h),a
        ret
k_dend:
        ASSERT k_dend <= 4000h  ; runs with page 1 = the cartridge
